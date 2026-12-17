import type { Database } from '../../database/database.ts';

export interface FolderShare {
  id: number;
  ownerId: number;
  /** Folder in the owner's personal space. */
  path: string;
  /** Who it's shared with. */
  userId: number;
  canEdit: boolean;
  createdAt: string;
}

/** A share with people's names (for display in the app). */
export interface FolderShareWithNames extends FolderShare {
  ownerName: string;
  userName: string;
}

interface Row {
  id: number;
  owner_id: number;
  path: string;
  user_id: number;
  can_edit: number;
  created_at: string;
  owner_name?: string;
  user_name?: string;
}

const toShare = (r: Row): FolderShareWithNames => ({
  id: r.id,
  ownerId: r.owner_id,
  path: r.path,
  userId: r.user_id,
  canEdit: r.can_edit === 1,
  createdAt: r.created_at,
  ownerName: r.owner_name ?? '',
  userName: r.user_name ?? '',
});

const SELECT_WITH_NAMES = `
  SELECT s.*, o.username AS owner_name, u.username AS user_name
  FROM folder_shares s
  JOIN users o ON o.id = s.owner_id
  JOIN users u ON u.id = s.user_id`;

/** Access to the `folder_shares` table. SQL only here. */
export class SharesRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  /** Creates the share, or changes the permission if one already exists for that person and folder. */
  upsert(share: Omit<FolderShare, 'id'>): FolderShareWithNames {
    this.db
      .prepare(
        `INSERT INTO folder_shares (owner_id, path, user_id, can_edit, created_at)
         VALUES (?, ?, ?, ?, ?)
         ON CONFLICT (owner_id, path, user_id) DO UPDATE SET can_edit = excluded.can_edit`,
      )
      .run(share.ownerId, share.path, share.userId, share.canEdit ? 1 : 0, share.createdAt);
    const row = this.db
      .prepare(`${SELECT_WITH_NAMES} WHERE s.owner_id = ? AND s.path = ? AND s.user_id = ?`)
      .get(share.ownerId, share.path, share.userId) as unknown as Row;
    return toShare(row);
  }

  findById(id: number): FolderShareWithNames | null {
    const row = this.db.prepare(`${SELECT_WITH_NAMES} WHERE s.id = ?`).get(id) as Row | undefined;
    return row ? toShare(row) : null;
  }

  /** Shares created by [ownerId]. */
  listByOwner(ownerId: number): FolderShareWithNames[] {
    const rows = this.db
      .prepare(`${SELECT_WITH_NAMES} WHERE s.owner_id = ? ORDER BY s.path, u.username`)
      .all(ownerId) as unknown as Row[];
    return rows.map(toShare);
  }

  /** Folders shared WITH [userId]. */
  listForUser(userId: number): FolderShareWithNames[] {
    const rows = this.db
      .prepare(`${SELECT_WITH_NAMES} WHERE s.user_id = ? ORDER BY o.username, s.path`)
      .all(userId) as unknown as Row[];
    return rows.map(toShare);
  }

  setCanEdit(id: number, canEdit: boolean): void {
    this.db.prepare('UPDATE folder_shares SET can_edit = ? WHERE id = ?').run(canEdit ? 1 : 0, id);
  }

  delete(id: number): void {
    this.db.prepare('DELETE FROM folder_shares WHERE id = ?').run(id);
  }
}
