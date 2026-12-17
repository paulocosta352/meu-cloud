import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { BackupService, type NewTarget } from '../../src/modules/backup/backup.service.ts';
import { createTarget, type BackupTarget } from '../../src/modules/backup/backup.targets.ts';
import { API, createTestApp, LIGHT_KDF, type TestContext } from '../helpers/test-app.ts';

const PASSWORD = 'password-do-backup';

/** Folder destination whose uploads can be made to fail and be counted. */
class SpyTarget implements BackupTarget {
  static failPuts = false;
  static puts: string[] = [];
  private readonly inner: BackupTarget;
  constructor(inner: BackupTarget) {
    this.inner = inner;
  }
  async put(name: string, data: Buffer) {
    if (SpyTarget.failPuts) throw new Error('disco cheio');
    SpyTarget.puts.push(name);
    return this.inner.put(name, data);
  }
  get(name: string) {
    return this.inner.get(name);
  }
  list(prefix: string) {
    return this.inner.list(prefix);
  }
  remove(name: string) {
    return this.inner.remove(name);
  }
  close() {
    return this.inner.close();
  }
}

describe('backup do servidor (serviço)', () => {
  let t: TestContext;
  let svc: BackupService;
  let dest: string;
  let extDir: string;
  let scratch: string;

  const write = (root: string, rel: string, content: string | Buffer = 'x') => {
    const full = path.join(root, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    return full;
  };
  const input = (over: Partial<NewTarget> = {}): NewTarget => ({
    name: 'Disco USB',
    kind: 'folder',
    settings: { path: dest },
    secrets: {},
    password: PASSWORD,
    scheduleHour: null,
    keep: 30,
    ...over,
  });
  const idle = async (service: BackupService = svc) => {
    for (let i = 0; i < 400 && service.status; i++) await new Promise((r) => setTimeout(r, 10));
    // The result is recorded right after the job finishes.
    await new Promise((r) => setTimeout(r, 10));
  };
  /** Creates a new service on the same DB (to swap a dependency). */
  const makeService = (extra: Partial<ConstructorParameters<typeof BackupService>[0]> = {}) =>
    new BackupService({
      db: t.container.db,
      layout: t.container.layout,
      externals: t.container.externalFoldersService,
      databaseFile: ':memory:',
      serverSecret: t.container.config.jwtSecret,
      kdf: LIGHT_KDF,
      ...extra,
    });
  const snapshotPaths = async (id: number, snap: string) => {
    const out: string[] = [];
    const walkBrowse = async (prefix: string) => {
      for (const item of await svc.browse(id, snap, prefix)) {
        if (item.folder) await walkBrowse(item.path);
        else out.push(item.path);
      }
    };
    await walkBrowse('');
    return out.sort();
  };
  const dbRow = (sql: string, ...args: (string | number)[]) =>
    t.container.db.prepare(sql).get(...args) as Record<string, unknown> | undefined;
  const code = async (p: Promise<unknown> | (() => unknown)) => {
    try {
      await (typeof p === 'function' ? p() : p);
    } catch (err) {
      return (err as { code?: string }).code;
    }
    return undefined;
  };

  beforeEach(async () => {
    SpyTarget.failPuts = false;
    SpyTarget.puts = [];
    t = await createTestApp(
      {},
      {
        backup: {
          kdf: LIGHT_KDF,
          makeTarget: (kind, settings, secrets) =>
            new SpyTarget(createTarget(kind, settings as never, secrets)),
        },
      },
    );
    svc = t.container.backupService;
    scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-bk-'));
    dest = path.join(scratch, 'destino');
    extDir = path.join(scratch, 'Filmes');
    fs.mkdirSync(extDir);
  });
  afterEach(async () => {
    await idle();
    await t.close();
    fs.rmSync(scratch, { recursive: true, force: true });
  });

  describe('create', () => {
    it('cria o destino e o backup no destino (sem backups ainda)', async () => {
      const { target, existing } = await svc.create(input());
      expect(existing).toBe(false);
      expect(target).toMatchObject({
        name: 'Disco USB',
        kind: 'folder',
        scheduleHour: null,
        keep: 30,
        snapshots: 0,
        lastSnapshot: null,
        lastError: null,
      });
      expect(fs.existsSync(path.join(dest, 'config'))).toBe(true);
      expect(svc.list()).toHaveLength(1);
    });

    it('recusa uma pasta relativa com BACKUP_TARGET_FAILED', async () => {
      const err = await code(svc.create(input({ settings: { path: 'relativo/pasta' } })));
      expect(err).toBe('BACKUP_TARGET_FAILED');
      expect(svc.list()).toEqual([]);
    });

    it('recusa uma pasta dentro do armazenamento com BACKUP_INSIDE_STORAGE', async () => {
      const inside = path.join(t.storageDir, 'backups');
      expect(await code(svc.create(input({ settings: { path: inside } })))).toBe(
        'BACKUP_INSIDE_STORAGE',
      );
      expect(await code(svc.create(input({ settings: { path: t.storageDir } })))).toBe(
        'BACKUP_INSIDE_STORAGE',
      );
      expect(svc.list()).toEqual([]);
    });

    it('aceita uma pasta ao lado do armazenamento com nome parecido', async () => {
      const sibling = `${t.storageDir}-irmao`;
      try {
        const res = await svc.create(input({ settings: { path: sibling } }));
        expect(res.existing).toBe(false);
      } finally {
        fs.rmSync(sibling, { recursive: true, force: true });
      }
    });

    it('com um backup já existente no destino devolve existing: true e sincroniza os backups', async () => {
      const first = (await svc.create(input())).target;
      write(t.storageDir, 'users/1/a.txt', 'olá');
      await svc.run(first.id);
      const run2 = await svc.run(first.id);
      svc.remove(first.id); // "server reinstalled": forgets the destination, the backup stays there
      expect(svc.list()).toEqual([]);

      const again = await svc.create(input({ name: 'Reencontrado' }));
      expect(again.existing).toBe(true);
      expect(again.target.snapshots).toBe(2);
      expect(again.target.lastSnapshot?.id).toBe(run2.id);
      expect(svc.snapshots(again.target.id)).toHaveLength(2);
    });

    it('com a password errada num backup existente dá BACKUP_WRONG_PASSWORD', async () => {
      await svc.create(input());
      const err = await code(svc.create(input({ password: 'outra-password-1' })));
      expect(err).toBe('BACKUP_WRONG_PASSWORD');
      expect(svc.list()).toHaveLength(1);
    });

    it('guarda os segredos encriptados: a password não aparece em claro na BD', async () => {
      await svc.create(
        input({ password: 'password-super-visivel', secrets: { password: 'sftp-pw-visivel' } }),
      );
      const row = dbRow('SELECT * FROM backup_targets') as { secrets: string; settings: string };
      const all = JSON.stringify(row) + Buffer.from(row.secrets, 'base64').toString('latin1');
      expect(all).not.toContain('password-super-visivel');
      expect(all).not.toContain('sftp-pw-visivel');
      expect(row.settings).not.toContain('password');
    });

    it('a vista do destino não expõe segredos', async () => {
      const { target } = await svc.create(input({ secrets: { password: 'sftp-pw-visivel' } }));
      expect(JSON.stringify(target)).not.toContain('sftp-pw-visivel');
      expect(JSON.stringify(target)).not.toContain(PASSWORD);
    });
  });

  describe('update e remove', () => {
    it('update muda nome, horário e quantos backups guardar', async () => {
      const { target } = await svc.create(input());
      const up = svc.update(target.id, { name: 'Novo', scheduleHour: 5, keep: 7 });
      expect(up).toMatchObject({ name: 'Novo', scheduleHour: 5, keep: 7 });
    });

    it('update com scheduleHour null tira o horário e sem o campo mantém-no', async () => {
      const { target } = await svc.create(input({ scheduleHour: 4 }));
      expect(svc.update(target.id, { name: 'x' }).scheduleHour).toBe(4);
      expect(svc.update(target.id, { scheduleHour: null }).scheduleHour).toBeNull();
    });

    it('update de um destino inexistente dá BACKUP_NOT_FOUND', async () => {
      expect(await code(() => svc.update(99, { name: 'x' }))).toBe('BACKUP_NOT_FOUND');
    });

    it('remove esquece o destino mas deixa o backup no destino', async () => {
      const { target } = await svc.create(input());
      svc.remove(target.id);
      expect(svc.list()).toEqual([]);
      expect(fs.existsSync(path.join(dest, 'config'))).toBe(true);
    });

    it('remove apaga também a cache de ficheiros e a lista de backups (cascata)', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt');
      await svc.run(target.id);
      expect(dbRow('SELECT COUNT(*) AS n FROM backup_files')!.n).toBeGreaterThan(0);
      svc.remove(target.id);
      expect(dbRow('SELECT COUNT(*) AS n FROM backup_files')!.n).toBe(0);
      expect(dbRow('SELECT COUNT(*) AS n FROM backup_snapshots')!.n).toBe(0);
    });

    it('remove de um destino inexistente dá BACKUP_NOT_FOUND', () => {
      expect(() => svc.remove(99)).toThrowError(
        expect.objectContaining({ code: 'BACKUP_NOT_FOUND' }),
      );
    });

    it('remove do destino que está a ser usado dá BACKUP_BUSY', async () => {
      const { target } = await svc.create(input());
      svc.start(target.id);
      expect(() => svc.remove(target.id)).toThrowError(
        expect.objectContaining({ code: 'BACKUP_BUSY' }),
      );
      await idle();
    });
  });

  describe('run: o que entra no backup', () => {
    it('inclui users, shared, system e versions, e deixa de fora o lixo, miniaturas e envios', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/fotos/a.jpg', 'jpg');
      write(t.storageDir, 'shared/doc.txt', 'doc');
      write(t.storageDir, 'system/definicoes.json', '{}');
      write(t.storageDir, 'system/versions/1/v1', 'versao');
      write(t.storageDir, 'trash/lixo.txt', 'lixo');
      write(t.storageDir, 'system/thumbnails/t.webp', 'mini');
      write(t.storageDir, 'system/uploads/u.part', 'parcial');
      const snap = await svc.run(target.id);
      const paths = await snapshotPaths(target.id, snap.id);
      expect(paths).toEqual(
        expect.arrayContaining([
          'cloud/users/1/fotos/a.jpg',
          'cloud/shared/doc.txt',
          'cloud/system/definicoes.json',
          'cloud/system/versions/1/v1',
          'database/meu-cloud.db',
        ]),
      );
      expect(paths.some((p) => p.includes('trash'))).toBe(false);
      expect(paths.some((p) => p.includes('thumbnails'))).toBe(false);
      expect(paths.some((p) => p.includes('uploads'))).toBe(false);
    });

    it('inclui as pastas dos discos ligados em external/<id>/', async () => {
      const ext = t.container.externalFoldersService.create('Filmes', extDir, 'none');
      write(extDir, 'a/filme.mkv', 'video');
      const { target } = await svc.create(input());
      const snap = await svc.run(target.id);
      expect(await snapshotPaths(target.id, snap.id)).toContain(`external/${ext.id}/a/filme.mkv`);
    });

    it('guarda pastas vazias', async () => {
      const { target } = await svc.create(input());
      fs.mkdirSync(path.join(t.storageDir, 'users', '1', 'vazia'), { recursive: true });
      const snap = await svc.run(target.id);
      const items = await svc.browse(target.id, snap.id, 'cloud/users/1');
      expect(items).toEqual([expect.objectContaining({ name: 'vazia', folder: true })]);
    });

    it('não inclui os ficheiros da base de dados (a cópia vai à parte)', async () => {
      const dbFile = path.join(t.storageDir, 'system', 'meu-cloud.db');
      const own = makeService({ databaseFile: dbFile });
      for (const suffix of ['', '-wal', '-shm', '-journal'])
        write(t.storageDir, `system/meu-cloud.db${suffix}`, 'bd');
      write(t.storageDir, 'users/1/a.txt');
      const { target } = await own.create(input());
      const snap = await own.run(target.id);
      const paths = (await own.browse(target.id, snap.id, 'cloud/system')).map((i) => i.name);
      expect(paths.filter((n) => n.startsWith('meu-cloud.db'))).toEqual([]);
      expect((await own.browse(target.id, snap.id, 'database')).map((i) => i.name)).toEqual([
        'meu-cloud.db',
      ]);
    });

    it('a base de dados guardada restaura-se e abre-se com o node:sqlite', async () => {
      await t.createUser('ana');
      const { target } = await svc.create(input());
      await svc.run(target.id);
      const out = path.join(scratch, 'restaurada');
      const { restoreBackup } = await import('../../src/cli/backup-restore.ts');
      await restoreBackup({ kind: 'folder', settings: { path: dest } }, PASSWORD, out);
      const copy = new DatabaseSync(path.join(out, 'storage', 'system', 'meu-cloud.db'));
      try {
        const row = copy.prepare('SELECT username FROM users WHERE username = ?').get('ana');
        expect(row).toMatchObject({ username: 'ana' });
        const targets = copy.prepare('SELECT COUNT(*) AS n FROM backup_targets').get();
        expect(targets).toMatchObject({ n: 1 });
      } finally {
        copy.close();
      }
    });

    it('o resumo do backup conta ficheiros e bytes (sem pastas)', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', '12345');
      fs.mkdirSync(path.join(t.storageDir, 'users/1/vazia'));
      const snap = await svc.run(target.id);
      const summary = svc.snapshots(target.id)[0]!;
      expect(summary.id).toBe(snap.id);
      expect(summary.bytes).toBeGreaterThanOrEqual(5);
      const items = await snapshotPaths(target.id, snap.id);
      expect(summary.files).toBe(items.length);
    });

    it('atualiza last_success_at e limpa o último erro', async () => {
      const { target } = await svc.create(input());
      t.container.db
        .prepare('UPDATE backup_targets SET last_error = ? WHERE id = ?')
        .run('velho', target.id);
      await svc.run(target.id);
      const view = svc.get(target.id);
      expect(view.lastError).toBeNull();
      expect(view.lastSuccessAt).not.toBeNull();
      expect(view.lastRunAt).not.toBeNull();
    });
  });

  describe('run: incremental', () => {
    it('o 2.º backup sem mudanças não envia blocos novos de ficheiros', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo a');
      write(t.storageDir, 'users/1/b.txt', 'conteudo b');
      await svc.run(target.id);
      const blocks = (log: string[]) => log.filter((n) => n.startsWith('data/'));
      const first = blocks(SpyTarget.puts).length;
      expect(first).toBeGreaterThanOrEqual(3);
      SpyTarget.puts = [];
      await svc.run(target.id);
      // with no changes, only the DB copy chunk can be uploaded (it always changes)
      expect(blocks(SpyTarget.puts).length).toBeLessThanOrEqual(1);
    });

    it('só envia o ficheiro que mudou', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo a');
      write(t.storageDir, 'users/1/b.txt', 'conteudo b');
      await svc.run(target.id);
      SpyTarget.puts = [];
      write(t.storageDir, 'users/1/a.txt', 'conteudo a MUDADO');
      await svc.run(target.id);
      const blocks = SpyTarget.puts.filter((n) => n.startsWith('data/')).length;
      expect(blocks).toBeLessThanOrEqual(2); // the changed file + the DB
      expect(blocks).toBeGreaterThanOrEqual(1);
    });

    it('um ficheiro apagado deixa de estar no backup seguinte', async () => {
      const { target } = await svc.create(input());
      const file = write(t.storageDir, 'users/1/a.txt');
      const s1 = await svc.run(target.id);
      fs.rmSync(file);
      await new Promise((r) => setTimeout(r, 5));
      const s2 = await svc.run(target.id);
      expect(s2.id).not.toBe(s1.id);
      expect(await snapshotPaths(target.id, s1.id)).toContain('cloud/users/1/a.txt');
      expect(await snapshotPaths(target.id, s2.id)).not.toContain('cloud/users/1/a.txt');
    });

    it('se um bloco da cache desapareceu do destino, volta a enviar o ficheiro', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo unico para apagar');
      const s1 = await svc.run(target.id);
      const verify = await svc.verify(target.id, 100);
      expect(verify.missing).toBe(0);
      for (const f of fs.readdirSync(path.join(dest, 'data'), {
        recursive: true,
        withFileTypes: true,
      })) {
        if (f.isFile()) fs.rmSync(path.join(f.parentPath, f.name));
      }
      await svc.run(target.id);
      const after = await svc.verify(target.id, 100);
      expect(after.missing).toBe(0);
      expect(s1.id).toBeDefined();
    });

    it('com keep=1 só fica o backup mais recente e os blocos órfãos são apagados', async () => {
      const { target } = await svc.create(input({ keep: 1 }));
      const file = write(t.storageDir, 'users/1/a.txt', 'ficheiro que vai desaparecer');
      await svc.run(target.id);
      fs.rmSync(file);
      await new Promise((r) => setTimeout(r, 5));
      const s2 = await svc.run(target.id);
      expect(svc.snapshots(target.id).map((s) => s.id)).toEqual([s2.id]);
      expect(fs.readdirSync(path.join(dest, 'snapshots'))).toEqual([s2.id]);
    });
  });

  describe('run: erros, start, status e last', () => {
    it('um erro fica guardado em last_error e a promessa rejeita', async () => {
      const { target } = await svc.create(input());
      SpyTarget.failPuts = true;
      write(t.storageDir, 'users/1/a.txt');
      await expect(svc.run(target.id)).rejects.toThrow('disco cheio');
      expect(svc.get(target.id).lastError).toContain('disco cheio');
      expect(svc.status).toBeNull();
    });

    it('depois de um erro, um backup bem-sucedido limpa o last_error', async () => {
      const { target } = await svc.create(input());
      SpyTarget.failPuts = true;
      await svc.run(target.id).catch(() => undefined);
      SpyTarget.failPuts = false;
      await svc.run(target.id);
      expect(svc.get(target.id).lastError).toBeNull();
    });

    it('run de um destino inexistente dá BACKUP_NOT_FOUND', async () => {
      expect(await code(svc.run(99))).toBe('BACKUP_NOT_FOUND');
    });

    it('start devolve o estado do trabalho e depois status volta a null', async () => {
      const { target } = await svc.create(input());
      const job = svc.start(target.id);
      expect(job).toMatchObject({ targetId: target.id, kind: 'backup' });
      expect(svc.status).not.toBeNull();
      await idle();
      expect(svc.status).toBeNull();
    });

    it('last descreve o resultado do último trabalho (ok)', async () => {
      const { target } = await svc.create(input());
      expect(svc.last).toBeNull();
      svc.start(target.id);
      await idle();
      expect(svc.last).toMatchObject({
        targetId: target.id,
        kind: 'backup',
        ok: true,
        error: null,
      });
    });

    it('last descreve o erro do último trabalho (falha)', async () => {
      const { target } = await svc.create(input());
      SpyTarget.failPuts = true;
      svc.start(target.id);
      await idle();
      expect(svc.last).toMatchObject({ ok: false, error: expect.stringContaining('disco cheio') });
    });

    it('start e run com um trabalho a decorrer dão BACKUP_BUSY', async () => {
      const { target } = await svc.create(input());
      svc.start(target.id);
      expect(() => svc.start(target.id)).toThrowError(
        expect.objectContaining({ code: 'BACKUP_BUSY' }),
      );
      expect(await code(svc.run(target.id))).toBe('BACKUP_BUSY');
      expect(() => svc.startRestore(target.id, 'x', 'cloud')).toThrowError(
        expect.objectContaining({ code: 'BACKUP_BUSY' }),
      );
      expect(await code(svc.verify(target.id))).toBe('BACKUP_BUSY');
      await idle();
    });

    it('o estado é uma cópia (alterá-la não afeta o trabalho)', async () => {
      const { target } = await svc.create(input());
      svc.start(target.id);
      const copy = svc.status!;
      copy.filesDone = 12345;
      expect(svc.status!.filesDone).not.toBe(12345);
      await idle();
    });
  });

  describe('tick', () => {
    const at = (h: number, m = 0, day = 10) => new Date(2026, 5, day, h, m);
    const setLastRun = (id: number, date: Date | null) =>
      t.container.db
        .prepare('UPDATE backup_targets SET last_run_at = ? WHERE id = ?')
        .run(date ? date.toISOString() : null, id);

    it('não faz nada antes da hora marcada', async () => {
      await svc.create(input({ scheduleHour: 3 }));
      svc.tick(at(2, 59));
      expect(svc.status).toBeNull();
    });

    it('começa o backup à hora marcada', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      svc.tick(at(3, 0));
      expect(svc.status?.targetId).toBe(target.id);
      await idle();
    });

    it('depois da hora marcada, se ainda não correu hoje, também corre', async () => {
      await svc.create(input({ scheduleHour: 3 }));
      svc.tick(at(15));
      expect(svc.status).not.toBeNull();
      await idle();
    });

    it('só corre uma vez por dia', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      setLastRun(target.id, at(3, 1));
      svc.tick(at(10));
      expect(svc.status).toBeNull();
    });

    it('no dia seguinte volta a correr', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      setLastRun(target.id, at(3, 1, 10));
      svc.tick(at(3, 0, 11));
      expect(svc.status).not.toBeNull();
      await idle();
    });

    it('destinos sem horário (só à mão) nunca correm sozinhos', async () => {
      await svc.create(input({ scheduleHour: null }));
      svc.tick(at(23, 59));
      expect(svc.status).toBeNull();
    });

    it('não corre se o servidor estiver em pausa', async () => {
      const paused = makeService({ paused: () => true });
      await paused.create(input({ scheduleHour: 0 }));
      paused.tick(at(12));
      expect(paused.status).toBeNull();
    });

    it('corre um de cada vez; o outro fica para o tick seguinte', async () => {
      const a = (await svc.create(input({ name: 'A', scheduleHour: 3 }))).target;
      const b = (
        await svc.create(
          input({ name: 'B', scheduleHour: 3, settings: { path: path.join(scratch, 'destino2') } }),
        )
      ).target;
      svc.tick(at(4));
      expect(svc.status?.targetId).toBe(a.id);
      svc.tick(at(4, 1)); // still busy: doesn't start another
      expect(svc.status?.targetId).toBe(a.id);
      await idle();
      svc.tick(at(4, 2));
      expect(svc.status?.targetId).toBe(b.id);
      await idle();
    });
  });

  describe('problems', () => {
    const NOW = Date.parse('2026-06-10T12:00:00Z');
    const hours = (h: number) => new Date(NOW - h * 3_600_000).toISOString();
    const set = (id: number, col: string, value: string | null) =>
      t.container.db.prepare(`UPDATE backup_targets SET ${col} = ? WHERE id = ?`).run(value, id);

    it('sem destinos não há problemas', () => {
      expect(svc.problems(NOW)).toEqual([]);
    });

    it('um backup falhado dá o problema backupFailed', async () => {
      const { target } = await svc.create(input({ name: 'USB' }));
      set(target.id, 'last_error', 'sem espaço');
      expect(svc.problems(NOW)).toEqual([
        {
          key: `backup:${target.id}:failed`,
          severity: 'warning',
          messageKey: 'health.alert.backupFailed',
          params: { name: 'USB' },
        },
      ]);
    });

    it('com falha não acrescenta também o alerta de atrasado', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      set(target.id, 'last_error', 'x');
      set(target.id, 'created_at', hours(500));
      expect(svc.problems(NOW)).toHaveLength(1);
    });

    it('com horário e último sucesso há mais de 48h dá backupStale com os dias', async () => {
      const { target } = await svc.create(input({ name: 'USB', scheduleHour: 3 }));
      set(target.id, 'last_success_at', hours(24 * 3 + 1));
      expect(svc.problems(NOW)).toEqual([
        expect.objectContaining({
          key: `backup:${target.id}:stale`,
          messageKey: 'health.alert.backupStale',
          params: { name: 'USB', days: 3 },
        }),
      ]);
    });

    it('com sucesso há menos de 48h não há problema', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      set(target.id, 'last_success_at', hours(47));
      expect(svc.problems(NOW)).toEqual([]);
    });

    it('sem nenhum sucesso conta desde a criação do destino', async () => {
      const { target } = await svc.create(input({ scheduleHour: 3 }));
      set(target.id, 'created_at', hours(60));
      expect(svc.problems(NOW)).toHaveLength(1);
      set(target.id, 'created_at', hours(10));
      expect(svc.problems(NOW)).toEqual([]);
    });

    it('sem horário (só à mão) nunca fica atrasado', async () => {
      const { target } = await svc.create(input({ scheduleHour: null }));
      set(target.id, 'last_success_at', hours(24 * 100));
      expect(svc.problems(NOW)).toEqual([]);
    });
  });

  describe('browse', () => {
    it('mostra os níveis: topo, pastas e ficheiros (pastas primeiro)', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/b.txt', '12');
      write(t.storageDir, 'users/1/a.txt', '123');
      write(t.storageDir, 'users/1/pasta/c.txt', '1234');
      const snap = await svc.run(target.id);
      const top = await svc.browse(target.id, snap.id, '');
      expect(top.map((i) => i.name)).toEqual(['cloud', 'database']);
      const user = await svc.browse(target.id, snap.id, 'cloud/users/1');
      expect(user.map((i) => [i.name, i.folder, i.size])).toEqual([
        ['pasta', true, 4],
        ['a.txt', false, 3],
        ['b.txt', false, 2],
      ]);
      expect(user[0]!.path).toBe('cloud/users/1/pasta');
    });

    it('aceita barras no início e no fim do caminho', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt');
      const snap = await svc.run(target.id);
      const items = await svc.browse(target.id, snap.id, '/cloud/users/1/');
      expect(items.map((i) => i.name)).toEqual(['a.txt']);
    });

    it('no topo de external usa o nome da pasta do disco em vez do id', async () => {
      const ext = t.container.externalFoldersService.create('Filmes', extDir, 'none');
      write(extDir, 'f.mkv');
      const { target } = await svc.create(input());
      const snap = await svc.run(target.id);
      const items = await svc.browse(target.id, snap.id, 'external');
      expect(items).toEqual([
        expect.objectContaining({ name: 'Filmes', path: `external/${ext.id}`, folder: true }),
      ]);
    });

    it('um caminho que não existe devolve lista vazia', async () => {
      const { target } = await svc.create(input());
      const snap = await svc.run(target.id);
      expect(await svc.browse(target.id, snap.id, 'cloud/nada')).toEqual([]);
    });

    it('um backup inexistente dá BACKUP_SNAPSHOT_NOT_FOUND', async () => {
      const { target } = await svc.create(input());
      expect(await code(svc.browse(target.id, '2020-01-01T00-00-00-000Z', ''))).toBe(
        'BACKUP_SNAPSHOT_NOT_FOUND',
      );
    });
  });

  describe('restore', () => {
    let snapId: string;
    let target: { id: number };
    const userFile = (rel: string) => path.join(t.storageDir, 'users', '1', rel);

    beforeEach(async () => {
      target = (await svc.create(input())).target;
      write(t.storageDir, 'users/1/a.txt', 'original');
      write(t.storageDir, 'users/1/pasta/b.txt', 'bê');
      fs.mkdirSync(userFile('pasta/vazia'));
      snapId = (await svc.run(target.id)).id;
    });

    it('repõe os ficheiros em falta (e as pastas vazias)', async () => {
      fs.rmSync(path.join(t.storageDir, 'users', '1'), { recursive: true });
      const res = await svc.restore(target.id, snapId, 'cloud/users/1');
      expect(fs.readFileSync(userFile('a.txt'), 'utf8')).toBe('original');
      expect(fs.readFileSync(userFile('pasta/b.txt'), 'utf8')).toBe('bê');
      expect(fs.statSync(userFile('pasta/vazia')).isDirectory()).toBe(true);
      expect(res).toMatchObject({ restored: 2, unchanged: 0, renamed: 0, skipped: 0 });
    });

    it('um ficheiro igual fica como está', async () => {
      const res = await svc.restore(target.id, snapId, 'cloud/users/1');
      expect(res).toMatchObject({ restored: 0, unchanged: 2, renamed: 0 });
    });

    it('um ficheiro diferente não é tocado: o do backup fica ao lado com "(restaurado AAAA-MM-DD)"', async () => {
      fs.writeFileSync(userFile('a.txt'), 'alterado depois do backup');
      const date = (await svc.snapshots(target.id))[0]!.createdAt.slice(0, 10);
      const res = await svc.restore(target.id, snapId, 'cloud/users/1/a.txt');
      expect(res.renamed).toBe(1);
      expect(fs.readFileSync(userFile('a.txt'), 'utf8')).toBe('alterado depois do backup');
      expect(fs.readFileSync(userFile(`a (restaurado ${date}).txt`), 'utf8')).toBe('original');
    });

    it('ficheiros sem extensão também ficam com o sufixo no fim', async () => {
      write(t.storageDir, 'users/1/LEIAME', 'sem ext');
      const s2 = (await svc.run(target.id)).id;
      fs.writeFileSync(userFile('LEIAME'), 'outro');
      const date = (await svc.snapshots(target.id))[0]!.createdAt.slice(0, 10);
      await svc.restore(target.id, s2, 'cloud/users/1/LEIAME');
      expect(fs.readFileSync(userFile(`LEIAME (restaurado ${date})`), 'utf8')).toBe('sem ext');
    });

    it('restaurar um só ficheiro não mexe nos outros', async () => {
      fs.rmSync(userFile('a.txt'));
      fs.rmSync(userFile('pasta/b.txt'));
      const res = await svc.restore(target.id, snapId, 'cloud/users/1/a.txt');
      expect(res.restored).toBe(1);
      expect(fs.existsSync(userFile('pasta/b.txt'))).toBe(false);
    });

    it('um nome que é só prefixo de outro não apanha o outro (a.txt vs a.txt.bak)', async () => {
      write(t.storageDir, 'users/1/a.txt.bak', 'bak');
      const s2 = (await svc.run(target.id)).id;
      fs.rmSync(userFile('a.txt.bak'));
      fs.rmSync(userFile('a.txt'));
      await svc.restore(target.id, s2, 'cloud/users/1/a.txt');
      expect(fs.existsSync(userFile('a.txt'))).toBe(true);
      expect(fs.existsSync(userFile('a.txt.bak'))).toBe(false);
    });

    it('a base de dados é ignorada (skipped) e o ficheiro real não é tocado', async () => {
      const res = await svc.restore(target.id, snapId, 'database');
      expect(res).toMatchObject({ restored: 0, unchanged: 0, renamed: 0, skipped: 1 });
      expect(fs.existsSync(path.join(t.storageDir, 'database'))).toBe(false);
    });

    it('chama onRestored depois de restaurar', async () => {
      const onRestored = vi.fn();
      const own = makeService({ onRestored });
      await own.restore(target.id, snapId, 'cloud/users/1');
      expect(onRestored).toHaveBeenCalledTimes(1);
    });

    it('restaura uma pasta de disco externo para a pasta original', async () => {
      const ext = t.container.externalFoldersService.create('Filmes', extDir, 'none');
      write(extDir, 'x/filme.mkv', 'video');
      const s2 = (await svc.run(target.id)).id;
      fs.rmSync(path.join(extDir, 'x'), { recursive: true });
      await svc.restore(target.id, s2, `external/${ext.id}/x`);
      expect(fs.readFileSync(path.join(extDir, 'x', 'filme.mkv'), 'utf8')).toBe('video');
    });

    it('uma pasta de disco que já não está ligada fica como skipped', async () => {
      const ext = t.container.externalFoldersService.create('Filmes', extDir, 'none');
      write(extDir, 'filme.mkv', 'video');
      const s2 = (await svc.run(target.id)).id;
      t.container.externalFoldersService.remove(ext.id);
      const res = await svc.restore(target.id, s2, `external/${ext.id}`);
      expect(res.skipped).toBe(1);
    });

    it('um caminho que não está no backup dá BACKUP_SNAPSHOT_NOT_FOUND e liberta o trabalho', async () => {
      expect(await code(svc.restore(target.id, snapId, 'cloud/nada'))).toBe(
        'BACKUP_SNAPSHOT_NOT_FOUND',
      );
      expect(svc.status).toBeNull();
    });

    it('um backup que não existe dá BACKUP_SNAPSHOT_NOT_FOUND', async () => {
      expect(await code(svc.restore(target.id, '2020-01-01T00-00-00-000Z', 'cloud'))).toBe(
        'BACKUP_SNAPSHOT_NOT_FOUND',
      );
    });

    it('startRestore corre em segundo plano e last traz os contadores', async () => {
      fs.rmSync(userFile('a.txt'));
      svc.startRestore(target.id, snapId, 'cloud/users/1/a.txt');
      await idle();
      expect(svc.last).toMatchObject({
        kind: 'restore',
        ok: true,
        restore: { restored: 1, unchanged: 0, renamed: 0, skipped: 0 },
      });
      expect(fs.existsSync(userFile('a.txt'))).toBe(true);
    });

    it('startRestore com um erro regista-o em last', async () => {
      svc.startRestore(target.id, snapId, 'cloud/nada');
      await idle();
      expect(svc.last).toMatchObject({ kind: 'restore', ok: false });
      expect(svc.last?.error).toBeTruthy();
    });
  });

  describe('verify', () => {
    const dataFiles = () =>
      fs
        .readdirSync(path.join(dest, 'data'), { recursive: true, withFileTypes: true })
        .filter((f) => f.isFile())
        .map((f) => path.join(f.parentPath, f.name));

    it('um backup intacto está ok', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo');
      const snap = await svc.run(target.id);
      const res = await svc.verify(target.id);
      expect(res).toMatchObject({ snapshot: snap.id, missing: 0, damaged: 0 });
      expect(res.chunks).toBeGreaterThan(0);
      expect(res.checked).toBeGreaterThan(0);
    });

    it('um bloco apagado conta como missing', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo');
      await svc.run(target.id);
      fs.rmSync(dataFiles()[0]!);
      const res = await svc.verify(target.id, 100);
      expect(res.missing).toBe(1);
      expect(res.damaged).toBe(0);
    });

    it('um bloco com bytes estragados conta como damaged', async () => {
      const { target } = await svc.create(input());
      write(t.storageDir, 'users/1/a.txt', 'conteudo');
      await svc.run(target.id);
      const file = dataFiles()[0]!;
      const bytes = fs.readFileSync(file);
      bytes[bytes.length - 20] = bytes[bytes.length - 20]! ^ 0xff;
      fs.writeFileSync(file, bytes);
      const res = await svc.verify(target.id, 100);
      expect(res.damaged).toBe(1);
      expect(res.missing).toBe(0);
    });

    it('sem nenhum backup feito dá BACKUP_SNAPSHOT_NOT_FOUND', async () => {
      const { target } = await svc.create(input());
      expect(await code(svc.verify(target.id))).toBe('BACKUP_SNAPSHOT_NOT_FOUND');
    });

    it('a amostra não passa do limite pedido', async () => {
      const { target } = await svc.create(input());
      for (let i = 0; i < 6; i++) write(t.storageDir, `users/1/f${i}.txt`, `conteudo ${i}`);
      await svc.run(target.id);
      const res = await svc.verify(target.id, 2);
      expect(res.checked).toBe(2);
      expect(res.chunks).toBeGreaterThanOrEqual(6);
    });
  });

  describe('segredos ilegíveis', () => {
    it('um servidor com outro jwtSecret dá BACKUP_SECRETS_UNREADABLE', async () => {
      const { target } = await svc.create(input());
      const other = makeService({ serverSecret: 'outro-segredo-completamente-diferente-32' });
      expect(await code(other.run(target.id))).toBe('BACKUP_SECRETS_UNREADABLE');
      expect(await code(other.browse(target.id, 'x', ''))).toBe('BACKUP_SECRETS_UNREADABLE');
      expect(await code(other.verify(target.id))).toBe('BACKUP_SECRETS_UNREADABLE');
      expect(other.status).toBeNull();
    });

    it('o destino pode ser removido e juntado outra vez com a mesma password', async () => {
      const { target } = await svc.create(input());
      const other = makeService({ serverSecret: 'outro-segredo-completamente-diferente-32' });
      other.remove(target.id);
      const again = await other.create(input());
      expect(again.existing).toBe(true);
      await other.run(again.target.id);
    });
  });

  describe('saúde dos discos', () => {
    it('um backup falhado aparece como alerta na Saúde dos discos', async () => {
      const admin = await t.createUser('admin', 'admin');
      const { target } = await svc.create(input({ name: 'USB' }));
      SpyTarget.failPuts = true;
      await svc.run(target.id).catch(() => undefined);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/admin/health/check`,
        headers: { ...admin.auth, 'accept-language': 'en' },
      });
      expect(res.statusCode).toBe(200);
      const active = res.json().alerts.active as { key: string; message: string }[];
      expect(active).toEqual([
        expect.objectContaining({
          key: `backup:${target.id}:failed`,
          message: 'The last backup to USB failed',
        }),
      ]);
    });

    it('sem problemas de backup não há alertas', async () => {
      const admin = await t.createUser('admin', 'admin');
      await svc.create(input());
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/admin/health/check`,
        headers: admin.auth,
      });
      expect(res.json().alerts.active).toEqual([]);
    });
  });
});
