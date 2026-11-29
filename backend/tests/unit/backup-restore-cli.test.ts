import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { listBackups, readTargetFile, restoreBackup } from '../../src/cli/backup-restore.ts';
import { BackupRepo, backupFile, type Snapshot } from '../../src/modules/backup/backup.engine.ts';
import { FolderTarget } from '../../src/modules/backup/backup.targets.ts';
import { MARKER_FILENAME } from '../../src/storage/storage-layout.ts';

const KDF = { N: 1024, r: 8, p: 1 };
const PASSWORD = 'password-do-backup';

describe('CLI de restauro do backup', () => {
  let root: string;
  let dest: string;
  let source: string;
  let spec: { kind: 'folder'; settings: { path: string } };
  let snapA: string;

  const write = (rel: string, content: string) => {
    const full = path.join(source, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    return full;
  };

  /** Cria um backup real (como o serviço faria) com 2 snapshots. */
  async function seed() {
    const { repo } = await BackupRepo.openOrCreate(new FolderTarget(dest), PASSWORD, KDF);
    await repo.loadKnown();
    const entry = async (p: string, file: string) => {
      const st = fs.statSync(file);
      return {
        p,
        s: st.size,
        m: Math.floor(st.mtimeMs),
        c: await backupFile(repo, file, () => {}),
      };
    };
    const dbFile = path.join(source, 'copia.db');
    const db = new DatabaseSync(dbFile);
    db.exec('CREATE TABLE t (n INTEGER); INSERT INTO t VALUES (42)');
    db.close();
    const snapshot: Snapshot = {
      version: 1,
      createdAt: '2026-01-01T00:00:00.000Z',
      externals: { '2': { name: 'Fil/mes: HD', path: '/mnt/filmes' } },
      entries: [
        await entry('cloud/users/1/a.txt', path.join(source, 'a.txt')),
        { p: 'cloud/users/1/vazia', s: 0, m: 0, c: [], d: true },
        await entry('external/2/x/filme.mkv', path.join(source, 'filme.mkv')),
        await entry('database/meu-cloud.db', dbFile),
      ],
    };
    snapA = '2026-01-01T00-00-00-000Z';
    await repo.writeSnapshot(snapA, snapshot);
    await repo.writeSnapshot('2026-02-01T00-00-00-000Z', { ...snapshot, entries: [] });
  }

  beforeEach(async () => {
    root = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-cli-'));
    dest = path.join(root, 'destino');
    source = path.join(root, 'origem');
    fs.mkdirSync(source);
    write('a.txt', 'olá');
    write('filme.mkv', 'video');
    spec = { kind: 'folder', settings: { path: dest } };
    await seed();
  });
  afterEach(() => fs.rmSync(root, { recursive: true, force: true }));

  describe('readTargetFile', () => {
    const file = () => path.join(root, 'destino.json');

    it('lê um ficheiro de destino válido', () => {
      fs.writeFileSync(file(), JSON.stringify({ kind: 'folder', settings: { path: '/x' } }));
      expect(readTargetFile(file())).toEqual({ kind: 'folder', settings: { path: '/x' } });
    });

    it('mantém os segredos se existirem', () => {
      fs.writeFileSync(
        file(),
        JSON.stringify({ kind: 's3', settings: {}, secrets: { accessKeyId: 'a' } }),
      );
      expect(readTargetFile(file()).secrets).toEqual({ accessKeyId: 'a' });
    });

    it('recusa um kind desconhecido', () => {
      fs.writeFileSync(file(), JSON.stringify({ kind: 'ftp', settings: {} }));
      expect(() => readTargetFile(file())).toThrow('inválido');
    });

    it('recusa um ficheiro sem settings', () => {
      fs.writeFileSync(file(), JSON.stringify({ kind: 'folder' }));
      expect(() => readTargetFile(file())).toThrow('inválido');
    });

    it('lança com JSON inválido', () => {
      fs.writeFileSync(file(), '{ isto não é json');
      expect(() => readTargetFile(file())).toThrow();
    });

    it('lança se o ficheiro não existir', () => {
      expect(() => readTargetFile(path.join(root, 'nada.json'))).toThrow();
    });
  });

  describe('listBackups', () => {
    it('lista os backups do mais antigo para o mais recente', async () => {
      expect(await listBackups(spec, PASSWORD)).toEqual([
        '2026-01-01T00-00-00-000Z',
        '2026-02-01T00-00-00-000Z',
      ]);
    });

    it('com a password errada dá "Password errada"', async () => {
      await expect(listBackups(spec, 'outra-password-1')).rejects.toThrow('Password errada');
    });

    it('num destino sem backup dá uma mensagem clara e não cria nada', async () => {
      const empty = path.join(root, 'vazio');
      await expect(
        listBackups({ kind: 'folder', settings: { path: empty } }, PASSWORD),
      ).rejects.toThrow('Não há nenhum backup');
      expect(fs.existsSync(path.join(empty, 'config'))).toBe(false);
    });
  });

  describe('restoreBackup', () => {
    let to: string;
    beforeEach(() => {
      to = path.join(root, 'restaurado');
    });

    it('restaura a estrutura storage/ + discos/ + marcador + base de dados', async () => {
      const res = await restoreBackup(spec, PASSWORD, to, snapA);
      expect(res).toEqual({ snapshot: snapA, files: 4 });
      expect(fs.readFileSync(path.join(to, 'storage/users/1/a.txt'), 'utf8')).toBe('olá');
      expect(fs.statSync(path.join(to, 'storage/users/1/vazia')).isDirectory()).toBe(true);
      expect(fs.readFileSync(path.join(to, 'discos/2-Fil_mes_ HD/x/filme.mkv'), 'utf8')).toBe(
        'video',
      );
      expect(fs.readFileSync(path.join(to, 'storage', MARKER_FILENAME), 'utf8')).toContain(
        'Meu Cloud storage root',
      );
      const db = new DatabaseSync(path.join(to, 'storage/system/meu-cloud.db'));
      try {
        expect(db.prepare('SELECT n FROM t').get()).toEqual({ n: 42 });
      } finally {
        db.close();
      }
    });

    it('sem indicar o backup usa o mais recente', async () => {
      const res = await restoreBackup(spec, PASSWORD, to);
      expect(res.snapshot).toBe('2026-02-01T00-00-00-000Z');
      expect(res.files).toBe(0);
      expect(fs.existsSync(path.join(to, 'storage', MARKER_FILENAME))).toBe(true);
    });

    it('não substitui um marcador que já exista no backup', async () => {
      const { repo } = await BackupRepo.openOrCreate(new FolderTarget(dest), PASSWORD, KDF);
      await repo.loadKnown();
      const marker = write(MARKER_FILENAME, 'original do backup');
      const st = fs.statSync(marker);
      await repo.writeSnapshot('2026-03-01T00-00-00-000Z', {
        version: 1,
        createdAt: '2026-03-01T00:00:00.000Z',
        externals: {},
        entries: [
          {
            p: `cloud/${MARKER_FILENAME}`,
            s: st.size,
            m: Math.floor(st.mtimeMs),
            c: await backupFile(repo, marker, () => {}),
          },
        ],
      });
      await restoreBackup(spec, PASSWORD, to);
      expect(fs.readFileSync(path.join(to, 'storage', MARKER_FILENAME), 'utf8')).toBe(
        'original do backup',
      );
    });

    it('aceita uma pasta de destino que existe mas está vazia', async () => {
      fs.mkdirSync(to);
      await expect(restoreBackup(spec, PASSWORD, to, snapA)).resolves.toBeDefined();
    });

    it('recusa uma pasta que não está vazia e não lhe toca', async () => {
      fs.mkdirSync(to);
      fs.writeFileSync(path.join(to, 'meu.txt'), 'importante');
      await expect(restoreBackup(spec, PASSWORD, to, snapA)).rejects.toThrow('não está vazia');
      expect(fs.readdirSync(to)).toEqual(['meu.txt']);
    });

    it('recusa a password errada e não cria a pasta', async () => {
      await expect(restoreBackup(spec, 'outra-password-1', to, snapA)).rejects.toThrow(
        'Password errada',
      );
      expect(fs.existsSync(to)).toBe(false);
    });

    it('recusa um destino sem backup', async () => {
      await expect(
        restoreBackup(
          { kind: 'folder', settings: { path: path.join(root, 'vazio') } },
          PASSWORD,
          to,
        ),
      ).rejects.toThrow('Não há nenhum backup');
    });

    it('recusa um backup que não existe', async () => {
      await expect(restoreBackup(spec, PASSWORD, to, '2020-01-01T00-00-00-000Z')).rejects.toThrow(
        'Backup não encontrado',
      );
    });

    it('recusa quando o destino não tem nenhum snapshot', async () => {
      const emptyRepo = path.join(root, 'sem-snaps');
      await BackupRepo.openOrCreate(new FolderTarget(emptyRepo), PASSWORD, KDF);
      await expect(
        restoreBackup({ kind: 'folder', settings: { path: emptyRepo } }, PASSWORD, to),
      ).rejects.toThrow('Backup não encontrado');
    });

    it('chama o log de progresso (de 500 em 500 ficheiros) sem rebentar', async () => {
      const lines: string[] = [];
      await restoreBackup(spec, PASSWORD, to, snapA, (l) => lines.push(l));
      expect(lines).toEqual([]); // só 4 ficheiros: nenhum aviso
    });
  });
});
