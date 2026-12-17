import type { Database } from '../../database/database.ts';
import type { Role } from '../users/users.types.ts';

export interface Invite {
  id: number;
  role: Role;
  createdBy: number | null;
  createdAt: string;
  expiresAt: string;
  usedBy: number | null;
  usedAt: string | null;
}

interface InviteRow {
  id: number;
  role: Role;
  created_by: number | null;
  created_at: string;
  expires_at: string;
  used_by: number | null;
  used_at: string | null;
}

function toInvite(row: InviteRow): Invite {
  return {
    id: row.id,
    role: row.role,
    createdBy: row.created_by,
    createdAt: row.created_at,
    expiresAt: row.expires_at,
    usedBy: row.used_by,
    usedAt: row.used_at,
  };
}

/** Access to the `invites` table. */
export class InvitesRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  insert(data: {
    codeHash: string;
    role: Role;
    createdBy: number | null;
    expiresAt: string;
  }): Invite {
    const result = this.db
      .prepare('INSERT INTO invites (code_hash, role, created_by, expires_at) VALUES (?, ?, ?, ?)')
      .run(data.codeHash, data.role, data.createdBy, data.expiresAt);
    return this.findById(Number(result.lastInsertRowid))!;
  }

  findById(id: number): Invite | undefined {
    const row = this.db.prepare('SELECT * FROM invites WHERE id = ?').get(id);
    return row ? toInvite(row as unknown as InviteRow) : undefined;
  }

  /** Invite with this hash that hasn't been used or expired yet. */
  findUsable(codeHash: string, now: string): Invite | undefined {
    const row = this.db
      .prepare('SELECT * FROM invites WHERE code_hash = ? AND used_by IS NULL AND expires_at > ?')
      .get(codeHash, now);
    return row ? toInvite(row as unknown as InviteRow) : undefined;
  }

  list(): Invite[] {
    const rows = this.db.prepare('SELECT * FROM invites ORDER BY id DESC').all();
    return (rows as unknown as InviteRow[]).map(toInvite);
  }

  markUsed(id: number, userId: number, now: string): void {
    this.db
      .prepare('UPDATE invites SET used_by = ?, used_at = ? WHERE id = ?')
      .run(userId, now, id);
  }

  delete(id: number): boolean {
    return this.db.prepare('DELETE FROM invites WHERE id = ?').run(id).changes > 0;
  }
}
