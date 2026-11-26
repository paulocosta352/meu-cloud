import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import { resolveInside } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { FilesService, SpaceContext } from '../files/files.service.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import type { FolderShareWithNames, SharesRepository } from './shares.repository.ts';

/** Uma partilha como a API a devolve. */
export interface ShareView {
  id: number;
  /** Nome da pasta. */
  name: string;
  /** Caminho no espaço do dono (só aparece a quem a partilhou). */
  path?: string;
  owner: string;
  user: string;
  canEdit: boolean;
  createdAt: string;
}

/**
 * Partilhar uma pasta do espaço pessoal com outra pessoa da cloud.
 *
 * Quem recebe trabalha na pasta como se fosse a raiz de um espaço (`SpaceContext.root`):
 * os caminhos são relativos a ela e não consegue sair (`resolveInside`). O que lá envia
 * conta para a quota do DONO, e o que apaga vai para o Lixo do dono.
 */
export class SharesService {
  private readonly repo: SharesRepository;
  private readonly users: UsersRepository;
  private readonly files: FilesService;
  private readonly layout: StorageLayout;

  constructor(deps: {
    repo: SharesRepository;
    users: UsersRepository;
    files: FilesService;
    layout: StorageLayout;
  }) {
    this.repo = deps.repo;
    this.users = deps.users;
    this.files = deps.files;
    this.layout = deps.layout;
  }

  private view(share: FolderShareWithNames, forOwner: boolean): ShareView {
    return {
      id: share.id,
      name: path.posix.basename(share.path),
      ...(forOwner ? { path: share.path } : {}),
      owner: share.ownerName,
      user: share.userName,
      canEdit: share.canEdit,
      createdAt: share.createdAt,
    };
  }

  /** Partilha a pasta [relPath] do espaço pessoal de [ownerId] com [username]. */
  async share(
    ownerId: number,
    relPath: string,
    username: string,
    canEdit: boolean,
  ): Promise<ShareView> {
    const user = this.users.findByUsername(username.trim());
    if (!user) throw new AppError('USER_NOT_FOUND');
    if (user.id === ownerId) throw new AppError('CANNOT_SHARE_WITH_SELF');
    const ctx: SpaceContext = { userId: ownerId, space: 'personal' };
    const base = await this.layout.spaceRoot('personal', ownerId);
    const entry = await this.files.describeEntry(ctx, resolveInside(base, relPath));
    if (entry.path === '') {
      throw new AppError('INVALID_PATH', { message: 'Não é possível partilhar a raiz do espaço' });
    }
    if (entry.type !== 'folder') throw new AppError('NOT_A_FOLDER');
    const share = this.repo.upsert({
      ownerId,
      path: entry.path,
      userId: user.id,
      canEdit,
      createdAt: new Date().toISOString(),
    });
    return this.view(share, true);
  }

  /** As partilhas que [ownerId] criou. */
  listOutgoing(ownerId: number): ShareView[] {
    return this.repo.listByOwner(ownerId).map((s) => this.view(s, true));
  }

  /** As pastas que outras pessoas partilharam com [userId]. */
  listIncoming(userId: number): ShareView[] {
    return this.repo.listForUser(userId).map((s) => this.view(s, false));
  }

  /** Muda a permissão. Só o dono. */
  setCanEdit(ownerId: number, id: number, canEdit: boolean): ShareView {
    const share = this.repo.findById(id);
    if (!share || share.ownerId !== ownerId) throw new AppError('SHARE_NOT_FOUND');
    this.repo.setCanEdit(id, canEdit);
    return this.view({ ...share, canEdit }, true);
  }

  /** Deixa de partilhar: o dono, ou quem recebeu ("sair da pasta"). */
  remove(userId: number, id: number): void {
    const share = this.repo.findById(id);
    if (!share || (share.ownerId !== userId && share.userId !== userId)) {
      throw new AppError('SHARE_NOT_FOUND');
    }
    this.repo.delete(id);
  }

  /**
   * Contexto para trabalhar numa pasta partilhada com [actorId]. Com [write], exige
   * permissão de edição.
   */
  contextFor(actorId: number, id: number, write: boolean): SpaceContext {
    const share = this.repo.findById(id);
    if (!share || share.userId !== actorId) throw new AppError('SHARE_NOT_FOUND');
    if (write && !share.canEdit) {
      throw new AppError('FORBIDDEN', { message: 'Só tens permissão para ver esta pasta' });
    }
    return { userId: share.ownerId, space: 'personal', root: share.path, actorId };
  }
}
