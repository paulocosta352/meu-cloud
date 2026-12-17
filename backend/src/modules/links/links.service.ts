import crypto from 'node:crypto';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { resolveInside } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { FileEntry, FilesService, FileToServe, SpaceContext } from '../files/files.service.ts';
import type { LinksRepository, ShareLink } from './links.repository.ts';

/** Allowed validity periods when creating a link (days); `null` = never expires. */
export const LINK_EXPIRY_DAYS = [1, 7, 30] as const;

export interface CreateLinkOptions {
  expiresInDays: number | null;
  password?: string;
}

/** A link as its owner sees it (includes the token so the link can be copied again). */
export interface LinkView {
  id: number;
  token: string;
  space: string;
  path: string;
  name: string;
  type: 'file' | 'folder';
  hasPassword: boolean;
  createdAt: string;
  expiresAt: string | null;
}

/** What someone opening the link sees about the shared item (no owner paths). */
export interface PublicInfo {
  name: string;
  type: 'file' | 'folder';
  size: number | null;
  mimeType: string | null;
  expiresAt: string | null;
  needsPassword: boolean;
}

/**
 * Public links: anyone with the link can view/download a file or folder, no account needed.
 *
 * The token is `<id>.<signature>`, where the signature is an HMAC of the id with a server
 * secret. This way:
 *   - the token is NOT stored in the DB (a DB leak grants no access to files);
 *   - the owner can copy the link again (the server recomputes it);
 *   - revoking = deleting the row: the id no longer exists and the signature stops working.
 */
export class LinksService {
  private readonly repo: LinksRepository;
  private readonly files: FilesService;
  private readonly layout: StorageLayout;
  private readonly hasher: PasswordHasher;
  private readonly secret: string;
  private readonly now: () => Date;

  constructor(deps: {
    repo: LinksRepository;
    files: FilesService;
    layout: StorageLayout;
    hasher: PasswordHasher;
    secret: string;
    now?: () => Date;
  }) {
    this.repo = deps.repo;
    this.files = deps.files;
    this.layout = deps.layout;
    this.hasher = deps.hasher;
    this.secret = deps.secret;
    this.now = deps.now ?? (() => new Date());
  }

  private sign(link: ShareLink): string {
    return crypto
      .createHmac('sha256', this.secret)
      .update(`share-link:${link.id}:${link.createdAt}`)
      .digest('base64url')
      .slice(0, 32);
  }

  tokenOf(link: ShareLink): string {
    return `${link.id}.${this.sign(link)}`;
  }

  private view(link: ShareLink): LinkView {
    return {
      id: link.id,
      token: this.tokenOf(link),
      space: link.space,
      path: link.path,
      name: link.path === '' ? '' : path.posix.basename(link.path),
      type: link.type,
      hasPassword: link.passwordHash !== null,
      createdAt: link.createdAt,
      expiresAt: link.expiresAt,
    };
  }

  /** Creates a link to [relPath] (file or folder) in [ctx]'s space. */
  async create(ctx: SpaceContext, relPath: string, options: CreateLinkOptions): Promise<LinkView> {
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const entry = await this.files.describeEntry(ctx, resolveInside(base, relPath));
    if (entry.path === '') throw new AppError('INVALID_PATH', { key: 'error.cannotShareRoot' });
    const now = this.now();
    const expiresAt =
      options.expiresInDays === null
        ? null
        : new Date(now.getTime() + options.expiresInDays * 86_400_000).toISOString();
    const password = options.password?.trim();
    const link = this.repo.insert({
      ownerId: ctx.userId,
      space: ctx.space,
      path: entry.path,
      type: entry.type,
      passwordHash: password ? await this.hasher.hash(password) : null,
      createdAt: now.toISOString(),
      expiresAt,
    });
    return this.view(link);
  }

  /** Links created by [userId] (including expired ones, so they can be deleted). */
  listMine(userId: number): LinkView[] {
    return this.repo.listByOwner(userId).map((l) => this.view(l));
  }

  /** Revokes a link. Owner (or an admin) only. */
  revoke(userId: number, isAdmin: boolean, id: number): void {
    const link = this.repo.findById(id);
    if (!link || (link.ownerId !== userId && !isAdmin)) throw new AppError('LINK_NOT_FOUND');
    this.repo.delete(id);
  }

  /** Finds the link for a valid, unexpired token. */
  resolve(token: string): ShareLink {
    const [idText, signature] = token.split('.');
    const id = Number(idText);
    const link = Number.isSafeInteger(id) && id > 0 ? this.repo.findById(id) : null;
    if (!link || !signature) throw new AppError('LINK_NOT_FOUND');
    const expected = Buffer.from(this.sign(link));
    const given = Buffer.from(signature);
    // Constant-time comparison: doesn't reveal how many characters are correct.
    if (expected.length !== given.length || !crypto.timingSafeEqual(expected, given)) {
      throw new AppError('LINK_NOT_FOUND');
    }
    if (link.expiresAt !== null && link.expiresAt <= this.now().toISOString()) {
      throw new AppError('LINK_NOT_FOUND');
    }
    return link;
  }

  /** Checks the password of a protected link. */
  async checkPassword(link: ShareLink, password: string): Promise<void> {
    if (!link.passwordHash) return;
    if (!(await this.hasher.verify(password, link.passwordHash))) {
      throw new AppError('LINK_PASSWORD_WRONG');
    }
  }

  private ctx(link: ShareLink): SpaceContext {
    return { userId: link.ownerId, space: link.space };
  }

  /** Path in the owner's space for [sub], which must stay INSIDE the shared item. */
  private async inside(link: ShareLink, sub: string): Promise<string> {
    if (link.type === 'file' && sub !== '') throw new AppError('INVALID_PATH');
    const base = await this.layout.spaceRoot(link.space, link.ownerId);
    const root = resolveInside(base, link.path);
    const absolute = resolveInside(root, sub); // `../` can't escape the shared folder
    return path.relative(base, absolute).split(path.sep).join('/');
  }

  /** Path relative to the shared folder (whoever opens the link doesn't see the owner's folders). */
  private publicPath(link: ShareLink, spacePath: string): string {
    if (link.type === 'file') return '';
    return spacePath === link.path ? '' : spacePath.slice(link.path.length + 1);
  }

  async info(link: ShareLink): Promise<PublicInfo> {
    const base = await this.layout.spaceRoot(link.space, link.ownerId);
    const entry = await this.files
      .describeEntry(this.ctx(link), resolveInside(base, link.path))
      .catch(() => {
        throw new AppError('LINK_NOT_FOUND'); // the item was deleted or moved
      });
    return {
      name: entry.name,
      type: entry.type,
      size: entry.size,
      mimeType: entry.mimeType,
      expiresAt: link.expiresAt,
      needsPassword: link.passwordHash !== null,
    };
  }

  async list(link: ShareLink, sub: string): Promise<{ path: string; entries: FileEntry[] }> {
    if (link.type !== 'folder') throw new AppError('NOT_A_FOLDER');
    const rel = await this.inside(link, sub);
    const { path: listed, entries } = await this.files.list(this.ctx(link), rel);
    return {
      path: this.publicPath(link, listed),
      entries: entries.map((e) => ({ ...e, path: this.publicPath(link, e.path) })),
    };
  }

  async getFile(link: ShareLink, sub: string): Promise<FileToServe> {
    return this.files.getFile(this.ctx(link), await this.inside(link, sub));
  }

  /** Periodic cleanup of expired links. */
  purgeExpired(): number {
    return this.repo.deleteExpired(this.now().toISOString());
  }
}
