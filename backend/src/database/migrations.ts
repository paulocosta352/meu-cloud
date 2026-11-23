import type { DatabaseSync } from 'node:sqlite';

/**
 * Migrações do esquema da base de dados, por ordem.
 *
 * REGRA: nunca alterar uma migração que já foi aplicada; acrescentar sempre uma nova
 * no fim da lista. A versão aplicada fica guardada em `PRAGMA user_version`.
 */
const MIGRATIONS: string[] = [
  // 1 — utilizadores e convites
  `
  CREATE TABLE users (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    username       TEXT    NOT NULL UNIQUE,
    password_hash  TEXT    NOT NULL,
    role           TEXT    NOT NULL CHECK (role IN ('user', 'admin')),
    -- Incrementa ao mudar a password: invalida todos os tokens antigos.
    token_version  INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
  );

  CREATE TABLE invites (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- Só se guarda o hash do código, nunca o código em si.
    code_hash   TEXT    NOT NULL UNIQUE,
    role        TEXT    NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
    created_by  INTEGER REFERENCES users(id) ON DELETE SET NULL,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    expires_at  TEXT    NOT NULL,
    used_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    used_at     TEXT
  );
  `,
];

export function runMigrations(db: DatabaseSync): void {
  const row = db.prepare('PRAGMA user_version').get() as { user_version: number };
  const current = row.user_version;

  for (let version = current + 1; version <= MIGRATIONS.length; version++) {
    db.exec('BEGIN');
    try {
      db.exec(MIGRATIONS[version - 1]!);
      db.exec(`PRAGMA user_version = ${version}`);
      db.exec('COMMIT');
    } catch (err) {
      db.exec('ROLLBACK');
      throw err;
    }
  }
}
