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
import type { BackupTarget } from './backup.targets.ts';

/** Tamanho de cada bloco. Ficheiros maiores ficam em vários blocos. */
export const CHUNK_BYTES = 4 * 1024 * 1024;
/** Quantos blocos se enviam ao mesmo tempo (a nuvem é muito mais rápida assim). */
const PARALLEL_UPLOADS = 4;

/** Um ficheiro (ou pasta vazia) dentro de um backup. */
export interface SnapshotEntry {
  /** Caminho lógico: "cloud/users/3/fotos/a.jpg", "external/2/Filmes/x.mkv", "database/meu-cloud.db". */
  p: string;
  /** Tamanho e data de modificação (ms). */
  s: number;
  m: number;
  /** Blocos, por ordem. */
  c: string[];
  /** Pasta vazia (sem blocos). */
  d?: true;
}

/** Uma "fotografia" de tudo num momento: a lista de ficheiros e os blocos de cada um. */
export interface Snapshot {
  version: 1;
  createdAt: string;
  /** As pastas dos discos incluídas: id → nome e caminho no servidor de origem. */
  externals: Record<string, { name: string; path: string }>;
  entries: SnapshotEntry[];
}

export class WrongPasswordError extends Error {}

const chunkName = (id: string) => `data/${id.slice(0, 2)}/${id}`;
const snapshotName = (id: string) => `snapshots/${id}`;

/** Nome de um backup a partir da data (ordena bem e não tem ":" — Windows não gosta). */
export function snapshotIdFor(date: Date): string {
  return date.toISOString().replace(/[:.]/g, '-');
}

/**
 * Um backup encriptado num destino. No destino ficam:
 *   config              as chaves, encriptadas com a password (sem ela não se lê nada)
 *   data/ab/ab12…       os blocos de ficheiros (cada um uma vez, mesmo que se repita)
 *   snapshots/<data>    a lista de ficheiros de cada backup (comprimida e encriptada)
 */
export class BackupRepo {
  readonly target: BackupTarget;
  private readonly keys: RepoKeys;
  /** Blocos que já estão no destino (lidos no início de cada backup). */
  private known: Set<string> | null = null;

  private constructor(target: BackupTarget, keys: RepoKeys) {
    this.target = target;
    this.keys = keys;
  }

  /**
   * Abre o backup que já estiver no destino (com a password) ou cria um novo se estiver vazio.
   * Assim, depois de reinstalar o servidor, basta indicar o mesmo destino e a mesma password.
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

  /** Lê do destino que blocos já existem. */
  async loadKnown(): Promise<Set<string>> {
    const names = await this.target.list('data/');
    this.known = new Set(names.map((n) => n.slice(n.lastIndexOf('/') + 1)));
    return this.known;
  }

  hasChunk(id: string): boolean {
    return this.known?.has(id) ?? false;
  }

  /** Guarda um bloco (se ainda não existir). Devolve o id e se foi mesmo enviado. */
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

  /** Os backups no destino, do mais antigo para o mais recente. */
  async listSnapshots(): Promise<string[]> {
    return (await this.target.list('snapshots/')).map((n) => n.slice('snapshots/'.length)).sort();
  }

  /**
   * Fica só com os [keep] backups mais recentes e apaga os blocos que nenhum deles usa.
   * Devolve quantos backups e blocos apagou.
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

// ---------------------------------------------------------------- ler e escrever ficheiros

/** Envia um ficheiro em blocos (vários ao mesmo tempo). Chama [onBytes] a cada bloco lido. */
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
    for (;;) {
      const buffer = Buffer.allocUnsafe(CHUNK_BYTES);
      let filled = 0;
      // read() pode devolver menos do que pedido: enche o bloco até ao fim ou ao fim do ficheiro.
      while (filled < CHUNK_BYTES) {
        const { bytesRead } = await handle.read(buffer, filled, CHUNK_BYTES - filled, null);
        if (bytesRead === 0) break;
        filled += bytesRead;
      }
      if (filled === 0) break;
      const data = buffer.subarray(0, filled);
      const slot = index++;
      const job = repo.putChunk(data).then(({ id, uploaded }) => {
        ids[slot] = id;
        onBytes(filled, uploaded ? filled : 0);
      });
      const tracked: Promise<void> = job.finally(() => pending.delete(tracked));
      pending.add(tracked);
      if (pending.size >= PARALLEL_UPLOADS) await Promise.race(pending);
      if (filled < CHUNK_BYTES) break;
    }
    await Promise.all(pending);
  } finally {
    await handle.close();
  }
  return ids;
}

/** Reconstrói um ficheiro a partir dos blocos (escreve ao lado e muda o nome no fim). */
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

/** Percorre uma pasta: ficheiros e pastas vazias, com caminhos relativos em "/". */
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
      return; // sem permissão: fica de fora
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
          // apagado entretanto
        }
      }
    }
  };
  await visit(root, '');
  return out;
}
