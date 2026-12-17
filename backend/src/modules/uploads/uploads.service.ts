import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Readable } from 'node:stream';
import { AppError } from '../../errors/app-error.ts';
import { resolveInside, sanitizeName, toRelative, uniqueName } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { UsageTracker } from '../../storage/usage-tracker.ts';
import type { FileEntry, FilesService, SpaceContext } from '../files/files.service.ts';
import type { QuotaService } from '../storage/quota.service.ts';
import { allowanceFor, quotaExceeded } from '../storage/quota.service.ts';
import type { VersionsService } from '../versions/versions.service.ts';
import type { PendingUpload, UploadsRepository } from './uploads.repository.ts';

/**
 * Path of the destination folder, safe and with valid names.
 *
 * First blocks escapes ("../"). Then, each path segment that DOESN'T EXIST YET gets its
 * name sanitized like file names (e.g. a Mac folder "Fotos: 2024" becomes "Fotos_ 2024"); the
 * ones that already exist are kept as-is, so files land in the right folder.
 */
export function cleanFolderPath(base: string, folder: string): string {
  const relative = toRelative(base, resolveInside(base, folder));
  let current = base;
  for (const part of relative.split('/').filter(Boolean)) {
    const existing = path.join(current, part);
    current = fs.existsSync(existing) ? existing : path.join(current, sanitizeName(part));
  }
  return toRelative(base, current);
}

/** Creates the folder (and its parents). If any of them is a file: NOT_A_FOLDER. */
async function ensureFolder(dir: string): Promise<void> {
  try {
    await fsp.mkdir(dir, { recursive: true });
  } catch (err) {
    const code = (err as NodeJS.ErrnoException).code;
    if (code === 'EEXIST' || code === 'ENOTDIR' || code === 'ENOENT') {
      throw new AppError('NOT_A_FOLDER', { key: 'error.destinationIsFile' });
    }
    throw err;
  }
}

/** Chunk size suggested to the app (each PATCH may carry up to this size). */
export const UPLOAD_CHUNK_BYTES = 8 * 1024 * 1024;

/** Uploads idle for longer than this are deleted (the app gave up). */
export const UPLOAD_EXPIRY_MS = 24 * 60 * 60 * 1000;

export interface UploadStatus {
  id: string;
  name: string;
  folder: string;
  size: number;
  /** Bytes already received: this is where the app resumes from. */
  offset: number;
  chunkSize: number;
}

/**
 * RESUMABLE uploads (same principle as the tus protocol):
 *
 *   1. create  -> the app gives name, folder and size; the server checks quota and
 *                 size right here and returns an id.
 *   2. append  -> the app sends chunks, stating which byte they start at (offset). The server
 *                 only accepts it if it matches what it already has; appends to the .part.
 *   3. status  -> after a network failure, the app asks how much arrived and resumes.
 *   4. when the last byte arrives, the .part moves to the destination folder (atomic rename).
 *
 * The source of truth for "how much arrived" is the temporary file's size on disk, not a
 * counter in the database: if the connection drops mid-chunk, whatever was written
 * counts, and the app resumes exactly from there.
 */
export class UploadsService {
  private readonly layout: StorageLayout;
  private readonly repo: UploadsRepository;
  private readonly files: FilesService;
  private readonly quotas: QuotaService;
  private readonly tracker: UsageTracker | undefined;
  private readonly maxFileBytes: number;
  private readonly externalBase: ((id: number) => string) | undefined;
  private readonly versions: VersionsService | undefined;
  /** Ids with a chunk being written right now (prevents two concurrent PATCHes). */
  private readonly busy = new Set<string>();

  constructor(deps: {
    layout: StorageLayout;
    repo: UploadsRepository;
    files: FilesService;
    quotas: QuotaService;
    tracker?: UsageTracker;
    maxFileBytes: number;
    /** Where a disk folder is (to finish an upload into it). */
    externalBase?: (id: number) => string;
    /** Saves the replaced file as a version ("Replace"). */
    versions?: VersionsService;
  }) {
    this.versions = deps.versions;
    this.externalBase = deps.externalBase;
    this.layout = deps.layout;
    this.repo = deps.repo;
    this.files = deps.files;
    this.quotas = deps.quotas;
    this.tracker = deps.tracker;
    this.maxFileBytes = deps.maxFileBytes;
  }

  get uploadsDir(): string {
    return path.join(this.layout.systemDir, 'uploads');
  }

  async create(
    ctx: SpaceContext,
    folder: string,
    rawName: string,
    size: number,
    now = new Date(),
    replace = false,
  ): Promise<UploadStatus> {
    const name = sanitizeName(rawName);
    if (size > this.maxFileBytes) {
      throw new AppError('FILE_TOO_LARGE', { details: { name, maxBytes: this.maxFileBytes } });
    }
    // The folder is stored relative to the SPACE root (in a shared folder, the request
    // root is the folder itself).
    const root = await this.layout.rootOf(ctx);
    const base = await this.layout.baseOf(ctx);
    const cleanFolder = toRelative(base, resolveInside(root, cleanFolderPath(root, folder)));

    const allowance = await allowanceFor(this.quotas, ctx);
    if (size > allowance.bytes) throw quotaExceeded(allowance.limitedBy);

    // The destination folder (and the subfolders of a "upload folder") is created now: a conflict
    // (e.g. a FILE already exists with the name of one of the folders) is detected before uploading.
    await ensureFolder(resolveInside(base, cleanFolder));

    const upload: PendingUpload = {
      id: crypto.randomUUID(),
      userId: ctx.actorId ?? ctx.userId,
      ownerId: ctx.userId,
      space: ctx.space,
      externalId: ctx.external?.id ?? null,
      // Disk folders have no versions: there it always becomes "name (1)".
      replace: replace && !ctx.external,
      folder: cleanFolder,
      name,
      size,
      createdAt: now.toISOString(),
      updatedAt: now.toISOString(),
    };
    await fsp.mkdir(this.uploadsDir, { recursive: true });
    await fsp.writeFile(this.tempFile(upload.id), '');
    this.repo.insert(upload);
    return this.toStatus(upload, 0);
  }

  async status(userId: number, id: string): Promise<UploadStatus> {
    const upload = this.get(userId, id);
    return this.toStatus(upload, await this.offsetOf(upload));
  }

  /**
   * Appends the bytes of [data] starting at [offset]. Returns the new status and, if the
   * file is complete, the final entry in the destination folder.
   */
  async append(
    userId: number,
    id: string,
    offset: number,
    data: Readable,
    now = new Date(),
  ): Promise<{ status: UploadStatus; item: FileEntry | null }> {
    const upload = this.get(userId, id);
    if (this.busy.has(id)) {
      throw new AppError('UPLOAD_CONFLICT', { key: 'error.uploadBusy' });
    }
    this.busy.add(id);
    try {
      const current = await this.offsetOf(upload);
      if (offset !== current) {
        throw new AppError('UPLOAD_CONFLICT', {
          key: 'error.uploadOffsetMismatch',
          details: { offset: current },
        });
      }
      // Writes piece by piece, waiting for each to reach the disk before reading the
      // next: if the connection drops, everything received so far is written and counts.
      let room = upload.size - current;
      const file = await fsp.open(this.tempFile(id), 'a');
      try {
        for await (const chunk of data as AsyncIterable<Buffer>) {
          if (chunk.length > room) {
            // More data than the announced size: keep only what fits and reject the rest.
            if (room > 0) await file.write(chunk.subarray(0, room));
            data.destroy();
            throw new AppError('FILE_TOO_LARGE', {
              key: 'error.uploadTooMuchData',
            });
          }
          await file.write(chunk);
          room -= chunk.length;
        }
      } finally {
        await file.close();
        this.repo.touch(id, now.toISOString());
      }

      const newOffset = await this.offsetOf(upload);
      if (newOffset < upload.size) {
        return { status: this.toStatus(upload, newOffset), item: null };
      }
      const item = await this.finish(upload);
      return { status: this.toStatus(upload, newOffset), item };
    } finally {
      this.busy.delete(id);
    }
  }

  async cancel(userId: number, id: string): Promise<void> {
    const upload = this.get(userId, id);
    await fsp.rm(this.tempFile(upload.id), { force: true });
    this.repo.delete(upload.id);
  }

  /** Deletes abandoned uploads (idle for 24 h) and .part files with no record. */
  async purgeStale(now = new Date()): Promise<number> {
    const stale = this.repo.staleBefore(new Date(now.getTime() - UPLOAD_EXPIRY_MS).toISOString());
    for (const upload of stale) {
      await fsp.rm(this.tempFile(upload.id), { force: true });
      this.repo.delete(upload.id);
    }
    const known = this.repo.allIds();
    const files = await fsp.readdir(this.uploadsDir).catch(() => [] as string[]);
    for (const file of files) {
      const id = file.replace(/\.part$/, '');
      if (file.endsWith('.part') && !known.has(id) && !this.busy.has(id)) {
        await fsp.rm(path.join(this.uploadsDir, file), { force: true });
      }
    }
    return stale.length;
  }

  /** Last byte arrived: move to the destination folder with a free name. */
  private async finish(upload: PendingUpload): Promise<FileEntry> {
    const external =
      upload.externalId != null && this.externalBase
        ? { id: upload.externalId, base: this.externalBase(upload.externalId) }
        : undefined;
    const ctx: SpaceContext = { userId: upload.ownerId, space: upload.space, external };
    const base = await this.layout.baseOf(ctx);
    const dir = resolveInside(base, upload.folder);
    await fsp.mkdir(dir, { recursive: true });
    // "Replace": the file with the same name becomes the previous version and the new one takes its place.
    const target = path.join(dir, upload.name);
    const replaced =
      upload.replace && this.versions ? await this.versions.saveCurrent(ctx, target) : false;
    const finalPath = replaced ? target : path.join(dir, uniqueName(dir, upload.name));
    await moveFile(this.tempFile(upload.id), finalPath);
    this.repo.delete(upload.id);
    if (!external) {
      this.tracker?.add(upload.space === 'shared' ? 'shared' : upload.ownerId, upload.size);
    }
    return this.files.describeEntry(ctx, finalPath);
  }

  /** The user's own upload (someone else's = "not found"). */
  private get(userId: number, id: string): PendingUpload {
    const upload = this.repo.findById(id);
    if (!upload || upload.userId !== userId) throw new AppError('UPLOAD_NOT_FOUND');
    return upload;
  }

  private async offsetOf(upload: PendingUpload): Promise<number> {
    const stat = await fsp.stat(this.tempFile(upload.id)).catch(() => null);
    if (!stat) throw new AppError('UPLOAD_NOT_FOUND');
    return stat.size;
  }

  private tempFile(id: string): string {
    return path.join(this.uploadsDir, `${id}.part`);
  }

  private toStatus(upload: PendingUpload, offset: number): UploadStatus {
    return {
      id: upload.id,
      name: upload.name,
      folder: upload.folder,
      size: upload.size,
      offset,
      chunkSize: UPLOAD_CHUNK_BYTES,
    };
  }
}

/**
 * Moves the file. To another disk (disk folders attached by the admin)
 * `rename` doesn't work (EXDEV): copy and delete the original.
 */
async function moveFile(from: string, to: string): Promise<void> {
  try {
    await fsp.rename(from, to);
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code !== 'EXDEV') throw err;
    await fsp.copyFile(from, to);
    await fsp.rm(from, { force: true });
  }
}
