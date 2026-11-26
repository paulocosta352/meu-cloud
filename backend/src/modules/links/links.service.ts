import crypto from 'node:crypto';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { resolveInside } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { FileEntry, FilesService, FileToServe, SpaceContext } from '../files/files.service.ts';
import type { LinksRepository, ShareLink } from './links.repository.ts';

/** Validades possíveis ao criar um link (dias); `null` = nunca expira. */
export const LINK_EXPIRY_DAYS = [1, 7, 30] as const;

export interface CreateLinkOptions {
  expiresInDays: number | null;
  password?: string;
}

/** Um link, como o dono o vê (inclui o token para poder copiar o link outra vez). */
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

/** O que quem abre o link vê sobre o item partilhado (sem caminhos do dono). */
export interface PublicInfo {
  name: string;
  type: 'file' | 'folder';
  size: number | null;
  mimeType: string | null;
  expiresAt: string | null;
  needsPassword: boolean;
}

/**
 * Links públicos: qualquer pessoa com o link vê/descarrega um ficheiro ou pasta, sem conta.
 *
 * O token é `<id>.<assinatura>`, onde a assinatura é um HMAC do id com um segredo do
 * servidor. Assim:
 *   - o token NÃO fica guardado na BD (uma fuga da BD não dá acesso aos ficheiros);
 *   - o dono pode copiar o link outra vez (o servidor volta a calculá-lo);
 *   - revogar = apagar a linha: o id deixa de existir e a assinatura deixa de servir.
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

  /** Cria um link para [relPath] (ficheiro ou pasta) do espaço de [ctx]. */
  async create(ctx: SpaceContext, relPath: string, options: CreateLinkOptions): Promise<LinkView> {
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const entry = await this.files.describeEntry(ctx, resolveInside(base, relPath));
    if (entry.path === '')
      throw new AppError('INVALID_PATH', { message: 'Não é possível partilhar a raiz do espaço' });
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

  /** Links criados por [userId] (incluindo os expirados, para os poder apagar). */
  listMine(userId: number): LinkView[] {
    return this.repo.listByOwner(userId).map((l) => this.view(l));
  }

  /** Revoga um link. Só o dono (ou um admin). */
  revoke(userId: number, isAdmin: boolean, id: number): void {
    const link = this.repo.findById(id);
    if (!link || (link.ownerId !== userId && !isAdmin)) throw new AppError('LINK_NOT_FOUND');
    this.repo.delete(id);
  }

  /** Encontra o link de um token válido e não expirado. */
  resolve(token: string): ShareLink {
    const [idText, signature] = token.split('.');
    const id = Number(idText);
    const link = Number.isSafeInteger(id) && id > 0 ? this.repo.findById(id) : null;
    if (!link || !signature) throw new AppError('LINK_NOT_FOUND');
    const expected = Buffer.from(this.sign(link));
    const given = Buffer.from(signature);
    // Comparação em tempo constante: não revela quantos caracteres estão certos.
    if (expected.length !== given.length || !crypto.timingSafeEqual(expected, given)) {
      throw new AppError('LINK_NOT_FOUND');
    }
    if (link.expiresAt !== null && link.expiresAt <= this.now().toISOString()) {
      throw new AppError('LINK_NOT_FOUND');
    }
    return link;
  }

  /** Confere a password de um link protegido. */
  async checkPassword(link: ShareLink, password: string): Promise<void> {
    if (!link.passwordHash) return;
    if (!(await this.hasher.verify(password, link.passwordHash))) {
      throw new AppError('LINK_PASSWORD_WRONG');
    }
  }

  private ctx(link: ShareLink): SpaceContext {
    return { userId: link.ownerId, space: link.space };
  }

  /** Caminho no espaço do dono para [sub], que tem de ficar DENTRO do item partilhado. */
  private async inside(link: ShareLink, sub: string): Promise<string> {
    if (link.type === 'file' && sub !== '') throw new AppError('INVALID_PATH');
    const base = await this.layout.spaceRoot(link.space, link.ownerId);
    const root = resolveInside(base, link.path);
    const absolute = resolveInside(root, sub); // `../` não sai da pasta partilhada
    return path.relative(base, absolute).split(path.sep).join('/');
  }

  /** Caminho relativo à pasta partilhada (quem abre o link não vê as pastas do dono). */
  private publicPath(link: ShareLink, spacePath: string): string {
    if (link.type === 'file') return '';
    return spacePath === link.path ? '' : spacePath.slice(link.path.length + 1);
  }

  async info(link: ShareLink): Promise<PublicInfo> {
    const base = await this.layout.spaceRoot(link.space, link.ownerId);
    const entry = await this.files
      .describeEntry(this.ctx(link), resolveInside(base, link.path))
      .catch(() => {
        throw new AppError('LINK_NOT_FOUND'); // o item foi apagado ou mudou de sítio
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

  /** Limpeza periódica dos links expirados. */
  purgeExpired(): number {
    return this.repo.deleteExpired(this.now().toISOString());
  }
}
