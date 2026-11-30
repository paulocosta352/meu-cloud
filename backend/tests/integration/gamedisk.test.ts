import fs from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import type { Runner } from '../../src/modules/disks/disks.inventory.ts';
import { IQN_PREFIX } from '../../src/modules/gamedisk/gamedisk.service.ts';
import {
  API,
  createTestApp,
  DEFAULT_PASSWORD,
  type TestContext,
  type TestUser,
} from '../helpers/test-app.ts';

// SEGURANÇA: o runner é sempre falso. Nada aqui corre targetcli ou zfs verdadeiros.

const BASE = `${API}/admin/game-disks`;
const PC = 'iqn.1991-05.com.microsoft:o-meu-pc';

describe('disco de jogos (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let calls: { cmd: string; args: string[] }[];
  let cfgFile: string;

  const config = (name = 'jogos') =>
    JSON.stringify({
      storage_objects: [
        { name, plugin: 'block', dev: `/dev/zvol/tank/${name}`, size: 500 * 1024 ** 3 },
      ],
      targets: [
        {
          wwn: `${IQN_PREFIX}${name}`,
          tpgs: [
            {
              luns: [{ storage_object: `/backstores/block/${name}` }],
              node_acls: [{ node_wwn: PC, chap_userid: name }],
            },
          ],
        },
      ],
    });

  async function start(
    opts: {
      privileged?: boolean;
      platform?: NodeJS.Platform;
      failZfs?: boolean;
    } = {},
  ) {
    calls = [];
    const runner: Runner = async (cmd, args) => {
      calls.push({ cmd, args });
      if (cmd === 'zfs' && opts.failZfs) {
        throw Object.assign(new Error('x'), { stderr: 'sem espaço' });
      }
      if (cmd === 'zpool') return { stdout: 'tank\n', stderr: '' };
      if (cmd === 'targetcli' && args[0] === 'saveconfig') fs.writeFileSync(cfgFile, config());
      return { stdout: '', stderr: '' };
    };
    // O ficheiro de configuração fica dentro da pasta temporária da app (apagada no fim).
    t = await createTestApp(
      {},
      {
        gameDisk: {
          runner,
          platform: opts.platform ?? 'linux',
          privileged: async () => opts.privileged ?? true,
        },
      },
    );
    cfgFile = path.join(t.storageDir, 'sem-saveconfig.json');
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

  const body = {
    name: 'jogos',
    sizeGb: 500,
    backing: { kind: 'zvol', pool: 'tank' },
    initiator: PC,
  };
  const delBody = { confirmName: 'jogos', password: DEFAULT_PASSWORD };

  describe('permissões', () => {
    const routes = [
      ['GET', ''],
      ['POST', ''],
      ['POST', '/jogos/delete'],
    ] as const;
    const payload = (method: string, url: string) =>
      method === 'GET' ? undefined : url === '' ? body : delBody;

    it.each(routes)('%s %s sem sessão dá 401', async (method, url) => {
      await start();
      expect((await req(null, method, url, payload(method, url))).statusCode).toBe(401);
    });

    it.each(routes)('%s %s com utilizador normal dá 403', async (method, url) => {
      await start();
      expect((await req(ana, method, url, payload(method, url))).statusCode).toBe(403);
    });

    it('um utilizador normal nunca faz correr um comando', async () => {
      await start();
      for (const [method, url] of routes) await req(ana, method, url, payload(method, url));
      expect(calls).toEqual([]);
    });
  });

  describe('GET /', () => {
    it('devolve a visão geral', async () => {
      await start();
      fs.writeFileSync(cfgFile, config());
      const res = await req(admin, 'GET', '');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({
        platform: 'linux',
        supported: true,
        reason: null,
        privileged: true,
        pools: ['tank'],
      });
      expect(res.json().disks.map((d: { name: string }) => d.name)).toEqual(['jogos']);
    });

    it('fora do Linux diz que não é suportado', async () => {
      await start({ platform: 'win32' });
      const res = await req(admin, 'GET', '');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ supported: false, reason: 'platform', disks: [] });
    });
  });

  describe('POST /', () => {
    it('cria o disco e responde 201 com a password e os endereços', async () => {
      await start();
      const res = await req(admin, 'POST', '', body);
      expect(res.statusCode).toBe(201);
      const json = res.json();
      expect(json.disk).toMatchObject({ name: 'jogos', target: `${IQN_PREFIX}jogos` });
      expect(json.secret.length).toBeGreaterThanOrEqual(12);
      expect(Array.isArray(json.addresses)).toBe(true);
      expect(calls.some((c) => c.cmd === 'zfs' && c.args.includes('tank/jogos'))).toBe(true);
    });

    it.each([
      ['falta o nome', { ...body, name: undefined }],
      ['nome vazio', { ...body, name: '' }],
      ['tamanho abaixo de 10 GB', { ...body, sizeGb: 9 }],
      ['tamanho acima do máximo', { ...body, sizeGb: 262145 }],
      ['tamanho não inteiro', { ...body, sizeGb: 10.5 }],
      ['tipo de backing desconhecido', { ...body, backing: { kind: 'nfs' } }],
      ['falta o backing', { ...body, backing: undefined }],
      ['nome do PC curto demais', { ...body, initiator: 'iqn' }],
    ])('rejeita o corpo com %s (400)', async (_n, payload) => {
      await start();
      const res = await req(admin, 'POST', '', payload);
      expect(res.statusCode).toBe(400);
      expect(calls).toEqual([]);
    });

    it('nome iSCSI do PC inválido dá 400 GAMEDISK_INVALID_INITIATOR', async () => {
      await start();
      const res = await req(admin, 'POST', '', { ...body, initiator: 'o-meu-pc' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('GAMEDISK_INVALID_INITIATOR');
    });

    it('nome do disco inválido dá 400 DISKS_INVALID_NAME', async () => {
      await start();
      const res = await req(admin, 'POST', '', { ...body, name: 'Jogos!' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_INVALID_NAME');
    });

    it('conjunto ZFS em falta dá 400 GAMEDISK_INVALID_LOCATION', async () => {
      await start();
      const res = await req(admin, 'POST', '', { ...body, backing: { kind: 'zvol' } });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('GAMEDISK_INVALID_LOCATION');
    });

    it('sem privilégios dá 409 DISKS_NOT_PRIVILEGED', async () => {
      await start({ privileged: false });
      const res = await req(admin, 'POST', '', body);
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('DISKS_NOT_PRIVILEGED');
    });

    it('fora do Linux dá 409 GAMEDISK_UNSUPPORTED', async () => {
      await start({ platform: 'darwin' });
      const res = await req(admin, 'POST', '', body);
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('GAMEDISK_UNSUPPORTED');
    });

    it('nome já existente dá 409 GAMEDISK_EXISTS', async () => {
      await start();
      fs.writeFileSync(cfgFile, config());
      const res = await req(admin, 'POST', '', body);
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('GAMEDISK_EXISTS');
    });

    it('se um comando falhar dá 502 GAMEDISK_FAILED', async () => {
      await start({ failZfs: true });
      const res = await req(admin, 'POST', '', body);
      expect(res.statusCode).toBe(502);
      expect(res.json().error.code).toBe('GAMEDISK_FAILED');
    });
  });

  describe('POST /:name/delete', () => {
    it('apaga o disco e responde 204', async () => {
      await start();
      fs.writeFileSync(cfgFile, config());
      const res = await req(admin, 'POST', '/jogos/delete', delBody);
      expect(res.statusCode).toBe(204);
      expect(calls.some((c) => c.cmd === 'zfs' && c.args[0] === 'destroy')).toBe(true);
    });

    it('password errada dá 400 DISKS_WRONG_PASSWORD e não apaga', async () => {
      await start();
      fs.writeFileSync(cfgFile, config());
      const res = await req(admin, 'POST', '/jogos/delete', { ...delBody, password: 'errada-123' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_WRONG_PASSWORD');
      expect(calls.some((c) => c.args[1] === 'delete')).toBe(false);
    });

    it('nome de confirmação errado dá 400 DISKS_CONFIRM_MISMATCH', async () => {
      await start();
      fs.writeFileSync(cfgFile, config());
      const res = await req(admin, 'POST', '/jogos/delete', { ...delBody, confirmName: 'x' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('DISKS_CONFIRM_MISMATCH');
    });

    it('disco inexistente dá 404 GAMEDISK_NOT_FOUND', async () => {
      await start();
      const res = await req(admin, 'POST', '/jogos/delete', delBody);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('GAMEDISK_NOT_FOUND');
    });

    it.each(['ab', 'Jogos', '1jogos', 'jo-gos'])('nome %s na rota dá 400', async (name) => {
      await start();
      const res = await req(admin, 'POST', `/${name}/delete`, delBody);
      expect(res.statusCode).toBe(400);
      expect(calls).toEqual([]);
    });

    it('corpo sem password dá 400', async () => {
      await start();
      const res = await req(admin, 'POST', '/jogos/delete', { confirmName: 'jogos' });
      expect(res.statusCode).toBe(400);
    });
  });
});
