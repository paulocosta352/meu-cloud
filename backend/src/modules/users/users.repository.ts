import type { Database } from '../../database/database.ts';
import type { Role, User } from './users.types.ts';

interface UserRow {
  id: number;
  username: string;
  email: string | null;
  password_hash: string;
  role: Role;
  token_version: number;
  quota_bytes: number | null;
  created_at: string;
  language: string | null;
  legal_version: string | null;
}

function toUser(row: UserRow): User {
  return {
    id: row.id,
    username: row.username,
    email: row.email,
    passwordHash: row.password_hash,
    role: row.role,
    tokenVersion: row.token_version,
    quotaBytes: row.quota_bytes,
    createdAt: row.created_at,
    language: row.language ?? null,
    legalVersion: row.legal_version ?? null,
  };
}

/** Access to the `users` table. SQL only here — no business rules. */
export class UsersRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  findById(id: number): User | undefined {
    const row = this.db.prepare('SELECT * FROM users WHERE id = ?').get(id);
    return row ? toUser(row as unknown as UserRow) : undefined;
  }

  findByUsername(username: string): User | undefined {
    const row = this.db.prepare('SELECT * FROM users WHERE username = ?').get(username);
    return row ? toUser(row as unknown as UserRow) : undefined;
  }

  findByEmail(email: string): User | undefined {
    const row = this.db.prepare('SELECT * FROM users WHERE email = ?').get(email);
    return row ? toUser(row as unknown as UserRow) : undefined;
  }

  updateEmail(id: number, email: string): User | undefined {
    this.db.prepare('UPDATE users SET email = ? WHERE id = ?').run(email, id);
    return this.findById(id);
  }

  /** Sets the quota (bytes; `null` = unlimited). Returns `false` if the user doesn't exist. */
  setQuota(id: number, quotaBytes: number | null): boolean {
    const result = this.db
      .prepare('UPDATE users SET quota_bytes = ? WHERE id = ?')
      .run(quotaBytes, id);
    return result.changes > 0;
  }

  list(): User[] {
    const rows = this.db.prepare('SELECT * FROM users ORDER BY id').all();
    return (rows as unknown as UserRow[]).map(toUser);
  }

  count(): number {
    const row = this.db.prepare('SELECT COUNT(*) AS n FROM users').get() as { n: number };
    return row.n;
  }

  insert(data: {
    username: string;
    email?: string | null;
    passwordHash: string;
    role: Role;
  }): User {
    const result = this.db
      .prepare('INSERT INTO users (username, email, password_hash, role) VALUES (?, ?, ?, ?)')
      .run(data.username, data.email ?? null, data.passwordHash, data.role);
    return this.findById(Number(result.lastInsertRowid))!;
  }

  /** Stores this person's app language (for emails). */
  setLanguage(id: number, language: string): void {
    this.db.prepare('UPDATE users SET language = ? WHERE id = ?').run(language, id);
  }

  /** Changes the password and increments token_version (invalidates all old tokens). */
  updatePassword(id: number, passwordHash: string): User | undefined {
    this.db
      .prepare('UPDATE users SET password_hash = ?, token_version = token_version + 1 WHERE id = ?')
      .run(passwordHash, id);
    return this.findById(id);
  }

  /** Records that they accepted this License/Terms version (now). */
  acceptLegal(id: number, version: string): User | undefined {
    this.db
      .prepare('UPDATE users SET legal_version = ?, legal_accepted_at = ? WHERE id = ?')
      .run(version, new Date().toISOString(), id);
    return this.findById(id);
  }

  /** Increments token_version: every session (token) of this account stops working. */
  revokeSessions(id: number): User | undefined {
    this.db.prepare('UPDATE users SET token_version = token_version + 1 WHERE id = ?').run(id);
    return this.findById(id);
  }

  delete(id: number): boolean {
    return this.db.prepare('DELETE FROM users WHERE id = ?').run(id).changes > 0;
  }
}
