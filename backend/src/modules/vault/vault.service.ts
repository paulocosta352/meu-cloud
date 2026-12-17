import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { QuotaService } from '../storage/quota.service.ts';

/** Name of a vault block (the app picks them at random; never the file name). */
const BLOB_ID = /^[a-zA-Z0-9_-]{1,64}$/;

/** The vault data the server stores (encrypted by the app; the server can't read it). */
export interface VaultMeta {
  /** Opaque JSON created by the app: salt, PBKDF2 rounds, password-protected key... */
  meta: unknown;
  updatedAt: string;
}

/**
 * Encrypted vault: the app encrypts EVERYTHING before uploading (contents and file names) with
 * a key that only exists in the app, protected by the vault password. The server stores scrambled
 * blocks and an opaque JSON; it never sees the password or the key and can't read anything.
 *
 * Blocks live in `vaults/<user id>/`, outside the spaces: they don't show up in listings,
 * search, photos or storage analysis.
 */
/**
 * Max size of a vault block: the app encrypts and uploads in pieces, so the limit
 * isn't memory. 4 GB of data + nonce and tag for each 1 MB piece + the header.
 */
export const VAULT_MAX_BLOB_BYTES = 4 * 1024 ** 3 + 4096 * 28 + 64 * 1024;

export class VaultService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly maxBlobBytes: number;
  private readonly quotas?: QuotaService;

  constructor(db: Database, layout: StorageLayout, maxBlobBytes: number, quotas?: QuotaService) {
    this.db = db;
    this.layout = layout;
    this.maxBlobBytes = maxBlobBytes;
    this.quotas = quotas;
  }

  /**
   * How large this block may be: the per-block max, but also what's left of the account's
   * (and the cloud's) quota. The vault counts toward the quota: otherwise a limited account could fill
   * the server disk this way. Replacing a block frees the old one's size.
   */
  private async limitFor(userId: number, target: string): Promise<number> {
    if (!this.quotas) return this.maxBlobBytes;
    // The quota already counts the Vault (UsageTracker sums files + Vault).
    const allowance = await this.quotas.allowance('personal', userId);
    if (allowance.bytes === Infinity) return this.maxBlobBytes;
    const replaced = (await fsp.stat(target).catch(() => null))?.size ?? 0;
    return Math.min(this.maxBlobBytes, Math.max(0, allowance.bytes + replaced));
  }

  private dirOf(userId: number): string {
    return path.join(this.layout.root, 'vaults', String(userId));
  }

  private fileOf(userId: number, id: string): string {
    if (!BLOB_ID.test(id)) throw new AppError('INVALID_NAME');
    return path.join(this.dirOf(userId), id);
  }

  getMeta(userId: number): VaultMeta | null {
    const row = this.db
      .prepare('SELECT meta, updated_at FROM vaults WHERE user_id = ?')
      .get(userId) as { meta: string; updated_at: string } | undefined;
    return row ? { meta: JSON.parse(row.meta), updatedAt: row.updated_at } : null;
  }

  /** Creates or replaces the vault data (e.g. when changing the vault password). */
  setMeta(userId: number, meta: unknown, now = new Date()): VaultMeta {
    const text = JSON.stringify(meta);
    this.db
      .prepare(
        `INSERT INTO vaults (user_id, meta, updated_at) VALUES (?, ?, ?)
         ON CONFLICT (user_id) DO UPDATE SET meta = excluded.meta, updated_at = excluded.updated_at`,
      )
      .run(userId, text, now.toISOString());
    return { meta, updatedAt: now.toISOString() };
  }

  /** Deletes the whole vault (e.g. forgotten password: without it nothing can be recovered). */
  async destroy(userId: number): Promise<void> {
    this.db.prepare('DELETE FROM vaults WHERE user_id = ?').run(userId);
    await fsp.rm(this.dirOf(userId), { recursive: true, force: true });
    this.quotas?.usageChanged(userId);
  }

  async listBlobs(userId: number): Promise<{ id: string; size: number }[]> {
    const dir = this.dirOf(userId);
    const names = await fsp.readdir(dir).catch(() => [] as string[]);
    const out: { id: string; size: number }[] = [];
    for (const name of names) {
      if (!BLOB_ID.test(name)) continue;
      const stat = await fsp.stat(path.join(dir, name)).catch(() => null);
      if (stat?.isFile()) out.push({ id: name, size: stat.size });
    }
    return out;
  }

  /**
   * Block uploads from the same person, one at a time: each sees the quota with the
   * previous one already added (in parallel, all would see the same headroom and exceed the limit together).
   */
  private readonly uploads = new Map<number, Promise<unknown>>();

  /** Stores a block (replaces it if it exists). Atomic write: temporary file + rename. */
  putBlob(userId: number, id: string, body: Readable): Promise<{ id: string; size: number }> {
    const previous = this.uploads.get(userId) ?? Promise.resolve();
    const run = previous.catch(() => undefined).then(() => this.writeBlob(userId, id, body));
    this.uploads.set(userId, run);
    void run
      .finally(() => {
        if (this.uploads.get(userId) === run) this.uploads.delete(userId);
      })
      .catch(() => undefined);
    return run;
  }

  private async writeBlob(
    userId: number,
    id: string,
    body: Readable,
  ): Promise<{ id: string; size: number }> {
    if (!this.getMeta(userId)) throw new AppError('VAULT_NOT_FOUND');
    const target = this.fileOf(userId, id);
    await fsp.mkdir(path.dirname(target), { recursive: true });
    const temp = `${target}.${process.pid}.tmp`;
    let size = 0;
    const max = await this.limitFor(userId, target);
    const overQuota = max < this.maxBlobBytes;
    try {
      await pipeline(
        body,
        async function* (source: AsyncIterable<Buffer>) {
          for await (const chunk of source) {
            size += chunk.length;
            if (size > max) {
              throw overQuota
                ? new AppError('QUOTA_EXCEEDED')
                : new AppError('FILE_TOO_LARGE', { details: { maxBytes: max } });
            }
            yield chunk;
          }
        },
        fs.createWriteStream(temp),
      );
      await fsp.rename(temp, target);
    } catch (err) {
      await fsp.rm(temp, { force: true });
      throw err;
    }
    this.quotas?.usageChanged(userId);
    return { id, size };
  }

  async blobPath(
    userId: number,
    id: string,
  ): Promise<{ path: string; size: number; modifiedAt: Date }> {
    const file = this.fileOf(userId, id);
    const stat = await fsp.stat(file).catch(() => null);
    if (!stat?.isFile()) throw new AppError('FILE_NOT_FOUND', { details: { id } });
    return { path: file, size: stat.size, modifiedAt: stat.mtime };
  }

  async deleteBlob(userId: number, id: string): Promise<void> {
    await fsp.rm(this.fileOf(userId, id), { force: true });
    this.quotas?.usageChanged(userId);
  }
}
