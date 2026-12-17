import { transaction, type Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { Space } from '../../storage/storage-layout.ts';
import type { FileEntry, FilesService } from '../files/files.service.ts';

/** A favorite, with the current state of the file/folder. */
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
 * Favorites: each person marks files and folders in their personal or shared space.
 * The path is stored: if the item is renamed, moved or deleted, the favorite
 * disappears on its own at the next listing.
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

  /** [userId]'s favorites, most recent first. Those that no longer exist are dropped. */
  async list(userId: number): Promise<Favorite[]> {
    const rows = this.db
      .prepare(
        'SELECT space, path, created_at FROM favorites WHERE user_id = ? ORDER BY created_at DESC',
      )
      .all(userId) as unknown as Row[];
    // Checks them all on disk concurrently (not one by one).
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
    // The ones that no longer exist are all removed in a single transaction.
    if (gone.length > 0) {
      transaction(this.db, () => {
        for (const row of gone) this.remove(userId, row.space, row.path);
      });
    }
    return result;
  }
}
