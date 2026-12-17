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

// SAFETY: the runner is always fake. Nothing here touches real disks.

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

const OLD_MEMBER = '/dev/disk/by-id/ata-VELHO-part1';
const ZPOOL_STATUS = [
  '  pool: tank',
  ' state: DEGRADED',
  '  scan: resilver in progress since Mon Nov 30 10:00:00 2026',
  '	1G scanned, 20.0% done, 00:05:00 to go',
  'config:',
  '	NAME        STATE     READ WRITE CKSUM',
  '	tank        DEGRADED     0     0     0',
  '	  mirror-0  DEGRADED     0     0     0',
  '	    /dev/sdb1  ONLINE       0     0     0',
  `	    ${OLD_MEMBER}  UNAVAIL      0     0     0  was /dev/sdc1`,
  'errors: No known data errors',
].join(String.fromCharCode(10));

class Recorder {
  readonly calls: { cmd: string; args: string[] }[] = [];
  readonly runner: Runner = async (cmd, args) => {
    this.calls.push({ cmd, args });
    if (cmd === 'lsblk') return { stdout: LSBLK, stderr: '' };
    if (cmd === 'zpool' && args[0] === 'version') return { stdout: 'zfs', stderr: '' };
    if (cmd === 'zpool' && args[0] === 'create') return { stdout: 'criado', stderr: '' };
    if (cmd === 'zpool' && args[0] === 'list') return { stdout: 'tank\t10\tONLINE\n', stderr: '' };
    if (cmd === 'zpool' && args[0] === 'status') return { stdout: ZPOOL_STATUS, stderr: '' };
    if (cmd === 'zpool' && args[0] === 'replace') return { stdout: 'resilver', stderr: '' };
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
      // The migration is fake: for real it would create folders in /srv.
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

  describe('GET /pools/:name e POST /pools/:name/replace-plan', () => {
    beforeEach(() => start());

    const replaceBody = { member: OLD_MEMBER, newDiskId: '/dev/sdb' };
    const replaces = () => rec.calls.filter((c) => c.cmd === 'zpool' && c.args[0] === 'replace');

    it.each([
      ['GET', '/pools/tank'],
      ['POST', '/pools/tank/replace-plan'],
    ] as const)('%s %s sem sessão dá 401', async (method, url) => {
      expect(
        (await req(null, method, url, method === 'POST' ? replaceBody : undefined)).statusCode,
      ).toBe(401);
    });

    it.each([
      ['GET', '/pools/tank'],
      ['POST', '/pools/tank/replace-plan'],
    ] as const)('%s %s com utilizador normal dá 403 e não corre comandos', async (method, url) => {
      const before = rec.calls.length;
      const res = await req(ana, method, url, method === 'POST' ? replaceBody : undefined);
      expect(res.statusCode).toBe(403);
      expect(rec.calls.length).toBe(before);
    });

    it('GET devolve os discos do conjunto e a reconstrução', async () => {
      const res = await req(admin, 'GET', '/pools/tank');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({
        name: 'tank',
        state: 'DEGRADED',
        resilver: { active: true, percent: 20, eta: '00:05:00' },
      });
      expect(res.json().members).toEqual([
        { id: '/dev/sdb1', name: '/dev/sdb1', state: 'ONLINE', ok: true },
        { id: OLD_MEMBER, name: `${OLD_MEMBER} (/dev/sdc1)`, state: 'UNAVAIL', ok: false },
      ]);
    });

    it('GET de um conjunto que não existe dá 404 DISKS_POOL_NOT_FOUND', async () => {
      const res = await req(admin, 'GET', '/pools/outro');
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('DISKS_POOL_NOT_FOUND');
    });

    it('POST devolve o plano (sem identities nem steps) e não troca nada', async () => {
      const res = await req(admin, 'POST', '/pools/tank/replace-plan', replaceBody);
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body).toMatchObject({ name: 'tank', layout: 'single', mount: null });
      expect(body.planId).toMatch(/^[0-9a-f]{32}$/);
      expect(body.commands).toEqual([`zpool replace -f tank ${OLD_MEMBER} /dev/sdb`]);
      expect(body.disks.map((d: { id: string }) => d.id)).toEqual(['/dev/sdb']);
      expect(body).not.toHaveProperty('identities');
      expect(body).not.toHaveProperty('steps');
      expect(replaces()).toEqual([]);
    });

    it('POST de um conjunto que não existe dá 404', async () => {
      const res = await req(admin, 'POST', '/pools/outro/replace-plan', replaceBody);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('DISKS_POOL_NOT_FOUND');
    });

    it('POST com um membro que não existe dá 409 DISKS_CHANGED', async () => {
      const res = await req(admin, 'POST', '/pools/tank/replace-plan', {
        ...replaceBody,
        member: 'nao-existe',
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_CHANGED');
    });

    it('POST com o disco do sistema dá 409 DISKS_NOT_ALLOWED', async () => {
      const res = await req(admin, 'POST', '/pools/tank/replace-plan', {
        ...replaceBody,
        newDiskId: '/dev/sda',
        wipe: true,
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_NOT_ALLOWED');
    });

    it.each([
      ['sem member', { newDiskId: '/dev/sdb' }],
      ['sem newDiskId', { member: OLD_MEMBER }],
      ['member vazio', { member: '', newDiskId: '/dev/sdb' }],
      [
        'wipe que não é booleano',
        { ...{ member: OLD_MEMBER, newDiskId: '/dev/sdb' }, wipe: 'sim' },
      ],
    ])('POST %s dá 400 de validação', async (_nome, payload) => {
      const res = await req(admin, 'POST', '/pools/tank/replace-plan', payload);
      expect(res.statusCode).toBe(400);
    });

    it('o plano da troca serve no POST /create e a troca corre até ao fim', async () => {
      const { planId } = (
        await req(admin, 'POST', '/pools/tank/replace-plan', replaceBody)
      ).json() as { planId: string };
      const res = await req(admin, 'POST', '/create', {
        planId,
        confirmName: 'tank',
        password: DEFAULT_PASSWORD,
      });
      expect(res.statusCode).toBe(202);
      expect(res.json()).toMatchObject({ kind: 'replace', name: 'tank' });
      const job = await settled();
      expect(job).toMatchObject({ kind: 'replace', state: 'done', mount: null });
      expect(replaces()).toHaveLength(1);
      expect(rec.creates()).toEqual([]);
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
