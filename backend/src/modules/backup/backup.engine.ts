import type fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import zlib from 'node:zlib';
import {
  chunkId,
  createRepoConfig,
  open,
  seal,
  unlockRepo,
  type RepoConfig,
  type RepoKeys,
} from './backup.crypto.ts';
import { chunksOf, gearTable } from './backup.chunker.ts';
import type { BackupTarget } from './backup.targets.ts';

/** How many chunks are uploaded concurrently (cloud storage is much faster this way). */
const PARALLEL_UPLOADS = 4;

/** A file (or empty folder) inside a backup. */
export interface SnapshotEntry {
  /** Logical path: "cloud/users/3/fotos/a.jpg", "external/2/Filmes/x.mkv", "database/meu-cloud.db". */
  p: string;
  /** Size and modification time (ms). */
  s: number;
  m: number;
  /** Chunks, in order. */
  c: string[];
  /** Empty folder (no chunks). */
  d?: true;
}

/** A "snapshot" of everything at one moment: the file list and each file's chunks. */
export interface Snapshot {
  version: 1;
  createdAt: string;
  /** Disk folders included: id → name and path on the source server. */
  externals: Record<string, { name: string; path: string }>;
  entries: SnapshotEntry[];
}

export class WrongPasswordError extends Error {}

const chunkName = (id: string) => `data/${id.slice(0, 2)}/${id}`;
const snapshotName = (id: string) => `snapshots/${id}`;

/** Backup name from the date (sorts well and has no ":" — Windows dislikes it). */
export function snapshotIdFor(date: Date): string {
  return date.toISOString().replace(/[:.]/g, '-');
}

/**
 * An encrypted backup at a destination. The destination holds:
 *   config              the keys, encrypted with the password (nothing is readable without it)
 *   data/ab/ab12…       file chunks (each stored once, even if repeated)
 *   snapshots/<date>    each backup's file list (compressed and encrypted)
 */
export class BackupRepo {
  readonly target: BackupTarget;
  private readonly keys: RepoKeys;
  /** Chunks already at the destination (read at the start of each backup). */
  private known: Set<string> | null = null;

  /** Where to cut chunks (FastCDC): derived from a secret key of this backup. */
  readonly gear: Uint32Array;

  private constructor(target: BackupTarget, keys: RepoKeys) {
    this.target = target;
    this.keys = keys;
    this.gear = gearTable(keys.id);
  }

  /**
   * Opens the backup already at the destination (with the password) or creates a new one if empty.
   * So after reinstalling the server, just point to the same destination and password.
   */
  static async openOrCreate(
    target: BackupTarget,
    password: string,
    kdf?: Parameters<typeof createRepoConfig>[1],
  ): Promise<{ repo: BackupRepo; created: boolean }> {
    const existing = await target.get('config');
    if (existing) {
      const keys = await unlockRepo(JSON.parse(existing.toString('utf8')) as RepoConfig, password);
      if (!keys) throw new WrongPasswordError();
      return { repo: new BackupRepo(target, keys), created: false };
    }
    const { config, keys } = await createRepoConfig(password, kdf);
    await target.put('config', Buffer.from(JSON.stringify(config, null, 2)));
    return { repo: new BackupRepo(target, keys), created: true };
  }

  /** Reads which chunks already exist at the destination. */
  async loadKnown(): Promise<Set<string>> {
    const names = await this.target.list('data/');
    this.known = new Set(names.map((n) => n.slice(n.lastIndexOf('/') + 1)));
    return this.known;
  }

  hasChunk(id: string): boolean {
    return this.known?.has(id) ?? false;
  }

  /** Stores a chunk (if not already present). Returns the id and whether it was actually uploaded. */
  async putChunk(data: Buffer): Promise<{ id: string; uploaded: boolean }> {
    const id = chunkId(this.keys, data);
    if (this.known?.has(id)) return { id, uploaded: false };
    this.known?.add(id);
    const name = chunkName(id);
    try {
      await this.target.put(name, seal(this.keys.data, name, data));
    } catch (err) {
      this.known?.delete(id);
      throw err;
    }
    return { id, uploaded: true };
  }

  async readChunk(id: string): Promise<Buffer> {
    const name = chunkName(id);
    const sealed = await this.target.get(name);
    if (!sealed) throw new Error(`bloco em falta: ${id}`);
    return open(this.keys.data, name, sealed);
  }

  async writeSnapshot(id: string, snapshot: Snapshot): Promise<void> {
    const name = snapshotName(id);
    const raw = zlib.gzipSync(Buffer.from(JSON.stringify(snapshot)));
    await this.target.put(name, seal(this.keys.data, name, raw));
  }

  async readSnapshot(id: string): Promise<Snapshot | null> {
    const name = snapshotName(id);
    const sealed = await this.target.get(name);
    if (!sealed) return null;
    return JSON.parse(
      zlib.gunzipSync(open(this.keys.data, name, sealed)).toString('utf8'),
    ) as Snapshot;
  }

  /** The backups at the destination, oldest to newest. */
  async listSnapshots(): Promise<string[]> {
    return (await this.target.list('snapshots/')).map((n) => n.slice('snapshots/'.length)).sort();
  }

  /**
   * Keeps only the [keep] most recent backups and deletes chunks none of them use.
   * Returns how many backups and chunks were deleted.
   */
  async prune(keep: number): Promise<{ snapshots: number; chunks: number }> {
    const all = await this.listSnapshots();
    const drop = all.slice(0, Math.max(0, all.length - keep));
    for (const id of drop) await this.target.remove(snapshotName(id));
    const used = new Set<string>();
    for (const id of all.slice(drop.length)) {
      const snap = await this.readSnapshot(id);
      for (const e of snap?.entries ?? []) for (const c of e.c) used.add(c);
    }
    let chunks = 0;
    for (const name of await this.target.list('data/')) {
      const id = name.slice(name.lastIndexOf('/') + 1);
      if (!used.has(id)) {
        await this.target.remove(name);
        this.known?.delete(id);
        chunks++;
      }
    }
    return { snapshots: drop.length, chunks };
  }
}

// ---------------------------------------------------------------- reading and writing files

/** Uploads a file in chunks (several at once). Calls [onBytes] for each uploaded chunk. */
export async function backupFile(
  repo: BackupRepo,
  file: string,
  onBytes: (read: number, uploaded: number) => void,
): Promise<string[]> {
  const handle = await fsp.open(file, 'r');
  const ids: string[] = [];
  const pending = new Set<Promise<void>>();
  try {
    let index = 0;
    // Variable-size, content-defined chunks (see backup.chunker.ts).
    for await (const data of chunksOf(handle, repo.gear)) {
      const slot = index++;
      const size = data.length;
      const job = repo.putChunk(data).then(({ id, uploaded }) => {
        ids[slot] = id;
        onBytes(size, uploaded ? size : 0);
      });
      const tracked: Promise<void> = job.finally(() => pending.delete(tracked));
      pending.add(tracked);
      if (pending.size >= PARALLEL_UPLOADS) await Promise.race(pending);
    }
    await Promise.all(pending);
  } finally {
    await handle.close();
  }
  return ids;
}

/** Rebuilds a file from its chunks (writes alongside and renames at the end). */
export async function restoreFile(
  repo: BackupRepo,
  entry: SnapshotEntry,
  to: string,
): Promise<void> {
  await fsp.mkdir(path.dirname(to), { recursive: true });
  const tmp = `${to}.restauro.tmp`;
  const handle = await fsp.open(tmp, 'w');
  try {
    for (const id of entry.c) await handle.write(await repo.readChunk(id));
  } finally {
    await handle.close();
  }
  await fsp.rename(tmp, to);
  const when = new Date(entry.m);
  await fsp.utimes(to, when, when).catch(() => undefined);
}

/** Walks a folder: files and empty folders, with "/"-separated relative paths. */
export async function walk(
  root: string,
  skip: (rel: string) => boolean,
): Promise<{ rel: string; full: string; dir: boolean; size: number; mtimeMs: number }[]> {
  const out: { rel: string; full: string; dir: boolean; size: number; mtimeMs: number }[] = [];
  const visit = async (dir: string, rel: string) => {
    let entries: fs.Dirent[];
    try {
      entries = await fsp.readdir(dir, { withFileTypes: true });
    } catch {
      return; // no permission: skipped
    }
    if (entries.length === 0 && rel) out.push({ rel, full: dir, dir: true, size: 0, mtimeMs: 0 });
    for (const e of entries) {
      const childRel = rel ? `${rel}/${e.name}` : e.name;
      if (skip(childRel)) continue;
      const full = path.join(dir, e.name);
      if (e.isDirectory()) await visit(full, childRel);
      else if (e.isFile()) {
        try {
          const st = await fsp.stat(full);
          out.push({
            rel: childRel,
            full,
            dir: false,
            size: st.size,
            mtimeMs: Math.floor(st.mtimeMs),
          });
        } catch {
          // deleted in the meantime
        }
      }
    }
  };
  await visit(root, '');
  return out;
}
