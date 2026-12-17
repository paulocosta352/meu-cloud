import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import { resolveInside } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { FilesService, SpaceContext } from '../files/files.service.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import type { FolderShareWithNames, SharesRepository } from './shares.repository.ts';

/** A share as the API returns it. */
export interface ShareView {
  id: number;
  /** Folder name. */
  name: string;
  /** Path in the owner's space (only shown to whoever shared it). */
  path?: string;
  owner: string;
  user: string;
  canEdit: boolean;
  createdAt: string;
}

/**
 * Share a personal-space folder with another person on the cloud.
 *
 * The recipient works in the folder as if it were a space root (`SpaceContext.root`):
 * paths are relative to it and they can't escape (`resolveInside`). What they upload there
 * counts toward the OWNER's quota, and what they delete goes to the owner's Trash.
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

  /** Shares folder [relPath] of [ownerId]'s personal space with [username]. */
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
      throw new AppError('INVALID_PATH', { key: 'error.cannotShareRoot' });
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

  /** The shares [ownerId] created. */
  listOutgoing(ownerId: number): ShareView[] {
    return this.repo.listByOwner(ownerId).map((s) => this.view(s, true));
  }

  /** The folders other people shared with [userId]. */
  listIncoming(userId: number): ShareView[] {
    return this.repo.listForUser(userId).map((s) => this.view(s, false));
  }

  /** Changes the permission. Owner only. */
  setCanEdit(ownerId: number, id: number, canEdit: boolean): ShareView {
    const share = this.repo.findById(id);
    if (!share || share.ownerId !== ownerId) throw new AppError('SHARE_NOT_FOUND');
    this.repo.setCanEdit(id, canEdit);
    return this.view({ ...share, canEdit }, true);
  }

  /** Stops sharing: the owner, or the recipient ("leave folder"). */
  remove(userId: number, id: number): void {
    const share = this.repo.findById(id);
    if (!share || (share.ownerId !== userId && share.userId !== userId)) {
      throw new AppError('SHARE_NOT_FOUND');
    }
    this.repo.delete(id);
  }

  /**
   * Context for working in a folder shared with [actorId]. With [write], requires
   * edit permission.
   */
  contextFor(actorId: number, id: number, write: boolean): SpaceContext {
    const share = this.repo.findById(id);
    if (!share || share.userId !== actorId) throw new AppError('SHARE_NOT_FOUND');
    if (write && !share.canEdit) {
      throw new AppError('FORBIDDEN', { key: 'error.viewOnly' });
    }
    return { userId: share.ownerId, space: 'personal', root: share.path, actorId };
  }
}
