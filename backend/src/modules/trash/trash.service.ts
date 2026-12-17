import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import { directoryUsage } from '../../storage/directory-usage.ts';
import { resolveInside, toRelative, uniqueName } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { UsageTracker } from '../../storage/usage-tracker.ts';
import type { SpaceContext } from '../files/files.service.ts';
import type { TrashItem, TrashRepository } from './trash.repository.ts';

/** How long an item stays in the Trash by default (TRASH_RETENTION_HOURS changes it). */
export const TRASH_RETENTION_MS = 2 * 60 * 60 * 1000;

/** A Trash item as sent to the client. */
export interface PublicTrashItem {
  id: number;
  name: string;
  originalPath: string;
  type: 'file' | 'folder';
  size: number;
  files: number;
  deletedAt: string;
  expiresAt: string;
}

function toPublic(item: TrashItem): PublicTrashItem {
  return {
    id: item.id,
    name: item.name,
    originalPath: item.originalPath,
    type: item.type,
    size: item.size,
    files: item.files,
    deletedAt: item.deletedAt,
    expiresAt: item.expiresAt,
  };
}

/**
 * Trash: instead of deleting, the item is MOVED (rename, instant and atomic on the same disk)
 * to trash/<id>/<name>. It can be restored within the configured period (2 h by default); after that, or if
 * deleted manually, it's removed from disk for good.
 *
 * Each space has its own Trash: the personal one is only seen by its owner; the shared one by everyone.
 */
export class TrashService {
  private readonly layout: StorageLayout;
  private readonly repo: TrashRepository;
  private readonly tracker: UsageTracker | undefined;
  private readonly retentionMs: number;

  constructor(
    layout: StorageLayout,
    repo: TrashRepository,
    tracker?: UsageTracker,
    retentionMs = TRASH_RETENTION_MS,
  ) {
    this.layout = layout;
    this.repo = repo;
    this.tracker = tracker;
    this.retentionMs = retentionMs;
  }

  /** Trash retention in hours, for the app to display. */
  get retentionHours(): number {
    return this.retentionMs / 3_600_000;
  }

  /** Moves [relPaths] to the Trash. Validates ALL of them before moving any. */
  async moveToTrash(
    ctx: SpaceContext,
    relPaths: string[],
    now = new Date(),
  ): Promise<PublicTrashItem[]> {
    if (ctx.external) return this.deleteOnDisk(ctx, relPaths);
    const base = await this.layout.rootOf(ctx);
    // In the Trash, the original location is relative to the SPACE root (in a shared folder, the
    // request root is the folder): that way the owner restores it to the right place.
    const spaceBase = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const targets = relPaths.map((rel) => {
      const target = resolveInside(base, rel);
      if (target === base) throw new AppError('CANNOT_DELETE_ROOT');
      if (!fs.existsSync(target)) throw new AppError('FILE_NOT_FOUND', { details: { path: rel } });
      return target;
    });
    // If the same item (or a folder and something inside it) is repeated, only the topmost is moved.
    const unique = targets.filter(
      (t, i) =>
        targets.indexOf(t) === i && !targets.some((other) => t.startsWith(other + path.sep)),
    );

    await fsp.mkdir(this.layout.trashDir, { recursive: true });
    const moved: PublicTrashItem[] = [];
    for (const target of unique) {
      const stat = await fsp.stat(target);
      const isDir = stat.isDirectory();
      const usage = isDir ? await directoryUsage(target) : { bytes: stat.size, files: 1 };
      const item = this.repo.insert({
        space: ctx.space,
        ownerId: ctx.space === 'personal' ? ctx.userId : null,
        originalPath: toRelative(spaceBase, target),
        name: path.basename(target),
        type: isDir ? 'folder' : 'file',
        size: usage.bytes,
        files: usage.files,
        deletedBy: ctx.userId,
        deletedAt: now.toISOString(),
        expiresAt: new Date(now.getTime() + this.retentionMs).toISOString(),
      });
      const holder = this.itemDir(item.id);
      try {
        await fsp.mkdir(holder, { recursive: true });
        await fsp.rename(target, path.join(holder, item.name));
      } catch (err) {
        this.repo.delete(item.id);
        await fsp.rm(holder, { recursive: true, force: true });
        throw err;
      }
      moved.push(toPublic(item));
    }
    this.tracker?.invalidate(this.usageKey(ctx));
    return moved;
  }

  list(ctx: SpaceContext): PublicTrashItem[] {
    return this.repo.list(ctx.space, this.ownerFor(ctx)).map(toPublic);
  }

  /**
   * Returns items to their original location (recreating missing folders). If something
   * with the same name already exists, it becomes "name (1)".
   */
  async restore(ctx: SpaceContext, ids: number[]): Promise<{ id: number; path: string }[]> {
    const items = ids.map((id) => this.get(ctx, id));
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const restored: { id: number; path: string }[] = [];
    for (const item of items) {
      const wanted = resolveInside(base, item.originalPath);
      const parent = path.dirname(wanted);
      await fsp.mkdir(parent, { recursive: true });
      const dest = path.join(parent, uniqueName(parent, item.name));
      await fsp.rename(path.join(this.itemDir(item.id), item.name), dest);
      await fsp.rm(this.itemDir(item.id), { recursive: true, force: true });
      this.repo.delete(item.id);
      restored.push({ id: item.id, path: toRelative(base, dest) });
    }
    this.tracker?.invalidate(this.usageKey(ctx));
    return restored;
  }

  /** Permanently deletes the given items. */
  async deletePermanently(ctx: SpaceContext, ids: number[]): Promise<void> {
    const items = ids.map((id) => this.get(ctx, id));
    for (const item of items) await this.purge(item);
  }

  /**
   * Disk folders attached by the admin: the Trash lives on the cloud disk and moving there would mean
   * copying (another disk). So deleting there is permanent; the app warns beforehand.
   */
  private async deleteOnDisk(ctx: SpaceContext, relPaths: string[]): Promise<PublicTrashItem[]> {
    const base = await this.layout.rootOf(ctx);
    const targets = relPaths.map((rel) => {
      const target = resolveInside(base, rel);
      if (target === base) throw new AppError('CANNOT_DELETE_ROOT');
      if (!fs.existsSync(target)) throw new AppError('FILE_NOT_FOUND', { details: { path: rel } });
      return target;
    });
    for (const target of targets) await fsp.rm(target, { recursive: true, force: true });
    return [];
  }

  /** Empties the space's Trash. */
  async empty(ctx: SpaceContext): Promise<number> {
    const items = this.repo.list(ctx.space, this.ownerFor(ctx));
    for (const item of items) await this.purge(item);
    return items.length;
  }

  /**
   * Deletes whatever is past the retention period. Runs periodically (see app.ts). Also cleans up
   * folders in trash/ with no record (e.g. removed accounts, whose records are deleted).
   */
  async purgeExpired(now = new Date()): Promise<number> {
    const expired = this.repo.expired(now.toISOString());
    for (const item of expired) await this.purge(item);

    const known = this.repo.allIds();
    const dirs = await fsp.readdir(this.layout.trashDir).catch(() => [] as string[]);
    for (const name of dirs) {
      if (/^\d+$/.test(name) && !known.has(Number(name))) {
        await fsp.rm(path.join(this.layout.trashDir, name), { recursive: true, force: true });
      }
    }
    return expired.length;
  }

  private async purge(item: TrashItem): Promise<void> {
    await fsp.rm(this.itemDir(item.id), { recursive: true, force: true });
    this.repo.delete(item.id);
  }

  /** Trash item in this space (other spaces/users = "not found"). */
  private get(ctx: SpaceContext, id: number): TrashItem {
    const item = this.repo.findById(id);
    if (!item || item.space !== ctx.space || item.ownerId !== this.ownerFor(ctx)) {
      throw new AppError('TRASH_ITEM_NOT_FOUND', { details: { id } });
    }
    return item;
  }

  private ownerFor(ctx: SpaceContext): number | null {
    return ctx.space === 'personal' ? ctx.userId : null;
  }

  private usageKey(ctx: SpaceContext) {
    return ctx.space === 'shared' ? ('shared' as const) : ctx.userId;
  }

  private itemDir(id: number): string {
    return path.join(this.layout.trashDir, String(id));
  }
}
