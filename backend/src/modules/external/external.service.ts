import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Quem vê a pasta além das pessoas escolhidas: ninguém, todos (só ver) ou todos (editar). */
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

/** Como o admin vê uma pasta (caminho, quem tem acesso e se o disco está ligado). */
export interface ExternalFolderView extends ExternalFolder {
  available: boolean;
  access: ExternalAccess[];
}

/** Como cada pessoa vê a pasta no separador "Comigo" (sem o caminho no servidor). */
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
 * Pastas que já existiam nos discos do servidor (ex.: D:\Fotos antigas) e que o admin junta
 * à cloud SEM as copiar nem mexer: os ficheiros ficam onde estão. O admin escolhe quem as vê
 * (todos, ou pessoa a pessoa) e se podem editar. Aparecem no separador "Comigo".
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

  /** Junta [dir] à cloud com o nome [name]. A pasta tem de existir e estar fora da cloud. */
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

  /** Deixa de fazer parte da cloud. Os ficheiros no disco NÃO são apagados. */
  remove(id: number): void {
    this.find(id);
    this.db.prepare('DELETE FROM external_folders WHERE id = ?').run(id);
  }

  /** Dá (ou muda) o acesso de uma pessoa; `null` retira-o. */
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

  /** As pastas que [userId] pode ver. */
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
   * Contexto para trabalhar na pasta [id]. Com [write], exige poder editar. A raiz é a
   * própria pasta no disco: nada fora dela é alcançável.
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

  /** Caminho da pasta [id] (para terminar um envio que ficou a meio). */
  baseOf(id: number): string {
    return this.find(id).path;
  }

  /** `null` = sem acesso; senão, se pode editar. */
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
    // Uma pasta da própria cloud (ou que a contém) daria acesso aos ficheiros de todos.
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

/** Subpastas de [dir] (para o admin escolher a pasta a juntar). Ignora as escondidas. */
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
