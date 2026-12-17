import fsp from 'node:fs/promises';
import path from 'node:path';
import { directoryUsage, type DirectoryUsage } from './directory-usage.ts';
import type { StorageLayout } from './storage-layout.ts';

/** Whose space it is: a user (id) or the shared space. */
export type UsageKey = number | 'shared';

interface CachedUsage {
  usage: DirectoryUsage;
  at: number;
}

/** By default, recompute after 10 minutes (catches files copied directly onto the disk). */
export const USAGE_CACHE_TTL_MS = 10 * 60 * 1000;

/**
 * Space used by each user and by the shared space, cached.
 *
 * WHY? Computing usage means walking every folder — with many files
 * it takes seconds. Quotas need this value on EVERY upload, so it's kept in
 * memory and updated by the app's own operations (upload adds, delete invalidates).
 */
export class UsageTracker {
  private readonly cache = new Map<UsageKey, CachedUsage>();
  private readonly layout: StorageLayout;
  private readonly ttlMs: number;
  private readonly now: () => number;

  constructor(layout: StorageLayout, ttlMs = USAGE_CACHE_TTL_MS, now: () => number = Date.now) {
    this.layout = layout;
    this.ttlMs = ttlMs;
    this.now = now;
  }

  /** Space used by [key] (from the cache, if still fresh). */
  async usage(key: UsageKey): Promise<DirectoryUsage> {
    const cached = this.cache.get(key);
    if (cached && this.now() - cached.at < this.ttlMs) return { ...cached.usage };
    const usage = await directoryUsage(this.dirFor(key));
    if (key !== 'shared') {
      // The Vault is also the person's space: it counts toward the same quota as files.
      const vault = await directoryUsage(path.join(this.layout.root, 'vaults', String(key)));
      usage.bytes += vault.bytes;
      usage.files += vault.files;
    }
    this.cache.set(key, { usage, at: this.now() });
    return { ...usage };
  }

  /**
   * Cloud totals. Personal spaces include folders of users already removed
   * (the files are still on disk and take up space).
   */
  async totals(): Promise<{
    personal: DirectoryUsage;
    shared: DirectoryUsage;
    cloud: DirectoryUsage;
  }> {
    const personal: DirectoryUsage = { bytes: 0, files: 0 };
    for (const id of await this.personalIds()) {
      const u = await this.usage(id);
      personal.bytes += u.bytes;
      personal.files += u.files;
    }
    const shared = await this.usage('shared');
    return {
      personal,
      shared,
      cloud: { bytes: personal.bytes + shared.bytes, files: personal.files + shared.files },
    };
  }

  /** A new file was saved: add it (if the value is cached). */
  add(key: UsageKey, bytes: number): void {
    const cached = this.cache.get(key);
    if (!cached) return; // will be computed from scratch when needed
    cached.usage.bytes += bytes;
    cached.usage.files += 1;
  }

  /** Something was deleted: the next request recomputes. Without [key], forgets everything. */
  invalidate(key?: UsageKey): void {
    if (key === undefined) this.cache.clear();
    else this.cache.delete(key);
  }

  private dirFor(key: UsageKey): string {
    return key === 'shared' ? this.layout.sharedDir : this.layout.userDir(key);
  }

  /** Ids of the folders in users/ (numeric names only). */
  private async personalIds(): Promise<number[]> {
    const entries = await fsp
      .readdir(this.layout.usersDir, { withFileTypes: true })
      .catch(() => []);
    return entries
      .filter((e) => e.isDirectory() && /^\d+$/.test(e.name))
      .map((e) => Number(path.basename(e.name)));
  }
}
