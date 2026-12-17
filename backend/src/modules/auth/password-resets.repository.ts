import type { Database } from '../../database/database.ts';

export interface PasswordReset {
  id: number;
  userId: number;
  codeHash: string;
  expiresAt: string;
  attempts: number;
  usedAt: string | null;
}

interface PasswordResetRow {
  id: number;
  user_id: number;
  code_hash: string;
  expires_at: string;
  attempts: number;
  used_at: string | null;
}

function toReset(row: PasswordResetRow): PasswordReset {
  return {
    id: row.id,
    userId: row.user_id,
    codeHash: row.code_hash,
    expiresAt: row.expires_at,
    attempts: row.attempts,
    usedAt: row.used_at,
  };
}

/** Access to the `password_resets` table. */
export class PasswordResetsRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  /** Creates a new request and invalidates that user's previous ones (only the latest code is valid). */
  replace(data: { userId: number; codeHash: string; expiresAt: string }): void {
    this.db.prepare('DELETE FROM password_resets WHERE user_id = ?').run(data.userId);
    this.db
      .prepare('INSERT INTO password_resets (user_id, code_hash, expires_at) VALUES (?, ?, ?)')
      .run(data.userId, data.codeHash, data.expiresAt);
  }

  /** The user's pending (unused) request, if any. */
  findActive(userId: number): PasswordReset | undefined {
    const row = this.db
      .prepare(
        'SELECT * FROM password_resets WHERE user_id = ? AND used_at IS NULL ORDER BY id DESC LIMIT 1',
      )
      .get(userId);
    return row ? toReset(row as unknown as PasswordResetRow) : undefined;
  }

  addAttempt(id: number): void {
    this.db.prepare('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?').run(id);
  }

  markUsed(id: number, now: string): void {
    this.db.prepare('UPDATE password_resets SET used_at = ? WHERE id = ?').run(now, id);
  }
}
