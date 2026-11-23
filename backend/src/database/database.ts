import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { runMigrations } from './migrations.ts';

export type Database = DatabaseSync;

/** Abre (ou cria) a base de dados SQLite e aplica as migrações pendentes. */
export function openDatabase(file: string): Database {
  if (file !== ':memory:') fs.mkdirSync(path.dirname(file), { recursive: true });

  const db = new DatabaseSync(file);
  // WAL: leituras e escritas em simultâneo e mais resistente a cortes de energia.
  db.exec('PRAGMA journal_mode = WAL');
  db.exec('PRAGMA foreign_keys = ON');
  db.exec('PRAGMA busy_timeout = 5000');

  runMigrations(db);
  return db;
}

/**
 * Corre `fn` dentro de uma transação: ou tudo é gravado, ou nada é.
 * (O `fn` tem de ser síncrono — o node:sqlite é síncrono.)
 */
export function transaction<T>(db: Database, fn: () => T): T {
  db.exec('BEGIN IMMEDIATE');
  try {
    const result = fn();
    db.exec('COMMIT');
    return result;
  } catch (err) {
    db.exec('ROLLBACK');
    throw err;
  }
}
