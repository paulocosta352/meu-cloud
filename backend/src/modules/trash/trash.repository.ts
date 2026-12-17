import type { Database } from '../../database/database.ts';
import type { Space } from '../../storage/storage-layout.ts';

export interface TrashItem {
  id: number;
  space: Space;
  /** Owner (personal space); `null` for shared. */
  ownerId: number | null;
  originalPath: string;
  name: string;
  type: 'file' | 'folder';
  size: number;
  files: number;
  deletedBy: number | null;
  deletedAt: string;
  expiresAt: string;
}

interface TrashRow {
  id: number;
  space: Space;
  owner_id: number | null;
  original_path: string;
  name: string;
  type: 'file' | 'folder';
  size: number;
  files: number;
  deleted_by: number | null;
  deleted_at: string;
  expires_at: string;
}

function toItem(row: TrashRow): TrashItem {
  return {
    id: row.id,
    space: row.space,
    ownerId: row.owner_id,
    originalPath: row.original_path,
    name: row.name,
    type: row.type,
    size: row.size,
    files: row.files,
    deletedBy: row.deleted_by,
    deletedAt: row.deleted_at,
    expiresAt: row.expires_at,
  };
}

export type NewTrashItem = Omit<TrashItem, 'id'>;

/** Access to the `trash_items` table. SQL only here. */
export class TrashRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  insert(item: NewTrashItem): TrashItem {
    const result = this.db
      .prepare(
        `INSERT INTO trash_items
           (space, owner_id, original_path, name, type, size, files, deleted_by, deleted_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        item.space,
        item.ownerId,
        item.originalPath,
        item.name,
        item.type,
        item.size,
        item.files,
        item.deletedBy,
        item.deletedAt,
        item.expiresAt,
      );
    return { ...item, id: Number(result.lastInsertRowid) };
  }

  findById(id: number): TrashItem | undefined {
    const row = this.db.prepare('SELECT * FROM trash_items WHERE id = ?').get(id);
    return row ? toItem(row as unknown as TrashRow) : undefined;
  }

  /** Items in a space: [ownerId]'s personal one, or the shared one (ownerId = null). */
  list(space: Space, ownerId: number | null): TrashItem[] {
    const rows =
      space === 'shared'
        ? this.db
            .prepare(
              "SELECT * FROM trash_items WHERE space = 'shared' ORDER BY deleted_at DESC, id DESC",
            )
            .all()
        : this.db
            .prepare(
              "SELECT * FROM trash_items WHERE space = 'personal' AND owner_id = ? ORDER BY deleted_at DESC, id DESC",
            )
            .all(ownerId);
    return (rows as unknown as TrashRow[]).map(toItem);
  }

  /** Items whose retention period has passed. */
  expired(nowIso: string): TrashItem[] {
    const rows = this.db.prepare('SELECT * FROM trash_items WHERE expires_at <= ?').all(nowIso);
    return (rows as unknown as TrashRow[]).map(toItem);
  }

  allIds(): Set<number> {
    const rows = this.db.prepare('SELECT id FROM trash_items').all() as { id: number }[];
    return new Set(rows.map((r) => r.id));
  }

  delete(id: number): void {
    this.db.prepare('DELETE FROM trash_items WHERE id = ?').run(id);
  }
}
