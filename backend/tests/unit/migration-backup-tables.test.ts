import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { runMigrations } from '../../src/database/migrations.ts';

describe('migração 16: tabelas do backup', () => {
  let db: DatabaseSync;
  beforeEach(() => {
    db = new DatabaseSync(':memory:');
    db.exec('PRAGMA foreign_keys = ON');
    runMigrations(db);
  });
  afterEach(() => db.close());

  const addTarget = (over: Record<string, string | number | null> = {}) => {
    const v = {
      name: 'x',
      kind: 'folder',
      settings: '{}',
      secrets: 's',
      schedule_hour: 3,
      keep: 30,
      created_at: '2026-01-01',
      ...over,
    };
    return db
      .prepare(
        `INSERT INTO backup_targets (name, kind, settings, secrets, schedule_hour, keep, created_at)
         VALUES (:name, :kind, :settings, :secrets, :schedule_hour, :keep, :created_at)`,
      )
      .run(v);
  };

  it('cria as três tabelas', () => {
    const names = (
      db
        .prepare("SELECT name FROM sqlite_master WHERE name LIKE 'backup_%' ORDER BY name")
        .all() as {
        name: string;
      }[]
    ).map((r) => r.name);
    expect(names).toEqual(['backup_files', 'backup_snapshots', 'backup_targets']);
  });

  it('a versão do esquema chega pelo menos à 16', () => {
    const row = db.prepare('PRAGMA user_version').get() as { user_version: number };
    expect(row.user_version).toBeGreaterThanOrEqual(16);
  });

  it('correr as migrações outra vez não faz nada nem falha', () => {
    expect(() => runMigrations(db)).not.toThrow();
  });

  it.each(['folder', 's3', 'sftp'])('aceita o tipo %s', (kind) => {
    expect(() => addTarget({ kind })).not.toThrow();
  });

  it('recusa um tipo de destino desconhecido (CHECK)', () => {
    expect(() => addTarget({ kind: 'ftp' })).toThrow();
  });

  it.each([0, 23])('aceita a hora %i', (schedule_hour) => {
    expect(() => addTarget({ schedule_hour })).not.toThrow();
  });

  it('aceita horário nulo (só à mão)', () => {
    expect(() => addTarget({ schedule_hour: null })).not.toThrow();
  });

  it.each([-1, 24])('recusa a hora %i (CHECK)', (schedule_hour) => {
    expect(() => addTarget({ schedule_hour })).toThrow();
  });

  it('keep é obrigatório', () => {
    expect(() => addTarget({ keep: null })).toThrow();
  });

  it('apagar um destino apaga em cascata os ficheiros e os backups dele', () => {
    const id = Number(addTarget().lastInsertRowid);
    db.prepare('INSERT INTO backup_files VALUES (?, ?, ?, ?, ?)').run(id, 'cloud/a', 1, 2, '[]');
    db.prepare('INSERT INTO backup_snapshots VALUES (?, ?, ?, ?, ?)').run(id, 's1', '2026', 1, 1);
    db.prepare('DELETE FROM backup_targets WHERE id = ?').run(id);
    expect(db.prepare('SELECT COUNT(*) AS n FROM backup_files').get()).toEqual({ n: 0 });
    expect(db.prepare('SELECT COUNT(*) AS n FROM backup_snapshots').get()).toEqual({ n: 0 });
  });

  it('não aceita ficheiros ou backups de um destino que não existe', () => {
    expect(() =>
      db.prepare('INSERT INTO backup_files VALUES (?, ?, ?, ?, ?)').run(99, 'p', 1, 2, '[]'),
    ).toThrow();
    expect(() =>
      db.prepare('INSERT INTO backup_snapshots VALUES (?, ?, ?, ?, ?)').run(99, 's', 'd', 1, 1),
    ).toThrow();
  });

  it('o mesmo caminho não se repete no mesmo destino (chave primária)', () => {
    const id = Number(addTarget().lastInsertRowid);
    const insert = db.prepare('INSERT INTO backup_files VALUES (?, ?, ?, ?, ?)');
    insert.run(id, 'cloud/a', 1, 2, '[]');
    expect(() => insert.run(id, 'cloud/a', 1, 2, '[]')).toThrow();
  });
});
