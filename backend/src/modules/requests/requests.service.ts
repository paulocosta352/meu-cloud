import crypto from 'node:crypto';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { resolveInside, sanitizeName, toRelative } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Allowed validity periods (days); `null` = never expires. */
export const REQUEST_EXPIRY_DAYS = [1, 7, 30] as const;

export interface FileRequest {
  id: number;
  ownerId: number;
  space: Space;
  /** Folder (relative to the space) where files are stored. */
  path: string;
  title: string;
  passwordHash: string | null;
  createdAt: string;
  expiresAt: string | null;
}

/** How the owner sees a request (includes the token so the link can be copied again). */
export interface RequestView {
  id: number;
  token: string;
  space: Space;
  path: string;
  title: string;
  hasPassword: boolean;
  createdAt: string;
  expiresAt: string | null;
}

/** What someone opening the link sees (never the path or what's already there). */
export interface PublicRequestInfo {
  title: string;
  owner: string;
  needsPassword: boolean;
  expiresAt: string | null;
}

interface Row {
  id: number;
  owner_id: number;
  space: Space;
  path: string;
  title: string;
  password_hash: string | null;
  created_at: string;
  expires_at: string | null;
}

const toRequest = (r: Row): FileRequest => ({
  id: r.id,
  ownerId: r.owner_id,
  space: r.space,
  path: r.path,
  title: r.title,
  passwordHash: r.password_hash,
  createdAt: r.created_at,
  expiresAt: r.expires_at,
});

/**
 * File requests: a link for someone WITHOUT an account to upload files to a folder, without
 * seeing what's there (e.g. wedding photos). As with public links, the token is
 * `<id>.<HMAC>` and isn't stored in the DB. Files count toward the requester's quota.
 */
export class FileRequestsService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly hasher: PasswordHasher;
  private readonly secret: string;
  private readonly now: () => Date;

  constructor(deps: {
    db: Database;
    layout: StorageLayout;
    hasher: PasswordHasher;
    secret: string;
    now?: () => Date;
  }) {
    this.db = deps.db;
    this.layout = deps.layout;
    this.hasher = deps.hasher;
    this.secret = deps.secret;
    this.now = deps.now ?? (() => new Date());
  }

  private sign(r: FileRequest): string {
    return crypto
      .createHmac('sha256', this.secret)
      .update(`file-request:${r.id}:${r.createdAt}`)
      .digest('base64url')
      .slice(0, 32);
  }

  private view(r: FileRequest): RequestView {
    return {
      id: r.id,
      token: `${r.id}.${this.sign(r)}`,
      space: r.space,
      path: r.path,
      title: r.title,
      hasPassword: r.passwordHash !== null,
      createdAt: r.createdAt,
      expiresAt: r.expiresAt,
    };
  }

  /** Creates a request for folder [relPath] in [ctx]'s space. */
  async create(
    ctx: SpaceContext,
    relPath: string,
    options: { title: string; expiresInDays: number | null; password?: string },
  ): Promise<RequestView> {
    // Only in the person's own space (not in folders shared by others or disk folders).
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const dir = resolveInside(base, relPath);
    const stat = await fsp.stat(dir).catch(() => null);
    if (!stat) throw new AppError('FILE_NOT_FOUND', { details: { path: relPath } });
    if (!stat.isDirectory()) throw new AppError('NOT_A_FOLDER');
    const title = options.title.trim();
    if (!title) throw new AppError('INVALID_NAME');
    const now = this.now();
    const expiresAt =
      options.expiresInDays === null
        ? null
        : new Date(now.getTime() + options.expiresInDays * 86_400_000).toISOString();
    const password = options.password?.trim();
    const info = this.db
      .prepare(
        `INSERT INTO file_requests (owner_id, space, path, title, password_hash, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        ctx.userId,
        ctx.space,
        toRelative(base, dir),
        title,
        password ? await this.hasher.hash(password) : null,
        now.toISOString(),
        expiresAt,
      );
    return this.view(this.find(Number(info.lastInsertRowid))!);
  }

  listMine(userId: number): RequestView[] {
    const rows = this.db
      .prepare('SELECT * FROM file_requests WHERE owner_id = ? ORDER BY created_at DESC')
      .all(userId) as unknown as Row[];
    return rows.map((r) => this.view(toRequest(r)));
  }

  /** Deactivates the request (the link stops working; received files remain). */
  revoke(userId: number, id: number): void {
    const r = this.find(id);
    if (!r || r.ownerId !== userId) throw new AppError('REQUEST_NOT_FOUND');
    this.db.prepare('DELETE FROM file_requests WHERE id = ?').run(id);
  }

  /** The request for a valid, unexpired token. */
  resolve(token: string): FileRequest {
    const [idText, signature] = token.split('.');
    const id = Number(idText);
    const r = Number.isSafeInteger(id) && id > 0 ? this.find(id) : undefined;
    if (!r || !signature) throw new AppError('REQUEST_NOT_FOUND');
    const expected = Buffer.from(this.sign(r));
    const given = Buffer.from(signature);
    if (expected.length !== given.length || !crypto.timingSafeEqual(expected, given)) {
      throw new AppError('REQUEST_NOT_FOUND');
    }
    if (r.expiresAt !== null && r.expiresAt <= this.now().toISOString()) {
      throw new AppError('REQUEST_NOT_FOUND');
    }
    return r;
  }

  async checkPassword(r: FileRequest, password: string): Promise<void> {
    if (!r.passwordHash) return;
    if (!(await this.hasher.verify(password, r.passwordHash))) {
      throw new AppError('LINK_PASSWORD_WRONG');
    }
  }

  info(r: FileRequest, needsPassword: boolean): PublicRequestInfo {
    const owner = this.db.prepare('SELECT username FROM users WHERE id = ?').get(r.ownerId) as
      { username: string } | undefined;
    return { title: r.title, owner: owner?.username ?? '', needsPassword, expiresAt: r.expiresAt };
  }

  /**
   * Context and folder to store incoming files: the request's folder or, if the sender gives their
   * name, a subfolder with that name (so each person's files stay separate).
   */
  target(r: FileRequest, from?: string): { ctx: SpaceContext; folder: string } {
    const name = from?.trim() ? sanitizeName(from.trim()) : '';
    return {
      ctx: { userId: r.ownerId, space: r.space },
      folder: name ? path.posix.join(r.path, name) : r.path,
    };
  }

  /** Deletes expired requests (runs periodically). */
  purgeExpired(): number {
    const info = this.db
      .prepare('DELETE FROM file_requests WHERE expires_at IS NOT NULL AND expires_at <= ?')
      .run(this.now().toISOString());
    return Number(info.changes);
  }

  private find(id: number): FileRequest | undefined {
    const row = this.db.prepare('SELECT * FROM file_requests WHERE id = ?').get(id) as
      Row | undefined;
    return row ? toRequest(row) : undefined;
  }
}
