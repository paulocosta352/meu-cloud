import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Runner } from '../../src/modules/disks/disks.inventory.ts';
import {
  API,
  createTestApp,
  DEFAULT_PASSWORD,
  type TestContext,
  type TestUser,
} from '../helpers/test-app.ts';

// SEGURANÇA: o runner é sempre falso. Nada aqui toca em discos verdadeiros.

const BASE = `${API}/admin/disks`;
const GB = 1_000_000_000;

const LSBLK = JSON.stringify({
  blockdevices: [
    {
      name: 'sda',
      path: '/dev/sda',
      size: 500 * GB,
      type: 'disk',
      model: 'Sistema',
      serial: 'S0',
      tran: 'sata',
      rota: false,
      children: [{ name: 'sda1', size: GB, type: 'part', mountpoint: '/' }],
    },
    ...['sdb', 'sdc'].map((name) => ({
      name,
      path: `/dev/${name}`,
      size: 2000 * GB,
      type: 'disk',
      model: `Disco ${name}`,
      serial: `S-${name}`,
      tran: 'sata',
      rota: true,
    })),
  ],
});

class Recorder {
  readonly calls: { cmd: string; args: string[] }[] = [];
  readonly runner: Runner = async (cmd, args) => {
    this.calls.push({ cmd, args });
    if (cmd === 'lsblk') return { stdout: LSBLK, stderr: '' };
    if (cmd === 'zpool' && args[0] === 'version') return { stdout: 'zfs', stderr: '' };
    if (cmd === 'zpool' && args[0] === 'create') return { stdout: 'criado', stderr: '' };
    if (cmd === 'zpool' && args[0] === 'list') return { stdout: 'tank\t10\tONLINE\n', stderr: '' };
    if (cmd === 'zfs') return { stdout: '/srv/tank\n', stderr: '' };
    throw Object.assign(new Error(`${cmd}: não preparado`), { code: 'ENOENT' });
  };
  creates() {
    return this.calls.filter((c) => c.cmd === 'zpool' && c.args[0] === 'create');
  }
}

describe('discos e redundância (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let rec: Recorder;

  async function start(privileged = true) {
    rec = new Recorder();
    t = await createTestApp(
      {},
      { disks: { runner: rec.runner, platform: 'linux', privileged: async () => privileged } },
    );
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  }

  afterEach(async () => {
    await t.close();
  });

  const req = (who: TestUser | null, method: 'GET' | 'POST', url: string, payload?: object) =>
    t.app.inject({
      method,
      url: `${BASE}${url}`,
      headers: { ...who?.auth },
      ...(payload ? { payload } : {}),
    });

  const planBody = { diskIds: ['/dev/sdb', '/dev/sdc'], layout: 'mirror', name: 'tank' };

  async function makePlan() {
    const res = await req(admin, 'POST', '/plan', planBody);
    expect(res.statusCode).toBe(200);
    return res.json() as { planId: string };
  }

  async function settled() {
    for (let i = 0; i < 500; i++) {
      const { job } = (await req(admin, 'GET', '/job')).json();
      if (job && job.state !== 'running') return job;
      await new Promise((r) => setTimeout(r, 5));
    }
    throw new Error('o trabalho nunca acabou');
  }

  describe('permissões', () => {
    beforeEach(() => start());

    const routes = [
      ['GET', ''],
      ['GET', '/job'],
      ['POST', '/plan'],
      ['POST', '/create'],
      ['POST', '/job/dismiss'],
      ['POST', '/job/use'],
    ] as const;

    it.each(routes)('%s %s sem sessão dá 401', async (method, url) => {
      expect((await req(null, method, url)).statusCode).toBe(401);
    });

    it.each(routes)('%s %s com utilizador normal dá 403', async (method, url) => {
      const res = await req(ana, method, url, method === 'POST' ? planBody : undefined);
      expect(res.statusCode).toBe(403);
    });

    it('um utilizador normal nunca faz correr um comando', async () => {
      const callsBefore = rec.calls.length;
      for (const [method, url] of routes) {
        await req(ana, method, url, method === 'POST' ? planBody : undefined);
      }
      expect(rec.calls.length).toBe(callsBefore);
    });
  });

  describe('GET /', () => {
    it('devolve a visão geral com discos e conjuntos', async () => {
      await start();
      const res = await req(admin, 'GET', '');
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body).toMatchObject({ platform: 'linux', privileged: true, missingTool: null });
      expect(
        body.disks.map((d: { id: string; blocked: string | null }) => [d.id, d.blocked]),
      ).toEqual([
        ['/dev/sda', 'system'],
        ['/dev/sdb', null],
        ['/dev/sdc', null],
      ]);
      expect(body.pools).toEqual([
        { name: 'tank', health: 'ONLINE', sizeBytes: 10, mount: '/srv/tank' },
      ]);
    });

    it('com o servidor sem privilégios diz privileged=false', async () => {
      await start(false);
      expect((await req(admin, 'GET', '')).json().privileged).toBe(false);
    });
  });

  describe('POST /plan', () => {
    beforeEach(() => start());

    it('devolve o plano sem apagar nada', async () => {
      const res = await req(admin, 'POST', '/plan', planBody);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({
        name: 'tank',
        layout: 'mirror',
        usableBytes: 2000 * GB,
        tolerates: 1,
        mount: '/srv/tank',
      });
      expect(res.json().commands).toHaveLength(1);
      expect(rec.creates()).toEqual([]);
    });

    it.each([
      ['layout inválido', { ...planBody, layout: 'raid0' }],
      ['lista de discos vazia', { ...planBody, diskIds: [] }],
      ['falta o nome', { diskIds: ['/dev/sdb'], layout: 'single' }],
      ['nome vazio', { ...planBody, name: '' }],
      ['id de disco vazio', { ...planBody, diskIds: [''] }],
    ])('rejeita o corpo com %s (400)', async (_nome, body) => {
      const res = await req(admin, 'POST', '/plan', body);
      expect(res.statusCode).toBe(400);
    });

    it('nome inválido dá 400 DISKS_INVALID_NAME', async () => {
      const res = await req(admin, 'POST', '/plan', { ...planBody, name: 'Tank' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_INVALID_NAME');
    });

    it('tipo impossível para o número de discos dá 400', async () => {
      const res = await req(admin, 'POST', '/plan', { ...planBody, layout: 'parity' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_INVALID_CHOICE');
    });

    it('disco do sistema dá 409 DISKS_NOT_ALLOWED', async () => {
      const res = await req(admin, 'POST', '/plan', {
        diskIds: ['/dev/sda'],
        layout: 'single',
        name: 'tank',
        wipe: ['/dev/sda'],
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_NOT_ALLOWED');
    });

    it('disco desconhecido dá 409 DISKS_CHANGED', async () => {
      const res = await req(admin, 'POST', '/plan', {
        diskIds: ['/dev/sdz'],
        layout: 'single',
        name: 'tank',
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_CHANGED');
    });
  });

  describe('POST /create', () => {
    beforeEach(() => start());

    const body = (planId: string, over: object = {}) => ({
      planId,
      confirmName: 'tank',
      password: DEFAULT_PASSWORD,
      ...over,
    });

    it('cria o conjunto: 202 e o trabalho acaba bem', async () => {
      const { planId } = await makePlan();
      const res = await req(admin, 'POST', '/create', body(planId));
      expect(res.statusCode).toBe(202);
      expect(res.json()).toMatchObject({ state: 'running', name: 'tank' });
      const job = await settled();
      expect(job).toMatchObject({ state: 'done', mount: '/srv/tank', error: null });
      expect(job.log).toHaveLength(1);
      expect(rec.creates()).toHaveLength(1);
    });

    it.each([
      ['planId com formato errado', { planId: 'abc' }],
      ['planId com maiúsculas', { planId: 'A'.repeat(32) }],
      ['falta a password', { password: undefined }],
    ])('rejeita %s (400) sem correr nada', async (_nome, over) => {
      const { planId } = await makePlan();
      const res = await req(admin, 'POST', '/create', body(planId, over));
      expect(res.statusCode).toBe(400);
      expect(rec.creates()).toEqual([]);
    });

    it('password errada dá 400 DISKS_WRONG_PASSWORD', async () => {
      const { planId } = await makePlan();
      const res = await req(admin, 'POST', '/create', body(planId, { password: 'errada-errada' }));
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_WRONG_PASSWORD');
      expect(rec.creates()).toEqual([]);
    });

    it('nome de confirmação errado dá 400 DISKS_CONFIRM_MISMATCH', async () => {
      const { planId } = await makePlan();
      const res = await req(admin, 'POST', '/create', body(planId, { confirmName: 'outro' }));
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_CONFIRM_MISMATCH');
    });

    it('plano desconhecido dá 409 DISKS_PLAN_EXPIRED', async () => {
      const res = await req(admin, 'POST', '/create', body('0'.repeat(32)));
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_PLAN_EXPIRED');
    });

    it('um plano só serve uma vez', async () => {
      const { planId } = await makePlan();
      await req(admin, 'POST', '/create', body(planId));
      await settled();
      const again = await req(admin, 'POST', '/create', body(planId));
      expect(again.statusCode).toBe(409);
      expect(rec.creates()).toHaveLength(1);
    });
  });

  describe('POST /create sem privilégios', () => {
    it('dá 409 DISKS_NOT_PRIVILEGED e não apaga nada', async () => {
      await start(false);
      const { planId } = await makePlan();
      const res = await req(admin, 'POST', '/create', {
        planId,
        confirmName: 'tank',
        password: DEFAULT_PASSWORD,
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_NOT_PRIVILEGED');
      expect(rec.creates()).toEqual([]);
    });
  });

  describe('GET /job, /job/dismiss e /job/use', () => {
    beforeEach(() => start());

    const create = async () => {
      const { planId } = await makePlan();
      await req(admin, 'POST', '/create', {
        planId,
        confirmName: 'tank',
        password: DEFAULT_PASSWORD,
      });
      return settled();
    };

    it('sem trabalho devolve job null', async () => {
      const res = await req(admin, 'GET', '/job');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ job: null });
    });

    it('dismiss responde 204 e apaga o trabalho', async () => {
      await create();
      const res = await req(admin, 'POST', '/job/dismiss');
      expect(res.statusCode).toBe(204);
      expect((await req(admin, 'GET', '/job')).json()).toEqual({ job: null });
    });

    it('dismiss sem trabalho também dá 204', async () => {
      expect((await req(admin, 'POST', '/job/dismiss')).statusCode).toBe(204);
    });

    it('use sem trabalho dá 409 DISKS_PLAN_EXPIRED', async () => {
      const res = await req(admin, 'POST', '/job/use');
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_PLAN_EXPIRED');
    });

    it('use depois de feito inicia a migração para <montagem>/MeuCloud (202)', async () => {
      // A migração é falsa: a sério criaria pastas em /srv.
      const start = vi
        .spyOn(t.container.migrationService, 'start')
        .mockReturnValue({ state: 'running' } as never);
      await create();
      const res = await req(admin, 'POST', '/job/use');
      expect(res.statusCode).toBe(202);
      expect(res.json()).toEqual({ state: 'running' });
      expect(start).toHaveBeenCalledExactlyOnceWith(path.join('/srv/tank', 'MeuCloud'));
    });
  });

  describe('runner por defeito do test-app', () => {
    it('falha qualquer comando e o servidor não é administrador', async () => {
      t = await createTestApp();
      admin = await t.createUser('admin', 'admin');
      const svc = t.container.disksService;
      expect(await svc.privileged()).toBe(false);
      await expect(svc.inventory()).rejects.toMatchObject({ code: 'ENOENT' });
      expect(await svc.pools()).toEqual([]);
    });

    it('GET / não consegue listar discos (erro 500, nenhum comando corre)', async () => {
      t = await createTestApp();
      admin = await t.createUser('admin', 'admin');
      const res = await t.app.inject({ method: 'GET', url: BASE, headers: admin.auth });
      expect(res.statusCode).toBeGreaterThanOrEqual(500);
    });
  });
});
