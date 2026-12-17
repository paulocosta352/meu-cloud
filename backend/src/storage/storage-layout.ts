import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../errors/app-error.ts';

/** The two kinds of space that exist. */
import { resolveInside } from './safe-path.ts';

export const SPACES = ['personal', 'shared'] as const;
export type Space = (typeof SPACES)[number];

export const MARKER_FILENAME = '.meu-cloud-storage';

/**
 * Knows how the storage is laid out on disk:
 *
 *   <storageDir>/
 *     .meu-cloud-storage   marker file (proves the right disk is mounted)
 *     system/              database
 *     users/<id>/          each user's personal space
 *     shared/              space shared by everyone
 *
 * WHY the marker? On Linux, if the DAS disk disconnects, the mount point
 * (e.g. /mnt/cloud) still exists but EMPTY, on the system disk. Without this
 * check, the server would accept uploads there — files outside the redundancy
 * that would "vanish" when the disk came back.
 */
export class StorageLayout {
  readonly root: string;
  readonly usersDir: string;
  readonly sharedDir: string;
  readonly systemDir: string;
  /** Trash: each deleted item lives in trash/<id>/<original name>. */
  readonly trashDir: string;
  readonly markerFile: string;
  private readonly requireMarker: boolean;

  constructor(root: string, requireMarker: boolean) {
    this.root = path.resolve(root);
    this.usersDir = path.join(this.root, 'users');
    this.sharedDir = path.join(this.root, 'shared');
    this.systemDir = path.join(this.root, 'system');
    this.trashDir = path.join(this.root, 'trash');
    this.markerFile = path.join(this.root, MARKER_FILENAME);
    this.requireMarker = requireMarker;
  }

  /** Prepares a new storage (creates the folders and the marker). Used by the CLI. */
  initialize(): void {
    for (const dir of [this.usersDir, this.sharedDir, this.systemDir, this.trashDir]) {
      fs.mkdirSync(dir, { recursive: true });
    }
    if (!fs.existsSync(this.markerFile)) {
      fs.writeFileSync(
        this.markerFile,
        `Meu Cloud storage root. Não apagar.\ncreated=${new Date().toISOString()}\n`,
      );
    }
  }

  isAvailable(): boolean {
    return this.requireMarker ? fs.existsSync(this.markerFile) : fs.existsSync(this.root);
  }

  /** Throws STORAGE_UNAVAILABLE if the disk isn't available. */
  assertAvailable(): void {
    if (!this.isAvailable()) throw new AppError('STORAGE_UNAVAILABLE');
  }

  /** A user's personal folder (identified by id, which is never reused). */
  userDir(userId: number): string {
    return path.join(this.usersDir, String(userId));
  }

  /** Base folder of a space for a user; creates it if it doesn't exist yet. */
  /**
   * Root of a context: the space's, or a folder inside it when the request comes from a
   * folder shared by someone else (`root` = folder path in the owner's space).
   */
  async rootOf(ctx: {
    space: Space;
    userId: number;
    root?: string;
    external?: { base: string };
  }): Promise<string> {
    const base = await this.baseOf(ctx);
    if (ctx.root === undefined) return base;
    const dir = resolveInside(base, ctx.root);
    const stat = await fsp.stat(dir).catch(() => null);
    // The shared folder was deleted or renamed.
    if (!stat?.isDirectory()) throw new AppError('SHARE_NOT_FOUND');
    return dir;
  }

  /**
   * Base that a request's paths are relative to: the disk folder (folders attached by the
   * admin) or the space root.
   */
  async baseOf(ctx: {
    space: Space;
    userId: number;
    external?: { base: string };
  }): Promise<string> {
    if (!ctx.external) return this.spaceRoot(ctx.space, ctx.userId);
    const stat = await fsp.stat(ctx.external.base).catch(() => null);
    // That folder's disk was disconnected (or the folder moved).
    if (!stat?.isDirectory()) throw new AppError('EXTERNAL_UNAVAILABLE');
    return ctx.external.base;
  }

  async spaceRoot(space: Space, userId: number): Promise<string> {
    this.assertAvailable();
    const dir = space === 'shared' ? this.sharedDir : this.userDir(userId);
    await fsp.mkdir(dir, { recursive: true });
    return dir;
  }

  /** Total/free space of the disk holding the storage. */
  async diskUsage(): Promise<{ totalBytes: number; freeBytes: number }> {
    const stats = await fsp.statfs(this.root);
    return { totalBytes: stats.blocks * stats.bsize, freeBytes: stats.bavail * stats.bsize };
  }
}
