import { transaction, type Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { Space } from '../../storage/storage-layout.ts';
import type { FileEntry, FilesService } from '../files/files.service.ts';

/** Um favorito, com o estado atual do ficheiro/pasta. */
export interface Favorite {
  space: Space;
  entry: FileEntry;
  createdAt: string;
}

interface Row {
  space: Space;
  path: string;
  created_at: string;
}

/**
 * Favoritos: cada pessoa marca ficheiros e pastas do seu espaço pessoal ou do partilhado.
 * Guarda-se o caminho: se o item mudar de nome, sair do sítio ou for apagado, o favorito
 * desaparece sozinho na próxima listagem.
 */
export class FavoritesService {
  private readonly db: Database;
  private readonly files: FilesService;

  constructor(db: Database, files: FilesService) {
    this.db = db;
    this.files = files;
  }

  async add(userId: number, space: Space, relPath: string): Promise<Favorite> {
    const entry = await this.files.find({ userId, space }, relPath);
    if (!entry) throw new AppError('FILE_NOT_FOUND');
    if (entry.path === '') throw new AppError('INVALID_PATH');
    const createdAt = new Date().toISOString();
    this.db
      .prepare(
        `INSERT INTO favorites (user_id, space, path, created_at) VALUES (?, ?, ?, ?)
         ON CONFLICT (user_id, space, path) DO NOTHING`,
      )
      .run(userId, space, entry.path, createdAt);
    return { space, entry, createdAt };
  }

  remove(userId: number, space: Space, relPath: string): void {
    this.db
      .prepare('DELETE FROM favorites WHERE user_id = ? AND space = ? AND path = ?')
      .run(userId, space, relPath);
  }

  /** Os favoritos de [userId], os mais recentes primeiro. Os que já não existem saem. */
  async list(userId: number): Promise<Favorite[]> {
    const rows = this.db
      .prepare(
        'SELECT space, path, created_at FROM favorites WHERE user_id = ? ORDER BY created_at DESC',
      )
      .all(userId) as unknown as Row[];
    // Confirma todos no disco ao mesmo tempo (não um a um).
    const entries = await Promise.all(
      rows.map((row) => this.files.find({ userId, space: row.space }, row.path).catch(() => null)),
    );
    const result: Favorite[] = [];
    const gone: Row[] = [];
    rows.forEach((row, i) => {
      const entry = entries[i];
      if (entry) result.push({ space: row.space, entry, createdAt: row.created_at });
      else gone.push(row);
    });
    // Os que já não existem saem todos numa só transação.
    if (gone.length > 0) {
      transaction(this.db, () => {
        for (const row of gone) this.remove(userId, row.space, row.path);
      });
    }
    return result;
  }
}
