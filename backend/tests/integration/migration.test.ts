import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  API,
  createTestApp,
  DEFAULT_PASSWORD,
  type TestContext,
  type TestUser,
} from '../helpers/test-app.ts';

const BASE = `${API}/admin/storage`;

describe('mudar de disco (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let target: string;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
    target = path.join(path.dirname(t.storageDir), `${path.basename(t.storageDir)}-novo`);
  });
  afterEach(async () => {
    vi.restoreAllMocks();
    fs.rmSync(target, { recursive: true, force: true });
    await t.close();
  });

  const req = (
    who: TestUser | null,
    method: 'GET' | 'POST' | 'DELETE',
    url: string,
    payload?: object,
  ) => t.app.inject({ method, url: `${BASE}${url}`, headers: who?.auth, payload });

  const state = () => t.container.migrationService.current.state;
  const waitFor = async (wanted: string) => {
    for (let i = 0; i < 500 && state() !== wanted; i++) {
      await new Promise((r) => setTimeout(r, 10));
    }
    expect(state()).toBe(wanted);
  };

  /** Mantém a cópia a decorrer até `release()`. */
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

  const writeFile = (name: string) => {
    const dir = t.container.layout.userDir(ana.user.id);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, name), 'conteúdo');
  };

  describe('permissões', () => {
    it.each([
      ['GET', '/disks'],
      ['GET', '/migration'],
      ['POST', '/migration'],
      ['DELETE', '/migration'],
      ['POST', '/migration/dismiss'],
    ] as const)('sem sessão: %s %s devolve 401', async (method, url) => {
      const res = await req(
        null,
        method,
        url,
        method === 'POST' && url === '/migration' ? { path: target } : undefined,
      );
      expect(res.statusCode).toBe(401);
    });

    it.each([
      ['GET', '/disks'],
      ['GET', '/migration'],
      ['POST', '/migration'],
      ['DELETE', '/migration'],
      ['POST', '/migration/dismiss'],
    ] as const)('utilizador normal: %s %s devolve 403', async (method, url) => {
      const res = await req(
        ana,
        method,
        url,
        method === 'POST' && url === '/migration' ? { path: target } : undefined,
      );
      expect(res.statusCode).toBe(403);
    });
  });

  describe('consultas', () => {
    it('GET /disks devolve a pasta atual, fixedByEnv e a lista de discos', async () => {
      const res = await req(admin, 'GET', '/disks');
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.current).toBe(t.container.layout.root);
      expect(body.fixedByEnv).toBe(false);
      expect(Array.isArray(body.disks)).toBe(true);
    });

    it('GET /disks com STORAGE_DIR no ambiente diz fixedByEnv true', async () => {
      await t.close();
      t = await createTestApp({ storageFromEnv: true });
      admin = await t.createUser('admin', 'admin');
      const res = await req(admin, 'GET', '/disks');
      expect(res.json().fixedByEnv).toBe(true);
    });

    it('GET /migration em repouso devolve idle', async () => {
      const res = await req(admin, 'GET', '/migration');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ state: 'idle', previous: null, error: null });
    });
  });

  describe('POST /migration', () => {
    it('responde 202 com o estado copying e acaba em done', async () => {
      writeFile('a.txt');
      const res = await req(admin, 'POST', '/migration', { path: target });
      expect(res.statusCode).toBe(202);
      expect(res.json()).toMatchObject({ state: 'copying', to: target });
      await waitFor('done');
      expect(fs.existsSync(path.join(target, 'users', String(ana.user.id), 'a.txt'))).toBe(true);
      const status = (await req(admin, 'GET', '/migration')).json();
      expect(status.previous.path).toBe(t.container.layout.root);
    });

    it('caminho relativo devolve 400 STORAGE_PATH_INVALID', async () => {
      const res = await req(admin, 'POST', '/migration', { path: 'relativo' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('STORAGE_PATH_INVALID');
    });

    it('sem o campo path devolve 400', async () => {
      const res = await req(admin, 'POST', '/migration', {});
      expect(res.statusCode).toBe(400);
    });

    it('com o armazenamento fixado pelo ambiente devolve 400', async () => {
      await t.close();
      t = await createTestApp({ storageFromEnv: true });
      admin = await t.createUser('admin', 'admin');
      const res = await req(admin, 'POST', '/migration', { path: target });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('STORAGE_PATH_INVALID');
    });

    it('segunda mudança durante a cópia devolve 409 MIGRATION_RUNNING', async () => {
      writeFile('a.txt');
      const release = holdCopy();
      await req(admin, 'POST', '/migration', { path: target });
      const res = await req(admin, 'POST', '/migration', { path: `${target}-2` });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('MIGRATION_RUNNING');
      release();
      await waitFor('done');
      fs.rmSync(`${target}-2`, { recursive: true, force: true });
    });
  });

  describe('só leitura durante a cópia', () => {
    it('bloqueia escritas com 503 STORAGE_READ_ONLY mas deixa ler e fazer login', async () => {
      writeFile('a.txt');
      const release = holdCopy();
      await req(admin, 'POST', '/migration', { path: target });

      const write = await t.app.inject({
        method: 'POST',
        url: `${API}/files/folders`,
        headers: ana.auth,
        payload: { name: 'nova' },
      });
      expect(write.statusCode).toBe(503);
      expect(write.json().error.code).toBe('STORAGE_READ_ONLY');

      const read = await t.app.inject({ method: 'GET', url: `${API}/files`, headers: ana.auth });
      expect(read.statusCode).toBe(200);

      const login = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/login`,
        payload: { username: 'ana', password: DEFAULT_PASSWORD },
      });
      expect(login.statusCode).toBe(200);

      release();
      await waitFor('done');
    });

    it('depois da cópia as escritas voltam a funcionar', async () => {
      const release = holdCopy();
      await req(admin, 'POST', '/migration', { path: target });
      release();
      await waitFor('done');
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/folders`,
        headers: ana.auth,
        payload: { name: 'nova' },
      });
      expect(res.statusCode).toBe(201);
    });
  });

  describe('DELETE /migration', () => {
    it('cancela a cópia a decorrer (204), apaga a cópia e volta a idle', async () => {
      writeFile('a.txt');
      const release = holdCopy();
      await req(admin, 'POST', '/migration', { path: target });
      const res = await req(admin, 'DELETE', '/migration');
      expect(res.statusCode).toBe(204);
      release();
      await waitFor('idle');
      expect(fs.existsSync(target)).toBe(false);
    });

    it('sem cópia a decorrer devolve 409 MIGRATION_NOT_RUNNING', async () => {
      const res = await req(admin, 'DELETE', '/migration');
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('MIGRATION_NOT_RUNNING');
    });
  });

  describe('POST /migration/dismiss', () => {
    it('devolve 204 e esconde a cópia antiga', async () => {
      await req(admin, 'POST', '/migration', { path: target });
      await waitFor('done');
      const res = await req(admin, 'POST', '/migration/dismiss');
      expect(res.statusCode).toBe(204);
      const status = (await req(admin, 'GET', '/migration')).json();
      expect(status.state).toBe('idle');
      expect(status.previous).toBeNull();
    });
  });
});
