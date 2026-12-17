import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import { mimeTypeFor } from '../../storage/mime-types.ts';
import { resolveInside, toRelative } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { FileToServe, SpaceContext } from '../files/files.service.ts';

/** A previous version of a file. */
export interface FileVersion {
  id: number;
  size: number;
  /** The file's modification time in that version. */
  modifiedAt: string;
  /** When it was replaced (and became a version). */
  createdAt: string;
}

interface Row {
  id: number;
  space: Space;
  owner_id: number | null;
  path: string;
  size: number;
  modified_at: string;
  created_at: string;
}

const toVersion = (r: Row): FileVersion => ({
  id: r.id,
  size: r.size,
  modifiedAt: r.modified_at,
  createdAt: r.created_at,
});

export interface VersionsOptions {
  /** How many versions to keep per file (the most recent). */
  keep: number;
  /** How many days to keep each version. */
  days: number;
}

/**
 * File versions: when a file is REPLACED (uploading with "Replace", or
 * restoring a version), the previous one isn't lost: it goes to `system/versions/<id>` and can be
 * viewed, downloaded and restored. Keeps the last [keep] of each file for [days]
 * days. Versions don't count toward quotas.
 *
 * They're tied to the path in the owner's space: renaming or moving the file leaves the
 * old versions behind (they're deleted by retention). Disk folders have no versions.
 */
export class VersionsService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly options: VersionsOptions;

  constructor(db: Database, layout: StorageLayout, options: VersionsOptions) {
    this.db = db;
    this.layout = layout;
    this.options = options;
  }

  private get dir(): string {
    return path.join(this.layout.systemDir, 'versions');
  }

  private fileOf(id: number): string {
    return path.join(this.dir, String(id));
  }

  /** Owner and path (relative to the space) of a file in the context. */
  private async locate(ctx: SpaceContext, relPath: string) {
    if (ctx.external) throw new AppError('VERSIONS_UNAVAILABLE');
    const root = await this.layout.rootOf(ctx);
    const base = await this.layout.baseOf(ctx);
    const absolute = resolveInside(root, relPath);
    if (absolute === root) throw new AppError('NOT_A_FILE');
    return {
      absolute,
      space: ctx.space,
      ownerId: ctx.space === 'personal' ? ctx.userId : null,
      rel: toRelative(base, absolute),
    };
  }

  /**
   * Saves the file at [absolute] as a version (moves it out of the path).
   * Called before replacing it. Returns `false` if there was no file.
   */
  async saveCurrent(ctx: SpaceContext, absolute: string, now = new Date()): Promise<boolean> {
    if (ctx.external) return false;
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat?.isFile()) return false;
    const base = await this.layout.baseOf(ctx);
    const info = this.db
      .prepare(
        `INSERT INTO file_versions (space, owner_id, path, size, modified_at, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      )
      .run(
        ctx.space,
        ctx.space === 'personal' ? ctx.userId : null,
        toRelative(base, absolute),
        stat.size,
        stat.mtime.toISOString(),
        now.toISOString(),
      );
    const id = Number(info.lastInsertRowid);
    await fsp.mkdir(this.dir, { recursive: true });
    await fsp.rename(absolute, this.fileOf(id));
    await this.prune(
      ctx.space,
      ctx.space === 'personal' ? ctx.userId : null,
      toRelative(base, absolute),
    );
    return true;
  }

  /** A file's versions, newest to oldest. */
  async list(ctx: SpaceContext, relPath: string): Promise<FileVersion[]> {
    const { space, ownerId, rel } = await this.locate(ctx, relPath);
    return this.rows(space, ownerId, rel).map(toVersion);
  }

  /** A version's file, for downloading. */
  async file(ctx: SpaceContext, relPath: string, id: number): Promise<FileToServe> {
    const { space, ownerId, rel } = await this.locate(ctx, relPath);
    const row = this.find(space, ownerId, rel, id);
    const absolute = this.fileOf(row.id);
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat) throw new AppError('VERSION_NOT_FOUND');
    const name = path.posix.basename(rel);
    return {
      absolutePath: absolute,
      name,
      size: stat.size,
      mimeType: mimeTypeFor(name),
      modifiedAt: stat.mtime,
    };
  }

  /** Reverts to version [id]: the current file becomes a version and the chosen one takes its place. */
  async restore(ctx: SpaceContext, relPath: string, id: number): Promise<void> {
    const { absolute, space, ownerId, rel } = await this.locate(ctx, relPath);
    const row = this.find(space, ownerId, rel, id);
    const stored = this.fileOf(row.id);
    if (!fs.existsSync(stored)) throw new AppError('VERSION_NOT_FOUND');
    await this.saveCurrent(ctx, absolute);
    await fsp.mkdir(path.dirname(absolute), { recursive: true });
    await fsp.rename(stored, absolute);
    this.db.prepare('DELETE FROM file_versions WHERE id = ?').run(row.id);
  }

  /** Deletes versions older than [days] days (runs periodically). */
  async purgeExpired(now = new Date()): Promise<number> {
    const limit = new Date(now.getTime() - this.options.days * 86_400_000).toISOString();
    const old = this.db
      .prepare('SELECT * FROM file_versions WHERE created_at < ?')
      .all(limit) as unknown as Row[];
    for (const r of old) await this.remove(r.id);
    return old.length;
  }

  private rows(space: Space, ownerId: number | null, rel: string): Row[] {
    return this.db
      .prepare(
        `SELECT * FROM file_versions
          WHERE space = ? AND owner_id IS ? AND path = ?
          ORDER BY created_at DESC, id DESC`,
      )
      .all(space, ownerId, rel) as unknown as Row[];
  }

  private find(space: Space, ownerId: number | null, rel: string, id: number): Row {
    const row = this.rows(space, ownerId, rel).find((r) => r.id === id);
    if (!row) throw new AppError('VERSION_NOT_FOUND');
    return row;
  }

  /** Keeps only the [keep] most recent of this file. */
  private async prune(space: Space, ownerId: number | null, rel: string): Promise<void> {
    for (const r of this.rows(space, ownerId, rel).slice(this.options.keep)) {
      await this.remove(r.id);
    }
  }

  private async remove(id: number): Promise<void> {
    await fsp.rm(this.fileOf(id), { force: true });
    this.db.prepare('DELETE FROM file_versions WHERE id = ?').run(id);
  }
}
