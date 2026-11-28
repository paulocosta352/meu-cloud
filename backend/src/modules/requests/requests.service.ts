import crypto from 'node:crypto';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { resolveInside, sanitizeName, toRelative } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Validades possíveis (dias); `null` = nunca expira. */
export const REQUEST_EXPIRY_DAYS = [1, 7, 30] as const;

export interface FileRequest {
  id: number;
  ownerId: number;
  space: Space;
  /** Pasta (relativa ao espaço) onde os ficheiros ficam. */
  path: string;
  title: string;
  passwordHash: string | null;
  createdAt: string;
  expiresAt: string | null;
}

/** Como o dono vê um pedido (inclui o token para poder copiar o link outra vez). */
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

/** O que vê quem abre o link (nunca o caminho nem o que já lá está). */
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
 * Pedidos de ficheiros: um link para alguém SEM conta enviar ficheiros para uma pasta, sem
 * ver o que lá está (ex.: as fotos de um casamento). Como nos links públicos, o token é
 * `<id>.<HMAC>` e não fica guardado na BD. Os ficheiros contam para a quota de quem pediu.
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

  /** Cria um pedido para a pasta [relPath] do espaço de [ctx]. */
  async create(
    ctx: SpaceContext,
    relPath: string,
    options: { title: string; expiresInDays: number | null; password?: string },
  ): Promise<RequestView> {
    // Só no espaço da própria pessoa (não em pastas partilhadas por outros nem de discos).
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

  /** Desativa o pedido (o link deixa de funcionar; os ficheiros recebidos ficam). */
  revoke(userId: number, id: number): void {
    const r = this.find(id);
    if (!r || r.ownerId !== userId) throw new AppError('REQUEST_NOT_FOUND');
    this.db.prepare('DELETE FROM file_requests WHERE id = ?').run(id);
  }

  /** O pedido de um token válido e não expirado. */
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
   * Contexto e pasta onde guardar o que chega: a pasta do pedido ou, se quem envia disser o
   * nome, uma subpasta com esse nome (para cada pessoa ficar no seu sítio).
   */
  target(r: FileRequest, from?: string): { ctx: SpaceContext; folder: string } {
    const name = from?.trim() ? sanitizeName(from.trim()) : '';
    return {
      ctx: { userId: r.ownerId, space: r.space },
      folder: name ? path.posix.join(r.path, name) : r.path,
    };
  }

  /** Apaga os pedidos expirados (corre de tempos a tempos). */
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
