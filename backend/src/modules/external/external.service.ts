import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Who sees the folder besides the chosen people: nobody, everyone (view) or everyone (edit). */
export type EveryoneAccess = 'none' | 'view' | 'edit';

export interface ExternalFolder {
  id: number;
  name: string;
  path: string;
  everyone: EveryoneAccess;
  createdAt: string;
}

export interface ExternalAccess {
  userId: number;
  username: string;
  canEdit: boolean;
}

/** How the admin sees a folder (path, who has access and whether the disk is connected). */
export interface ExternalFolderView extends ExternalFolder {
  available: boolean;
  access: ExternalAccess[];
}

/** How each person sees the folder in the "Comigo" (shared with me) tab (without the server path). */
export interface IncomingExternal {
  id: number;
  name: string;
  canEdit: boolean;
  available: boolean;
}

interface Row {
  id: number;
  name: string;
  path: string;
  everyone: EveryoneAccess;
  created_at: string;
}

const toFolder = (r: Row): ExternalFolder => ({
  id: r.id,
  name: r.name,
  path: r.path,
  everyone: r.everyone,
  createdAt: r.created_at,
});

const isDir = (dir: string) => fs.statSync(dir, { throwIfNoEntry: false })?.isDirectory() ?? false;

/**
 * Folders that already existed on the server's disks (e.g. D:\Fotos antigas) and that the admin adds
 * to the cloud WITHOUT copying or touching them: the files stay where they are. The admin chooses who sees them
 * (everyone, or person by person) and whether they can edit. They appear in the "Comigo" tab.
 */
export class ExternalFoldersService {
  private readonly db: Database;
  private readonly layout: StorageLayout;

  constructor(db: Database, layout: StorageLayout) {
    this.db = db;
    this.layout = layout;
  }

  list(): ExternalFolderView[] {
    const rows = this.db
      .prepare('SELECT * FROM external_folders ORDER BY name')
      .all() as unknown as Row[];
    return rows.map((r) => this.view(toFolder(r)));
  }

  get(id: number): ExternalFolderView {
    return this.view(this.find(id));
  }

  /** Adds [dir] to the cloud under the name [name]. The folder must exist and be outside the cloud. */
  create(
    name: string,
    dir: string,
    everyone: EveryoneAccess,
    now = new Date(),
  ): ExternalFolderView {
    const clean = this.validate(name, dir);
    const info = this.db
      .prepare(
        'INSERT INTO external_folders (name, path, everyone, created_at) VALUES (?, ?, ?, ?)',
      )
      .run(name.trim(), clean, everyone, now.toISOString());
    return this.get(Number(info.lastInsertRowid));
  }

  update(id: number, changes: { name?: string; everyone?: EveryoneAccess }): ExternalFolderView {
    const folder = this.find(id);
    const name = changes.name?.trim() || folder.name;
    if (changes.name !== undefined && !changes.name.trim()) {
      throw new AppError('INVALID_NAME');
    }
    this.db
      .prepare('UPDATE external_folders SET name = ?, everyone = ? WHERE id = ?')
      .run(name, changes.everyone ?? folder.everyone, id);
    return this.get(id);
  }

  /** No longer part of the cloud. Files on disk are NOT deleted. */
  remove(id: number): void {
    this.find(id);
    this.db.prepare('DELETE FROM external_folders WHERE id = ?').run(id);
  }

  /** Grants (or changes) a person's access; `null` revokes it. */
  setAccess(id: number, userId: number, canEdit: boolean | null): ExternalFolderView {
    this.find(id);
    if (canEdit === null) {
      this.db
        .prepare('DELETE FROM external_access WHERE folder_id = ? AND user_id = ?')
        .run(id, userId);
    } else {
      const user = this.db.prepare('SELECT id FROM users WHERE id = ?').get(userId);
      if (!user) throw new AppError('USER_NOT_FOUND');
      this.db
        .prepare(
          `INSERT INTO external_access (folder_id, user_id, can_edit) VALUES (?, ?, ?)
           ON CONFLICT (folder_id, user_id) DO UPDATE SET can_edit = excluded.can_edit`,
        )
        .run(id, userId, canEdit ? 1 : 0);
    }
    return this.get(id);
  }

  /** The folders [userId] can see. */
  listForUser(userId: number): IncomingExternal[] {
    return this.list()
      .map((f) => ({ f, canEdit: this.permission(f, userId) }))
      .filter(({ canEdit }) => canEdit !== null)
      .map(({ f, canEdit }) => ({
        id: f.id,
        name: f.name,
        canEdit: canEdit!,
        available: f.available,
      }));
  }

  /**
   * Context for working in folder [id]. With [write], requires edit access. The root is the
   * folder itself on disk: nothing outside it is reachable.
   */
  contextFor(actorId: number, id: number, write: boolean): SpaceContext {
    const folder = this.db.prepare('SELECT * FROM external_folders WHERE id = ?').get(id) as
      Row | undefined;
    const canEdit = folder ? this.permission(this.view(toFolder(folder)), actorId) : null;
    if (!folder || canEdit === null) throw new AppError('SHARE_NOT_FOUND');
    if (write && !canEdit) throw new AppError('FORBIDDEN', { key: 'error.viewOnly' });
    return {
      userId: actorId,
      space: 'shared',
      external: { id: folder.id, base: folder.path },
      actorId,
    };
  }

  /** Path of folder [id] (to finish an interrupted upload). */
  baseOf(id: number): string {
    return this.find(id).path;
  }

  /** `null` = no access; otherwise, whether they can edit. */
  private permission(folder: ExternalFolderView, userId: number): boolean | null {
    const own = folder.access.find((a) => a.userId === userId);
    const viaEveryone = folder.everyone === 'none' ? null : folder.everyone === 'edit';
    if (own && viaEveryone !== null) return own.canEdit || viaEveryone;
    return own ? own.canEdit : viaEveryone;
  }

  private find(id: number): ExternalFolder {
    const row = this.db.prepare('SELECT * FROM external_folders WHERE id = ?').get(id) as
      Row | undefined;
    if (!row) throw new AppError('SHARE_NOT_FOUND');
    return toFolder(row);
  }

  private view(folder: ExternalFolder): ExternalFolderView {
    const access = this.db
      .prepare(
        `SELECT a.user_id AS userId, u.username AS username, a.can_edit AS canEdit
           FROM external_access a JOIN users u ON u.id = a.user_id
          WHERE a.folder_id = ? ORDER BY u.username`,
      )
      .all(folder.id) as { userId: number; username: string; canEdit: number }[];
    return {
      ...folder,
      available: isDir(folder.path),
      access: access.map((a) => ({ ...a, canEdit: a.canEdit === 1 })),
    };
  }

  private validate(name: string, dir: string): string {
    if (!name.trim() || name.trim().length > 255) throw new AppError('INVALID_NAME');
    if (!path.isAbsolute(dir)) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storagePathRelative' });
    }
    const clean = path.resolve(dir);
    if (!isDir(clean)) throw new AppError('FILE_NOT_FOUND', { details: { path: dir } });
    // A folder of the cloud itself (or one containing it) would expose everyone's files.
    const root = this.layout.root;
    const inside = (a: string, b: string) => {
      const rel = path.relative(b, a);
      return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
    };
    if (inside(clean, root) || inside(root, clean)) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.externalInsideCloud' });
    }
    const taken = this.db.prepare('SELECT id FROM external_folders WHERE path = ?').get(clean);
    if (taken) throw new AppError('ALREADY_EXISTS');
    return clean;
  }
}

/** Subfolders of [dir] (for the admin to pick the folder to attach). Skips hidden ones. */
export async function listSubfolders(dir: string): Promise<{ name: string; path: string }[]> {
  if (!path.isAbsolute(dir)) {
    throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storagePathRelative' });
  }
  const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => {
    throw new AppError('FILE_NOT_FOUND', { details: { path: dir } });
  });
  return entries
    .filter((e) => e.isDirectory() && !e.name.startsWith('.') && !e.name.startsWith('$'))
    .map((e) => ({ name: e.name, path: path.join(dir, e.name) }))
    .sort((a, b) => a.name.localeCompare(b.name));
}
