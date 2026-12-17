import type { Database } from '../../database/database.ts';
import type { Space } from '../../storage/storage-layout.ts';

export interface ShareLink {
  id: number;
  ownerId: number;
  space: Space;
  /** Shared path, relative to the space root. */
  path: string;
  type: 'file' | 'folder';
  passwordHash: string | null;
  createdAt: string;
  /** `null` = never expires. */
  expiresAt: string | null;
}

interface Row {
  id: number;
  owner_id: number;
  space: Space;
  path: string;
  type: 'file' | 'folder';
  password_hash: string | null;
  created_at: string;
  expires_at: string | null;
}

const toLink = (r: Row): ShareLink => ({
  id: r.id,
  ownerId: r.owner_id,
  space: r.space,
  path: r.path,
  type: r.type,
  passwordHash: r.password_hash,
  createdAt: r.created_at,
  expiresAt: r.expires_at,
});

export type NewShareLink = Omit<ShareLink, 'id'>;

/** Access to the `share_links` table. SQL only here. */
export class LinksRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  insert(link: NewShareLink): ShareLink {
    const result = this.db
      .prepare(
        `INSERT INTO share_links (owner_id, space, path, type, password_hash, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        link.ownerId,
        link.space,
        link.path,
        link.type,
        link.passwordHash,
        link.createdAt,
        link.expiresAt,
      );
    return { ...link, id: Number(result.lastInsertRowid) };
  }

  findById(id: number): ShareLink | null {
    const row = this.db.prepare('SELECT * FROM share_links WHERE id = ?').get(id) as
      Row | undefined;
    return row ? toLink(row) : null;
  }

  listByOwner(ownerId: number): ShareLink[] {
    const rows = this.db
      .prepare('SELECT * FROM share_links WHERE owner_id = ? ORDER BY id DESC')
      .all(ownerId) as unknown as Row[];
    return rows.map(toLink);
  }

  delete(id: number): void {
    this.db.prepare('DELETE FROM share_links WHERE id = ?').run(id);
  }

  /** Deletes links that expired before [now] (ISO). Returns how many. */
  deleteExpired(now: string): number {
    const result = this.db
      .prepare('DELETE FROM share_links WHERE expires_at IS NOT NULL AND expires_at <= ?')
      .run(now);
    return Number(result.changes);
  }
}
