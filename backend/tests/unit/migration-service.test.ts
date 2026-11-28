import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SettingsFile } from '../../src/config/settings-file.ts';
import {
  MigrationService,
  type MigrationState,
} from '../../src/modules/storage/migration.service.ts';
import { MARKER_FILENAME, StorageLayout } from '../../src/storage/storage-layout.ts';

interface Env {
  tmp: string;
  from: string;
  settings: SettingsFile;
  db: DatabaseSync;
  service: MigrationService;
  switched: string[];
  newDir(name?: string): string;
}

function createEnv(fixedByEnv = false): Env {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-mig-'));
  const from = path.join(tmp, 'antigo');
  const layout = new StorageLayout(from, true);
  layout.initialize();
  const dbFile = path.join(layout.systemDir, 'meu-cloud.db');
  const db = new DatabaseSync(dbFile);
  db.exec('CREATE TABLE t (id INTEGER PRIMARY KEY, nome TEXT)');
  db.exec("INSERT INTO t (nome) VALUES ('um'), ('dois')");
  const settings = new SettingsFile(path.join(tmp, 'config'));
  const switched: string[] = [];
  const service = new MigrationService({
    layout,
    db,
    databaseFile: dbFile,
    settings,
    storageFixedByEnv: fixedByEnv,
    onSwitch: (p) => {
      switched.push(p);
    },
  });
  return { tmp, from, settings, db, service, switched, newDir: (n = 'novo') => path.join(tmp, n) };
}

async function waitFor(env: Env, states: MigrationState[]): Promise<void> {
  for (let i = 0; i < 500; i++) {
    if (states.includes(env.service.current.state)) return;
    await new Promise((r) => setTimeout(r, 10));
  }
  throw new Error(`Estado não atingido: ${states.join(',')} (está ${env.service.current.state})`);
}

describe('MigrationService', () => {
  let env: Env;
  beforeEach(() => {
    env = createEnv();
  });
  afterEach(() => {
    vi.restoreAllMocks();
    env.db.close();
    fs.rmSync(env.tmp, { recursive: true, force: true });
  });

  const seed = () => {
    fs.mkdirSync(path.join(env.from, 'users/1/Fotos'), { recursive: true });
    fs.writeFileSync(path.join(env.from, 'users/1/Fotos/a.txt'), 'olá');
    fs.writeFileSync(path.join(env.from, 'shared/b.txt'), 'mundo!');
    fs.mkdirSync(path.join(env.from, 'users/1/Vazia'));
    const when = new Date('2020-01-02T03:04:05Z');
    fs.utimesSync(path.join(env.from, 'shared/b.txt'), when, when);
  };

  /** Bloqueia o copyFile até `release()`: mantém a cópia "a decorrer". */
  const holdCopy = () => {
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    const original = fsp.copyFile.bind(fsp);
    vi.spyOn(fsp, 'copyFile').mockImplementation(async (...args) => {
      await gate;
      return original(...args);
    });
    return release;
  };

  const invalid = (fn: () => unknown, key?: string) => {
    try {
      fn();
    } catch (e) {
      expect(e).toMatchObject({ code: 'STORAGE_PATH_INVALID' });
      if (key) expect((e as { options: { key: string } }).options.key).toBe(key);
      return;
    }
    throw new Error('devia ter lançado STORAGE_PATH_INVALID');
  };

  describe('start: validação', () => {
    it('recusa um caminho relativo', () => {
      invalid(() => env.service.start('relativo/pasta'), 'error.storagePathRelative');
    });

    it('recusa o próprio armazenamento atual', () => {
      invalid(() => env.service.start(env.from), 'error.storageSameOrInside');
    });

    it('recusa uma pasta dentro do armazenamento atual', () => {
      invalid(() => env.service.start(path.join(env.from, 'sub')), 'error.storageSameOrInside');
    });

    it('recusa uma pasta que contém o armazenamento atual', () => {
      invalid(() => env.service.start(env.tmp), 'error.storageSameOrInside');
    });

    it('recusa uma pasta que não está vazia', () => {
      const dir = env.newDir();
      fs.mkdirSync(dir);
      fs.writeFileSync(path.join(dir, 'x.txt'), 'x');
      invalid(() => env.service.start(dir), 'error.storageNotEmpty');
    });

    it('aceita uma pasta existente mas vazia', async () => {
      const dir = env.newDir();
      fs.mkdirSync(dir);
      env.service.start(dir);
      await waitFor(env, ['done']);
    });

    it('recusa quando o armazenamento é fixado pelo ambiente', () => {
      const fixed = createEnv(true);
      try {
        invalid(() => fixed.service.start(fixed.newDir()), 'error.storageFixedByEnv');
      } finally {
        fixed.db.close();
        fs.rmSync(fixed.tmp, { recursive: true, force: true });
      }
    });

    it('não altera o estado quando a validação falha', () => {
      invalid(() => env.service.start('relativo'));
      expect(env.service.current.state).toBe('idle');
      expect(env.service.readOnly).toBe(false);
    });

    it('recusa uma segunda mudança durante a cópia (MIGRATION_RUNNING)', async () => {
      seed();
      const release = holdCopy();
      env.service.start(env.newDir());
      expect(() => env.service.start(env.newDir('outro'))).toThrowError(
        expect.objectContaining({ code: 'MIGRATION_RUNNING' }),
      );
      release();
      await waitFor(env, ['done']);
    });
  });

  describe('cópia completa', () => {
    it('devolve o estado copying logo ao começar', async () => {
      seed();
      const release = holdCopy();
      const status = env.service.start(env.newDir());
      expect(status.state).toBe('copying');
      expect(status.from).toBe(env.from);
      expect(status.to).toBe(env.newDir());
      release();
      await waitFor(env, ['done']);
    });

    it('copia os ficheiros com o mesmo conteúdo e as mesmas datas', async () => {
      seed();
      const to = env.newDir();
      env.service.start(to);
      await waitFor(env, ['done']);
      expect(fs.readFileSync(path.join(to, 'users/1/Fotos/a.txt'), 'utf8')).toBe('olá');
      expect(fs.readFileSync(path.join(to, 'shared/b.txt'), 'utf8')).toBe('mundo!');
      const mtime = fs.statSync(path.join(to, 'shared/b.txt')).mtime.toISOString();
      expect(mtime).toBe('2020-01-02T03:04:05.000Z');
    });

    it('copia as pastas vazias', async () => {
      seed();
      const to = env.newDir();
      env.service.start(to);
      await waitFor(env, ['done']);
      expect(fs.statSync(path.join(to, 'users/1/Vazia')).isDirectory()).toBe(true);
      expect(fs.readdirSync(path.join(to, 'trash'))).toEqual([]);
    });

    it('copia a base de dados com os dados (VACUUM INTO)', async () => {
      const to = env.newDir();
      env.service.start(to);
      await waitFor(env, ['done']);
      const copy = new DatabaseSync(path.join(to, 'system/meu-cloud.db'));
      try {
        const rows = copy.prepare('SELECT nome FROM t ORDER BY id').all();
        expect(rows.map((r) => r.nome)).toEqual(['um', 'dois']);
      } finally {
        copy.close();
      }
    });

    it('só põe o marcador no fim (não existe durante a cópia)', async () => {
      seed();
      const to = env.newDir();
      const release = holdCopy();
      env.service.start(to);
      await new Promise((r) => setTimeout(r, 50));
      expect(fs.existsSync(path.join(to, MARKER_FILENAME))).toBe(false);
      release();
      await waitFor(env, ['done']);
      expect(fs.existsSync(path.join(to, MARKER_FILENAME))).toBe(true);
    });

    it('acaba em done com os contadores certos e sem erro', async () => {
      seed();
      env.service.start(env.newDir());
      await waitFor(env, ['done']);
      const s = env.service.current;
      expect(s.state).toBe('done');
      expect(s.totalFiles).toBe(2);
      expect(s.copiedFiles).toBe(2);
      expect(s.totalBytes).toBe(s.copiedBytes);
      expect(s.finishedAt).not.toBeNull();
      expect(s.error).toBeNull();
    });

    it('passa pelo estado copying antes de done', async () => {
      seed();
      const seen = new Set<MigrationState>();
      const poll = setInterval(() => seen.add(env.service.current.state), 1);
      env.service.start(env.newDir());
      await waitFor(env, ['done']);
      clearInterval(poll);
      expect(seen.has('copying')).toBe(true);
    });

    it('guarda storageDir, previousStorageDir e migratedAt no settings.json', async () => {
      const to = env.newDir();
      env.service.start(to);
      await waitFor(env, ['done']);
      const saved = env.settings.read();
      expect(saved.storageDir).toBe(to);
      expect(saved.previousStorageDir).toBe(env.from);
      expect(saved.migratedAt).toBeTruthy();
      expect(env.service.current.previous).toEqual({
        path: env.from,
        migratedAt: saved.migratedAt,
      });
    });

    it('chama onSwitch com o novo caminho', async () => {
      const to = env.newDir();
      env.service.start(to);
      await waitFor(env, ['done']);
      expect(env.switched).toEqual([to]);
    });

    it('deixa o disco antigo intacto', async () => {
      seed();
      env.service.start(env.newDir());
      await waitFor(env, ['done']);
      expect(fs.readFileSync(path.join(env.from, 'users/1/Fotos/a.txt'), 'utf8')).toBe('olá');
      expect(fs.existsSync(path.join(env.from, MARKER_FILENAME))).toBe(true);
      expect(fs.existsSync(path.join(env.from, 'system/meu-cloud.db'))).toBe(true);
    });

    it('fica só de leitura durante a cópia e deixa de estar no fim', async () => {
      seed();
      expect(env.service.readOnly).toBe(false);
      const release = holdCopy();
      env.service.start(env.newDir());
      expect(env.service.readOnly).toBe(true);
      release();
      await waitFor(env, ['done']);
      expect(env.service.readOnly).toBe(false);
    });
  });

  describe('cancel', () => {
    it('apaga a cópia e volta a idle, com o disco antigo e o settings intactos', async () => {
      seed();
      const to = env.newDir();
      const release = holdCopy();
      env.service.start(to);
      await new Promise((r) => setTimeout(r, 20));
      env.service.cancel();
      release();
      await waitFor(env, ['idle']);
      expect(fs.existsSync(to)).toBe(false);
      expect(env.service.readOnly).toBe(false);
      expect(env.settings.read().storageDir).toBeUndefined();
      expect(env.switched).toEqual([]);
      expect(fs.existsSync(path.join(env.from, 'shared/b.txt'))).toBe(true);
    });

    it('sem mudança a decorrer lança MIGRATION_NOT_RUNNING', () => {
      expect(() => env.service.cancel()).toThrowError(
        expect.objectContaining({ code: 'MIGRATION_NOT_RUNNING' }),
      );
    });

    it('depois de acabar já não há nada para cancelar', async () => {
      env.service.start(env.newDir());
      await waitFor(env, ['done']);
      expect(() => env.service.cancel()).toThrowError(
        expect.objectContaining({ code: 'MIGRATION_NOT_RUNNING' }),
      );
    });
  });

  describe('falhas', () => {
    it('falha na verificação: estado failed com erro e settings inalterado', async () => {
      seed();
      const original = fsp.copyFile.bind(fsp);
      // Cópia truncada: o tamanho no destino não bate certo.
      vi.spyOn(fsp, 'copyFile').mockImplementation(async (src, dest, ...rest) => {
        await original(src, dest, ...rest);
        if (String(src).endsWith('b.txt')) fs.writeFileSync(dest as string, 'x');
      });
      env.service.start(env.newDir());
      await waitFor(env, ['failed']);
      const s = env.service.current;
      expect(s.error).toContain('b.txt');
      expect(s.finishedAt).not.toBeNull();
      expect(env.settings.read().storageDir).toBeUndefined();
      expect(env.switched).toEqual([]);
      expect(env.service.readOnly).toBe(false);
    });

    it('depois de falhar já se pode tentar outra vez', async () => {
      seed();
      const spy = vi.spyOn(fsp, 'copyFile').mockRejectedValueOnce(new Error('disco cheio'));
      env.service.start(env.newDir());
      await waitFor(env, ['failed']);
      expect(env.service.current.error).toBe('disco cheio');
      spy.mockRestore();
      env.service.start(env.newDir('outro'));
      await waitFor(env, ['done']);
    });
  });

  describe('dismiss', () => {
    it('limpa previous e volta a idle', async () => {
      env.service.start(env.newDir());
      await waitFor(env, ['done']);
      expect(env.service.current.previous).not.toBeNull();
      env.service.dismiss();
      expect(env.service.current.previous).toBeNull();
      expect(env.service.current.state).toBe('idle');
      expect(env.settings.read().previousStorageDir).toBeNull();
      expect(env.settings.read().storageDir).toBeTruthy();
    });

    it('não faz nada durante a cópia', async () => {
      seed();
      const release = holdCopy();
      env.service.start(env.newDir());
      env.service.dismiss();
      expect(env.service.current.state).toBe('copying');
      release();
      await waitFor(env, ['done']);
    });
  });
});
