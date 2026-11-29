import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const BASE = `${API}/admin/backup`;
const PASSWORD = 'password-do-backup';

describe('backup do servidor (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let scratch: string;
  let dest: string;

  const req = (
    who: TestUser | null,
    method: 'GET' | 'POST' | 'PATCH' | 'DELETE',
    url: string,
    payload?: object,
    headers: Record<string, string> = {},
  ) =>
    t.app.inject({
      method,
      url: `${BASE}${url}`,
      headers: { ...who?.auth, ...headers },
      ...(payload ? { payload } : {}),
    });
  const body = (over: Record<string, unknown> = {}) => ({
    name: 'Disco USB',
    kind: 'folder',
    settings: { path: dest },
    password: PASSWORD,
    ...over,
  });
  const create = async (over: Record<string, unknown> = {}) => {
    const res = await req(admin, 'POST', '/targets', body(over));
    expect(res.statusCode).toBe(201);
    return res.json().target as { id: number };
  };
  const idle = async () => {
    for (let i = 0; i < 500 && t.container.backupService.status; i++) {
      await new Promise((r) => setTimeout(r, 10));
    }
    await new Promise((r) => setTimeout(r, 10));
  };
  const write = (rel: string, content = 'x') => {
    const full = path.join(t.storageDir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
    scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-bkr-'));
    dest = path.join(scratch, 'destino');
  });
  afterEach(async () => {
    await idle();
    await t.close();
    fs.rmSync(scratch, { recursive: true, force: true });
  });

  describe('permissões', () => {
    const routes: ['GET' | 'POST' | 'PATCH' | 'DELETE', string][] = [
      ['GET', '/targets'],
      ['GET', '/status'],
      ['POST', '/targets'],
      ['PATCH', '/targets/1'],
      ['DELETE', '/targets/1'],
      ['POST', '/targets/1/run'],
      ['POST', '/targets/1/verify'],
      ['GET', '/targets/1/snapshots'],
      ['GET', '/targets/1/snapshots/2026-01-01T00-00-00-000Z/browse'],
      ['POST', '/targets/1/snapshots/2026-01-01T00-00-00-000Z/restore'],
    ];

    it.each(routes)('sem sessão, %s %s devolve 401', async (method, url) => {
      expect((await req(null, method, url, {})).statusCode).toBe(401);
    });

    it.each(routes)('um utilizador normal recebe 403 em %s %s', async (method, url) => {
      expect((await req(ana, method, url, {})).statusCode).toBe(403);
    });
  });

  describe('POST /targets', () => {
    it('cria um destino de pasta e devolve 201 com existing: false', async () => {
      const res = await req(admin, 'POST', '/targets', body());
      expect(res.statusCode).toBe(201);
      expect(res.json()).toMatchObject({
        existing: false,
        target: {
          name: 'Disco USB',
          kind: 'folder',
          settings: { path: dest },
          scheduleHour: 3,
          keep: 30,
          snapshots: 0,
        },
      });
      expect(fs.existsSync(path.join(dest, 'config'))).toBe(true);
    });

    it('a resposta não leva nenhum segredo', async () => {
      const res = await req(admin, 'POST', '/targets', body());
      expect(res.body).not.toContain(PASSWORD);
      expect(res.body).not.toContain('secrets');
    });

    it('aparece depois em GET /targets', async () => {
      await create();
      const res = await req(admin, 'GET', '/targets');
      expect(res.statusCode).toBe(200);
      expect(res.json().targets).toHaveLength(1);
    });

    it('guarda o horário e quantos backups manter', async () => {
      const res = await req(admin, 'POST', '/targets', body({ scheduleHour: 22, keep: 5 }));
      expect(res.json().target).toMatchObject({ scheduleHour: 22, keep: 5 });
    });

    it('aceita scheduleHour null (só à mão)', async () => {
      const res = await req(admin, 'POST', '/targets', body({ scheduleHour: null }));
      expect(res.json().target.scheduleHour).toBeNull();
    });

    it('com um backup existente no destino devolve existing: true', async () => {
      const first = await create();
      await req(admin, 'DELETE', `/targets/${first.id}`);
      const res = await req(admin, 'POST', '/targets', body({ name: 'Outra vez' }));
      expect(res.statusCode).toBe(201);
      expect(res.json().existing).toBe(true);
    });

    it('password errada num backup existente dá 400 BACKUP_WRONG_PASSWORD', async () => {
      await create();
      const res = await req(admin, 'POST', '/targets', body({ password: 'outra-password-1' }));
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('BACKUP_WRONG_PASSWORD');
    });

    it('uma pasta dentro do armazenamento dá 400 BACKUP_INSIDE_STORAGE', async () => {
      const res = await req(
        admin,
        'POST',
        '/targets',
        body({ settings: { path: path.join(t.storageDir, 'bk') } }),
      );
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('BACKUP_INSIDE_STORAGE');
    });

    it('uma pasta relativa dá 502 BACKUP_TARGET_FAILED', async () => {
      const res = await req(admin, 'POST', '/targets', body({ settings: { path: 'relativo' } }));
      expect(res.statusCode).toBe(502);
      expect(res.json().error.code).toBe('BACKUP_TARGET_FAILED');
    });

    it('password com menos de 10 caracteres dá 400', async () => {
      const res = await req(admin, 'POST', '/targets', body({ password: '123456789' }));
      expect(res.statusCode).toBe(400);
    });

    it('password com exatamente 10 caracteres é aceite', async () => {
      const res = await req(admin, 'POST', '/targets', body({ password: '1234567890' }));
      expect(res.statusCode).toBe(201);
    });

    it('kind inválido dá 400', async () => {
      const res = await req(admin, 'POST', '/targets', body({ kind: 'ftp' }));
      expect(res.statusCode).toBe(400);
    });

    it.each([
      ['name', ''],
      ['scheduleHour', 24],
      ['scheduleHour', -1],
      ['keep', 0],
      ['keep', 1001],
    ])('%s = %j inválido dá 400', async (field, value) => {
      const res = await req(admin, 'POST', '/targets', body({ [field]: value }));
      expect(res.statusCode).toBe(400);
    });

    it('campos desconhecidos são ignorados (o Fastify retira-os)', async () => {
      const res = await req(admin, 'POST', '/targets', body({ extra: 1 }));
      expect(res.statusCode).toBe(201);
      expect(res.json().target.extra).toBeUndefined();
    });

    it('sem password dá 400', async () => {
      const { password: _omit, ...rest } = body();
      void _omit;
      expect((await req(admin, 'POST', '/targets', rest)).statusCode).toBe(400);
    });

    it('pasta sem path dá 400 com o campo settings.path em falta', async () => {
      const res = await req(admin, 'POST', '/targets', body({ settings: {} }));
      expect(res.statusCode).toBe(400);
      expect(JSON.stringify(res.json())).toContain('settings.path');
    });

    it('s3 sem bucket dá 400 com settings.bucket em falta', async () => {
      const res = await req(
        admin,
        'POST',
        '/targets',
        body({ kind: 's3', settings: { region: 'eu' } }),
      );
      expect(res.statusCode).toBe(400);
      expect(JSON.stringify(res.json())).toContain('settings.bucket');
    });

    it.each(['host', 'username'])('sftp sem %s dá 400', async (missing) => {
      const settings: Record<string, string> = { host: 'h', username: 'u' };
      delete settings[missing];
      const res = await req(admin, 'POST', '/targets', body({ kind: 'sftp', settings }));
      expect(res.statusCode).toBe(400);
      expect(JSON.stringify(res.json())).toContain(`settings.${missing}`);
    });

    it('a mensagem de campo em falta respeita o Accept-Language', async () => {
      const res = await req(admin, 'POST', '/targets', body({ settings: {} }), {
        'accept-language': 'en',
      });
      expect(JSON.stringify(res.json())).toContain('Required');
    });

    it('s3 válido sem rede falha com 502 em vez de rebentar', async () => {
      const res = await req(
        admin,
        'POST',
        '/targets',
        body({
          kind: 's3',
          settings: { endpoint: 'http://127.0.0.1:1', region: 'eu', bucket: 'b' },
          secrets: { accessKeyId: 'a', secretAccessKey: 's' },
        }),
      );
      expect(res.statusCode).toBe(502);
      expect(res.json().error.code).toBe('BACKUP_TARGET_FAILED');
    }, 30_000);

    it('erros vêm na língua pedida (Accept-Language)', async () => {
      const pt = await req(admin, 'POST', '/targets', body({ settings: { path: 'relativo' } }));
      const en = await req(admin, 'POST', '/targets', body({ settings: { path: 'relativo' } }), {
        'accept-language': 'en-GB,en;q=0.9',
      });
      expect(pt.json().error.message).toContain('Não foi possível usar o destino');
      expect(en.json().error.message).toContain("Couldn't use the backup destination");
    });
  });

  describe('PATCH e DELETE /targets/:id', () => {
    it('muda nome, horário e keep', async () => {
      const { id } = await create();
      const res = await req(admin, 'PATCH', `/targets/${id}`, {
        name: '  Novo  ',
        scheduleHour: null,
        keep: 4,
      });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ name: 'Novo', scheduleHour: null, keep: 4 });
    });

    it('com corpo vazio não muda nada', async () => {
      const { id } = await create();
      const res = await req(admin, 'PATCH', `/targets/${id}`, {});
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ name: 'Disco USB', scheduleHour: 3 });
    });

    it('valores inválidos dão 400', async () => {
      const { id } = await create();
      expect((await req(admin, 'PATCH', `/targets/${id}`, { scheduleHour: 30 })).statusCode).toBe(
        400,
      );
      expect((await req(admin, 'PATCH', `/targets/${id}`, { keep: 0 })).statusCode).toBe(400);
      expect((await req(admin, 'PATCH', `/targets/${id}`, { name: '' })).statusCode).toBe(400);
    });

    it('um destino inexistente dá 404 BACKUP_NOT_FOUND', async () => {
      const res = await req(admin, 'PATCH', '/targets/99', { name: 'x' });
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('BACKUP_NOT_FOUND');
    });

    it('um id inválido dá 400', async () => {
      expect((await req(admin, 'PATCH', '/targets/abc', { name: 'x' })).statusCode).toBe(400);
      expect((await req(admin, 'DELETE', '/targets/0')).statusCode).toBe(400);
    });

    it('DELETE devolve 204 e o destino desaparece', async () => {
      const { id } = await create();
      const res = await req(admin, 'DELETE', `/targets/${id}`);
      expect(res.statusCode).toBe(204);
      expect(res.body).toBe('');
      expect((await req(admin, 'GET', '/targets')).json().targets).toEqual([]);
    });

    it('DELETE de um destino inexistente dá 404', async () => {
      expect((await req(admin, 'DELETE', '/targets/99')).statusCode).toBe(404);
    });
  });

  describe('run e status', () => {
    it('POST run devolve 202 com o estado do trabalho', async () => {
      const { id } = await create();
      const res = await req(admin, 'POST', `/targets/${id}/run`);
      expect(res.statusCode).toBe(202);
      expect(res.json()).toMatchObject({ targetId: id, kind: 'backup' });
      await idle();
    });

    it('um segundo run enquanto decorre dá 409 BACKUP_BUSY', async () => {
      const { id } = await create();
      await req(admin, 'POST', `/targets/${id}/run`);
      const res = await req(admin, 'POST', `/targets/${id}/run`);
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('BACKUP_BUSY');
      await idle();
    });

    it('run de um destino inexistente dá 404', async () => {
      expect((await req(admin, 'POST', '/targets/99/run')).statusCode).toBe(404);
    });

    it('status mostra o trabalho a decorrer e depois o último resultado', async () => {
      const { id } = await create();
      expect((await req(admin, 'GET', '/status')).json()).toEqual({ job: null, last: null });
      await req(admin, 'POST', `/targets/${id}/run`);
      expect((await req(admin, 'GET', '/status')).json().job).toMatchObject({ targetId: id });
      await idle();
      const done = (await req(admin, 'GET', '/status')).json();
      expect(done.job).toBeNull();
      expect(done.last).toMatchObject({ targetId: id, kind: 'backup', ok: true, error: null });
    });
  });

  describe('snapshots, browse, restore e verify', () => {
    let id: number;
    let snap: string;

    beforeEach(async () => {
      id = (await create()).id;
      write('users/1/a.txt', 'original');
      write('users/1/pasta/b.txt', 'bê');
      snap = (await t.container.backupService.run(id)).id;
    });

    it('GET snapshots lista os backups (do mais recente para o mais antigo)', async () => {
      const second = (await t.container.backupService.run(id)).id;
      const res = await req(admin, 'GET', `/targets/${id}/snapshots`);
      expect(res.statusCode).toBe(200);
      const list = res.json().snapshots as { id: string; files: number; bytes: number }[];
      expect(list.map((s) => s.id)).toEqual([second, snap]);
      expect(list[0]!.files).toBeGreaterThan(0);
    });

    it('GET snapshots de um destino inexistente dá 404', async () => {
      expect((await req(admin, 'GET', '/targets/99/snapshots')).statusCode).toBe(404);
    });

    it('browse sem path mostra o topo', async () => {
      const res = await req(admin, 'GET', `/targets/${id}/snapshots/${snap}/browse`);
      expect(res.statusCode).toBe(200);
      expect(res.json().items.map((i: { name: string }) => i.name)).toEqual(['cloud', 'database']);
    });

    it('browse com path mostra o conteúdo da pasta', async () => {
      const res = await req(
        admin,
        'GET',
        `/targets/${id}/snapshots/${snap}/browse?path=${encodeURIComponent('cloud/users/1')}`,
      );
      expect(res.json().items).toEqual([
        { name: 'pasta', path: 'cloud/users/1/pasta', folder: true, size: 3 },
        { name: 'a.txt', path: 'cloud/users/1/a.txt', folder: false, size: 8 },
      ]);
    });

    it('browse com um nome de backup inválido dá 400', async () => {
      const res = await req(
        admin,
        'GET',
        `/targets/${id}/snapshots/${encodeURIComponent('../x')}/browse`,
      );
      expect(res.statusCode).toBe(400);
    });

    it('browse de um backup que não existe dá 404 BACKUP_SNAPSHOT_NOT_FOUND', async () => {
      const res = await req(
        admin,
        'GET',
        `/targets/${id}/snapshots/2020-01-01T00-00-00-000Z/browse`,
      );
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('BACKUP_SNAPSHOT_NOT_FOUND');
    });

    it('restore devolve 202 e repõe o ficheiro em segundo plano', async () => {
      fs.rmSync(path.join(t.storageDir, 'users/1/a.txt'));
      const res = await req(admin, 'POST', `/targets/${id}/snapshots/${snap}/restore`, {
        path: 'cloud/users/1/a.txt',
      });
      expect(res.statusCode).toBe(202);
      await idle();
      expect(fs.readFileSync(path.join(t.storageDir, 'users/1/a.txt'), 'utf8')).toBe('original');
      const status = (await req(admin, 'GET', '/status')).json();
      expect(status.last).toMatchObject({ kind: 'restore', ok: true, restore: { restored: 1 } });
    });

    it('restore sem path ou com path vazio dá 400', async () => {
      const url = `/targets/${id}/snapshots/${snap}/restore`;
      expect((await req(admin, 'POST', url, {})).statusCode).toBe(400);
      expect((await req(admin, 'POST', url, { path: '' })).statusCode).toBe(400);
    });

    it('restore durante outro trabalho dá 409', async () => {
      await req(admin, 'POST', `/targets/${id}/run`);
      const res = await req(admin, 'POST', `/targets/${id}/snapshots/${snap}/restore`, {
        path: 'cloud',
      });
      expect(res.statusCode).toBe(409);
      await idle();
    });

    it('verify devolve o resultado da verificação', async () => {
      const res = await req(admin, 'POST', `/targets/${id}/verify`);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ snapshot: snap, missing: 0, damaged: 0 });
      expect(res.json().checked).toBeGreaterThan(0);
    });

    it('verify de um destino inexistente dá 404', async () => {
      expect((await req(admin, 'POST', '/targets/99/verify')).statusCode).toBe(404);
    });

    it('verify sem backups feitos dá 404 BACKUP_SNAPSHOT_NOT_FOUND', async () => {
      const other = await create({ settings: { path: path.join(scratch, 'vazio') }, name: 'B' });
      const res = await req(admin, 'POST', `/targets/${other.id}/verify`);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('BACKUP_SNAPSHOT_NOT_FOUND');
    });
  });
});
