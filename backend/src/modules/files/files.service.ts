import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { Transform } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { AppError } from '../../errors/app-error.ts';
import { mimeTypeFor } from '../../storage/mime-types.ts';
import { directoryUsage } from '../../storage/directory-usage.ts';
import { resolveInside, sanitizeName, toRelative, uniqueName } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { UsageKey, UsageTracker } from '../../storage/usage-tracker.ts';

export interface FileEntry {
  name: string;
  /** Path relative to the space root, with "/" (e.g. "fotos/praia.jpg"). */
  path: string;
  type: 'file' | 'folder';
  size: number | null;
  /** Folders: how many items they contain (to warn before deleting). Files: null. */
  itemCount: number | null;
  mimeType: string | null;
  modifiedAt: string;
}

export interface FileToServe {
  absolutePath: string;
  name: string;
  size: number;
  mimeType: string;
  modifiedAt: Date;
}

/** One part of a multipart upload (compatible with @fastify/multipart). */
export interface UploadPart {
  filename: string;
  file: NodeJS.ReadableStream & { truncated?: boolean };
}

/** Where each request goes: who the user is and which space they're working in. */
export interface SpaceContext {
  /** Owner of the space (in a shared folder, the folder's owner). */
  userId: number;
  space: Space;
  /** Shared folder: the folder's path in the owner's space, which becomes the "root". */
  root?: string;
  /** Who makes the request, if not the owner (shared folder). */
  actorId?: number;
  /**
   * A server disk folder attached to the cloud by the admin: the root is this (absolute) folder,
   * outside the storage. It doesn't count toward quotas and deleting there is permanent.
   */
  external?: { id: number; base: string };
}

/** Byte limit for an upload (quota) and the error to throw when it's exceeded. */
export interface UploadLimit {
  bytes: number;
  error: () => AppError;
}

const TEMP_SUFFIX = '.part';

/** A ZIP entry: a file (with its path on disk) or an empty folder. */
export interface ZipItem {
  /** Path inside the ZIP, with "/" (folders end in "/"). */
  name: string;
  /** File on disk; `null` = folder (to keep empty folders). */
  absolute: string | null;
}

/** How many recent files are returned, and the most that are scanned. */
export const RECENT_LIMIT = 50;
const RECENT_MAX_SCANNED = 100_000;

/** Max files in a ZIP (avoids requests that walk the whole disk). */
export const ZIP_MAX_ITEMS = 50_000;

/** Max search results (avoids huge responses). */
export const SEARCH_LIMIT = 200;

/** Lowercase and accent-free: "Férias" -> "ferias". */
export function normalizeForSearch(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();
}

/** Passes the data through but fails as soon as the total exceeds [maxBytes]. */
function byteLimiter(maxBytes: number, onExceeded: () => Error, counter: { bytes: number }) {
  return new Transform({
    transform(chunk: Buffer, _encoding, callback) {
      counter.bytes += chunk.length;
      if (counter.bytes > maxBytes) callback(onExceeded());
      else callback(null, chunk);
    },
  });
}

function isMissing(err: unknown): boolean {
  const code = (err as NodeJS.ErrnoException).code;
  return code === 'ENOENT' || code === 'ENOTDIR';
}

/** File operations within a space (personal or shared). */
export class FilesService {
  private readonly layout: StorageLayout;
  private readonly tracker: UsageTracker | undefined;

  constructor(layout: StorageLayout, tracker?: UsageTracker) {
    this.layout = layout;
    this.tracker = tracker;
  }

  private usageKey(ctx: SpaceContext): UsageKey {
    return ctx.space === 'shared' ? 'shared' : ctx.userId;
  }

  async list(ctx: SpaceContext, relPath: string): Promise<{ path: string; entries: FileEntry[] }> {
    const base = await this.layout.rootOf(ctx);
    const dir = resolveInside(base, relPath);

    let dirents: fs.Dirent[];
    try {
      dirents = await fsp.readdir(dir, { withFileTypes: true });
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'ENOTDIR') throw new AppError('NOT_A_FOLDER');
      if (isMissing(err)) throw new AppError('FILE_NOT_FOUND');
      throw err;
    }

    const entries = await Promise.all(
      dirents
        .filter((d) => !d.name.endsWith(TEMP_SUFFIX)) // uploads in progress
        .filter((d) => d.isFile() || d.isDirectory())
        .map((d) => this.describe(base, path.join(dir, d.name))),
    );
    const visible = entries.filter((e): e is FileEntry => e !== null);

    // Folders first, then by name ("natural" order: foto2 before foto10).
    visible.sort((a, b) =>
      a.type === b.type
        ? a.name.localeCompare(b.name, 'pt', { numeric: true, sensitivity: 'base' })
        : a.type === 'folder'
          ? -1
          : 1,
    );
    return { path: toRelative(base, dir), entries: visible };
  }

  /**
   * Saves the uploaded files. Each is first written to a temporary ".part"
   * file and only renamed at the end: half-written files never carry the final name.
   */
  async upload(
    ctx: SpaceContext,
    relPath: string,
    parts: AsyncIterable<UploadPart>,
    limit?: UploadLimit,
  ): Promise<FileEntry[]> {
    const base = await this.layout.rootOf(ctx);
    const dir = resolveInside(base, relPath);
    try {
      await fsp.mkdir(dir, { recursive: true });
    } catch (err) {
      const code = (err as NodeJS.ErrnoException).code;
      if (code === 'EEXIST' || code === 'ENOTDIR') throw new AppError('NOT_A_FOLDER');
      throw err;
    }

    const saved: FileEntry[] = [];
    // Bytes already received in this request (all files), to apply the quota to the total.
    const counter = { bytes: 0 };
    for await (const part of parts) {
      const name = sanitizeName(part.filename);
      const temp = path.join(dir, `.${crypto.randomUUID()}${TEMP_SUFFIX}`);
      try {
        if (limit && limit.bytes !== Infinity) {
          // The quota is checked WHILE data arrives: nothing is ever written beyond the limit.
          await pipeline(
            part.file,
            byteLimiter(limit.bytes, limit.error, counter),
            fs.createWriteStream(temp),
          );
        } else {
          await pipeline(part.file, fs.createWriteStream(temp));
        }
        if (part.file.truncated) throw new AppError('FILE_TOO_LARGE', { details: { name } });
        // The final name is only chosen at the end, to reduce collisions between parallel uploads.
        const finalPath = path.join(dir, uniqueName(dir, name));
        await fsp.rename(temp, finalPath);
        const entry = (await this.describe(base, finalPath))!;
        saved.push(entry);
        if (!ctx.external) this.tracker?.add(this.usageKey(ctx), entry.size ?? 0);
      } catch (err) {
        await fsp.rm(temp, { force: true });
        throw err;
      }
    }

    if (saved.length === 0) throw new AppError('NO_FILES_UPLOADED');
    return saved;
  }

  /** File info for sending it to the client (download or preview). */
  async getFile(ctx: SpaceContext, relPath: string): Promise<FileToServe> {
    const base = await this.layout.rootOf(ctx);
    const absolutePath = resolveInside(base, relPath);
    const stat = await fsp.stat(absolutePath).catch((err: unknown) => {
      if (isMissing(err)) throw new AppError('FILE_NOT_FOUND');
      throw err;
    });
    if (!stat.isFile()) throw new AppError('NOT_A_FILE');

    const name = path.basename(absolutePath);
    return {
      absolutePath,
      name,
      size: stat.size,
      mimeType: mimeTypeFor(name),
      modifiedAt: stat.mtime,
    };
  }

  /**
   * Searches by name in [relPath] and all subfolders.
   * Every word of [query] must appear in the name, ignoring case and
   * accents ("ferias 2024" finds "Férias de verão 2024"). Stops after [limit].
   */
  async search(
    ctx: SpaceContext,
    relPath: string,
    query: string,
    limit = SEARCH_LIMIT,
  ): Promise<{ entries: FileEntry[]; truncated: boolean }> {
    const base = await this.layout.rootOf(ctx);
    const start = resolveInside(base, relPath);
    const terms = normalizeForSearch(query).split(/\s+/).filter(Boolean);
    if (terms.length === 0) return { entries: [], truncated: false };

    const found: string[] = [];
    let truncated = false;
    // Breadth-first: results closest to the current folder come first.
    const queue = [start];
    while (queue.length > 0 && !truncated) {
      const dir = queue.shift()!;
      const dirents = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
      for (const d of dirents) {
        if (d.name.endsWith(TEMP_SUFFIX) || !(d.isFile() || d.isDirectory())) continue;
        const full = path.join(dir, d.name);
        if (d.isDirectory()) queue.push(full);
        const name = normalizeForSearch(d.name);
        if (!terms.every((t) => name.includes(t))) continue;
        if (found.length >= limit) {
          truncated = true;
          break;
        }
        found.push(full);
      }
    }
    // Describes all results at once (in parallel), in the same order.
    const described = await Promise.all(found.map((f) => this.describe(base, f)));
    return { entries: described.filter((e): e is FileEntry => e !== null), truncated };
  }

  /**
   * Renames a file or folder (it stays in the same folder).
   * Allows changing only the case ("foto.JPG" -> "foto.jpg"), even on Windows.
   */
  async rename(ctx: SpaceContext, relPath: string, rawName: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const source = resolveInside(base, relPath);
    if (source === base) throw new AppError('CANNOT_RENAME_ROOT');
    if (!fs.existsSync(source)) throw new AppError('FILE_NOT_FOUND');

    const name = sanitizeName(rawName);
    const current = path.basename(source);
    if (name === current) return (await this.describe(base, source))!;

    const target = path.join(path.dirname(source), name);
    const onlyCaseChanges = name.toLowerCase() === current.toLowerCase();
    if (!onlyCaseChanges && fs.existsSync(target)) throw new AppError('ALREADY_EXISTS');
    await fsp.rename(source, target);
    return (await this.describe(base, target))!;
  }

  async createFolder(ctx: SpaceContext, parentPath: string, rawName: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const parent = resolveInside(base, parentPath);
    const parentStat = await fsp.stat(parent).catch(() => null);
    if (!parentStat) throw new AppError('FILE_NOT_FOUND');
    if (!parentStat.isDirectory()) throw new AppError('NOT_A_FOLDER');

    const folder = path.join(parent, sanitizeName(rawName));
    try {
      await fsp.mkdir(folder);
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'EEXIST') throw new AppError('ALREADY_EXISTS');
      throw err;
    }
    return (await this.describe(base, folder))!;
  }

  /**
   * Copies or moves [relPaths] (from [from]'s space) to folder [toPath] in space [toSpace].
   * Validates everything before touching anything. Names taken at the destination become "name (1)".
   * [limit] = available quota at the destination (only what takes up new space counts).
   */
  async transfer(
    op: 'copy' | 'move',
    from: SpaceContext,
    relPaths: string[],
    toSpace: Space,
    toPath: string,
    limit?: UploadLimit,
  ): Promise<FileEntry[]> {
    const srcBase = await this.layout.rootOf(from);
    // In a shared folder (or a disk folder) copy/move only stays inside it.
    const destBase =
      from.root !== undefined || from.external
        ? srcBase
        : await this.layout.spaceRoot(toSpace, from.userId);
    const destDir = resolveInside(destBase, toPath);
    const destStat = await fsp.stat(destDir).catch(() => null);
    if (!destStat) throw new AppError('FILE_NOT_FOUND', { details: { path: toPath } });
    if (!destStat.isDirectory()) throw new AppError('NOT_A_FOLDER');

    const sources = relPaths.map((rel) => {
      const src = resolveInside(srcBase, rel);
      if (src === srcBase)
        throw new AppError('INVALID_DESTINATION', {
          key: 'error.cannotMoveRoot',
        });
      if (!fs.existsSync(src)) throw new AppError('FILE_NOT_FOUND', { details: { path: rel } });
      // A folder can't go inside itself.
      if (destDir === src || destDir.startsWith(src + path.sep)) {
        throw new AppError('INVALID_DESTINATION', {
          key: 'error.folderIntoItself',
          details: { path: rel },
        });
      }
      return src;
    });

    // Quota: copying takes new space; moving only if it changes space.
    const changesSpace = from.space !== toSpace;
    if (limit && limit.bytes !== Infinity && (op === 'copy' || changesSpace)) {
      let needed = 0;
      for (const src of sources) needed += (await directoryUsageOrFile(src)).bytes;
      if (needed > limit.bytes) throw limit.error();
    }

    const result: FileEntry[] = [];
    for (const src of sources) {
      // Moving to the folder it's already in: no-op.
      if (op === 'move' && !changesSpace && path.dirname(src) === destDir) {
        result.push((await this.describe(destBase, src))!);
        continue;
      }
      const dest = path.join(destDir, uniqueName(destDir, path.basename(src)));
      if (op === 'copy') {
        await fsp.cp(src, dest, { recursive: true, errorOnExist: true, force: false });
      } else {
        try {
          await fsp.rename(src, dest);
        } catch (err) {
          // Different disks (could happen in the future with multiple disks): copy and delete.
          if ((err as NodeJS.ErrnoException).code !== 'EXDEV') throw err;
          await fsp.cp(src, dest, { recursive: true, errorOnExist: true, force: false });
          await fsp.rm(src, { recursive: true, force: true });
        }
      }
      result.push((await this.describe(destBase, dest))!);
    }

    this.tracker?.invalidate(this.usageKey(from));
    this.tracker?.invalidate(this.usageKey({ space: toSpace, userId: from.userId }));
    return result;
  }

  /** Deletes a file or a folder (with everything inside it). */
  /**
   * What goes into a ZIP with [relPaths] (files and folders, with everything inside).
   * Also returns the suggested name: the folder/file's own, if there's just one, else "meu-cloud".
   * Names inside the ZIP start at the chosen item (they don't reveal the folders above).
   */
  async zipItems(
    ctx: SpaceContext,
    relPaths: string[],
  ): Promise<{ name: string; items: ZipItem[] }> {
    const base = await this.layout.rootOf(ctx);
    const items: ZipItem[] = [];
    const add = (item: ZipItem) => {
      if (items.length >= ZIP_MAX_ITEMS) {
        throw new AppError('VALIDATION_ERROR', {
          key: 'error.zipTooManyItems',
          params: { max: ZIP_MAX_ITEMS },
        });
      }
      items.push(item);
    };
    const walk = async (absolute: string, name: string): Promise<void> => {
      const stat = await fsp.stat(absolute).catch(() => null);
      if (!stat) throw new AppError('FILE_NOT_FOUND', { details: { path: name } });
      if (stat.isFile()) return add({ name, absolute });
      add({ name: `${name}/`, absolute: null });
      for (const d of await fsp.readdir(absolute, { withFileTypes: true })) {
        if (d.name.endsWith(TEMP_SUFFIX)) continue; // uploads in progress
        if (d.isFile() || d.isDirectory()) {
          await walk(path.join(absolute, d.name), `${name}/${d.name}`);
        }
      }
    };
    const used = new Set<string>();
    for (const rel of relPaths) {
      const absolute = resolveInside(base, rel);
      if (absolute === base) throw new AppError('INVALID_PATH');
      let top = path.basename(absolute);
      // Two items with the same name (from different folders): "name (1)".
      for (let i = 1; used.has(top); i++) top = `${path.basename(absolute)} (${i})`;
      used.add(top);
      await walk(absolute, top);
    }
    const single = relPaths.length === 1 ? path.basename(resolveInside(base, relPaths[0]!)) : null;
    return { name: single ?? 'meu-cloud', items };
  }

  /**
   * The most recently modified (or uploaded) files across the whole space. Walks the
   * disk (like search) and keeps the [limit] most recent.
   */
  async recent(ctx: SpaceContext, limit = RECENT_LIMIT): Promise<FileEntry[]> {
    const base = await this.layout.rootOf(ctx);
    const files: { full: string; mtime: number }[] = [];
    const queue = [base];
    while (queue.length > 0 && files.length < RECENT_MAX_SCANNED) {
      const dir = queue.shift()!;
      const dirents = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
      const inDir: string[] = [];
      for (const d of dirents) {
        if (d.name.endsWith(TEMP_SUFFIX)) continue;
        const full = path.join(dir, d.name);
        if (d.isDirectory()) queue.push(full);
        else if (d.isFile()) inDir.push(full);
      }
      // Dates of a folder's files are read in parallel (not one by one).
      const stats = await Promise.all(inDir.map((f) => fsp.stat(f).catch(() => null)));
      stats.forEach((stat, i) => {
        if (stat) files.push({ full: inDir[i]!, mtime: stat.mtimeMs });
      });
    }
    files.sort((a, b) => b.mtime - a.mtime);
    const entries = await Promise.all(
      files.slice(0, limit).map((f) => this.describe(base, f.full)),
    );
    return entries.filter((e): e is FileEntry => e !== null);
  }

  /** Describes [relPath] if it exists (`null` otherwise). For favorites. */
  async find(ctx: SpaceContext, relPath: string): Promise<FileEntry | null> {
    const base = await this.layout.rootOf(ctx);
    return this.describe(base, resolveInside(base, relPath));
  }

  async remove(ctx: SpaceContext, relPath: string): Promise<void> {
    const base = await this.layout.rootOf(ctx);
    const target = resolveInside(base, relPath);
    if (target === base) throw new AppError('CANNOT_DELETE_ROOT');
    if (!fs.existsSync(target)) throw new AppError('FILE_NOT_FOUND');
    await fsp.rm(target, { recursive: true, force: true });
    this.tracker?.invalidate(this.usageKey(ctx));
  }

  /** Entry for a file already inside the space (e.g. a just-completed upload). */
  async describeEntry(ctx: SpaceContext, absolute: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const entry = await this.describe(base, absolute);
    if (!entry) throw new AppError('FILE_NOT_FOUND');
    return entry;
  }

  private async describe(base: string, absolute: string): Promise<FileEntry | null> {
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat) return null; // deleted in the meantime
    const name = path.basename(absolute);
    const isDir = stat.isDirectory();
    const itemCount = isDir
      ? (await fsp.readdir(absolute).catch(() => [])).filter((n) => !n.endsWith(TEMP_SUFFIX)).length
      : null;
    return {
      name,
      path: toRelative(base, absolute),
      type: isDir ? 'folder' : 'file',
      size: isDir ? null : stat.size,
      itemCount,
      mimeType: isDir ? null : mimeTypeFor(name),
      modifiedAt: stat.mtime.toISOString(),
    };
  }
}

/** Space used by a file or a whole folder. */
async function directoryUsageOrFile(target: string): Promise<{ bytes: number }> {
  const stat = await fsp.stat(target);
  return stat.isDirectory() ? directoryUsage(target) : { bytes: stat.size };
}
