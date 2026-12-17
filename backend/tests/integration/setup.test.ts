import fs from 'node:fs';
import type { FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it, vi, type Mock } from 'vitest';
import { buildSetupApp } from '../../src/setup-app.ts';
import {
  createSetupEnv,
  JWT_SECRET,
  seedExistingCloud,
  SETUP_CODE,
  type SetupEnv,
} from '../helpers/setup-env.ts';
import { API, createTestApp } from '../helpers/test-app.ts';

const BASE = `${API}/setup`;
const withCode = { 'x-setup-code': SETUP_CODE };

describe('assistente inicial (HTTP)', () => {
  let env: SetupEnv;
  let app: FastifyInstance;
  let onDone: Mock<() => void>;

  beforeEach(async () => {
    env = createSetupEnv();
    onDone = vi.fn<() => void>();
    app = await buildSetupApp(env.setup, {
      jwtSecret: JWT_SECRET,
      webDir: env.newDir('sem-site'),
      onDone,
    });
  });
  afterEach(async () => {
    await app.close();
    env.close();
  });

  it('GET /health responde com status setup', async () => {
    const res = await app.inject({ method: 'GET', url: `${API}/health` });
    expect(res.statusCode).toBe(200);
    expect(res.json().status).toBe('setup');
  });

  it('GET /setup/status diz o que falta, sem precisar de código', async () => {
    const res = await app.inject({ method: 'GET', url: `${BASE}/status` });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ setup: true, needsStorage: true, needsAdmin: true });
  });

  describe('verify', () => {
    it('código certo devolve 204', async () => {
      const res = await app.inject({
        method: 'POST',
        url: `${BASE}/verify`,
        payload: { code: 'abcd2345' },
      });
      expect(res.statusCode).toBe(204);
    });

    it('código errado devolve 401 SETUP_CODE_INVALID', async () => {
      const res = await app.inject({
        method: 'POST',
        url: `${BASE}/verify`,
        payload: { code: 'ZZZZ-9999' },
      });
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('SETUP_CODE_INVALID');
    });

    it('sem código no corpo devolve 400', async () => {
      const res = await app.inject({ method: 'POST', url: `${BASE}/verify`, payload: {} });
      expect(res.statusCode).toBe(400);
    });
  });

  describe('sem cabeçalho x-setup-code', () => {
    it('GET /disks devolve 401', async () => {
      const res = await app.inject({ method: 'GET', url: `${BASE}/disks` });
      expect(res.statusCode).toBe(401);
    });

    it('POST /storage devolve 401 e não cria nada', async () => {
      const dir = env.newDir('nao-criar');
      const res = await app.inject({
        method: 'POST',
        url: `${BASE}/storage`,
        payload: { path: dir },
      });
      expect(res.statusCode).toBe(401);
      expect(fs.existsSync(dir)).toBe(false);
    });

    it('POST /admin devolve 401', async () => {
      const res = await app.inject({
        method: 'POST',
        url: `${BASE}/admin`,
        payload: { acceptTerms: true, username: 'ana', password: 'password-de-teste' },
      });
      expect(res.statusCode).toBe(401);
    });

    it('com um código errado também devolve 401', async () => {
      const res = await app.inject({
        method: 'GET',
        url: `${BASE}/disks`,
        headers: { 'x-setup-code': 'ZZZZ-9999' },
      });
      expect(res.statusCode).toBe(401);
    });
  });

  it('GET /disks com código devolve a lista de discos', async () => {
    const res = await app.inject({ method: 'GET', url: `${BASE}/disks`, headers: withCode });
    expect(res.statusCode).toBe(200);
    const { disks } = res.json();
    expect(disks.length).toBeGreaterThanOrEqual(1);
    expect(disks[0].suggestedPath).toMatch(/MeuCloud$/);
  });

  it('POST /storage com caminho relativo devolve 400', async () => {
    const res = await app.inject({
      method: 'POST',
      url: `${BASE}/storage`,
      headers: withCode,
      payload: { path: 'relativo' },
    });
    expect(res.statusCode).toBe(400);
    expect(res.json().error.code).toBe('STORAGE_PATH_INVALID');
  });

  it('POST /admin antes de escolher o armazenamento devolve 409', async () => {
    const res = await app.inject({
      method: 'POST',
      url: `${BASE}/admin`,
      headers: withCode,
      payload: { acceptTerms: true, username: 'ana', password: 'password-de-teste' },
    });
    expect(res.statusCode).toBe(409);
    expect(res.json().error.code).toBe('SETUP_DONE');
  });

  it('fluxo completo: devolve um token válido e só chama onDone depois da resposta final', async () => {
    const dir = env.newDir('minha-cloud');
    const storage = await app.inject({
      method: 'POST',
      url: `${BASE}/storage`,
      headers: withCode,
      payload: { path: dir },
    });
    expect(storage.statusCode).toBe(200);
    expect(storage.json()).toMatchObject({ existing: false, needsAdmin: true });
    // No admin yet: the setup assistant hasn't finished.
    await new Promise((r) => setTimeout(r, 20));
    expect(onDone).not.toHaveBeenCalled();

    const status = await app.inject({ method: 'GET', url: `${BASE}/status` });
    expect(status.json()).toEqual({ setup: true, needsStorage: false, needsAdmin: true });

    const admin = await app.inject({
      method: 'POST',
      url: `${BASE}/admin`,
      headers: withCode,
      payload: {
        acceptTerms: true,
        username: 'ana',
        password: 'password-de-teste',
        email: 'ana@exemplo.pt',
      },
    });
    expect(admin.statusCode).toBe(201);
    const body = admin.json();
    expect(body.user).toMatchObject({ username: 'ana', role: 'admin', email: 'ana@exemplo.pt' });
    expect(body.user.passwordHash).toBeUndefined();
    const decoded = app.jwt.verify<{ sub?: string }>(body.token);
    expect(decoded.sub).toBe(String(body.user.id));

    await vi.waitFor(() => expect(onDone).toHaveBeenCalledTimes(1));
  });

  it('admin sem email é criado', async () => {
    await app.inject({
      method: 'POST',
      url: `${BASE}/storage`,
      headers: withCode,
      payload: { path: env.newDir() },
    });
    const admin = await app.inject({
      method: 'POST',
      url: `${BASE}/admin`,
      headers: withCode,
      payload: { acceptTerms: true, username: 'ana', password: 'password-de-teste' },
    });
    expect(admin.statusCode).toBe(201);
  });

  it('segundo /admin devolve 409 SETUP_DONE e onDone só é chamado uma vez', async () => {
    await app.inject({
      method: 'POST',
      url: `${BASE}/storage`,
      headers: withCode,
      payload: { path: env.newDir() },
    });
    const payload = { acceptTerms: true, username: 'ana', password: 'password-de-teste' };
    await app.inject({ method: 'POST', url: `${BASE}/admin`, headers: withCode, payload });
    const again = await app.inject({
      method: 'POST',
      url: `${BASE}/admin`,
      headers: withCode,
      payload: { ...payload, username: 'rui' },
    });
    expect(again.statusCode).toBe(409);
    await vi.waitFor(() => expect(onDone).toHaveBeenCalledTimes(1));
  });

  it('limita as tentativas: o 11.º pedido devolve 429', async () => {
    const attempt = () =>
      app.inject({ method: 'POST', url: `${BASE}/verify`, payload: { code: 'ZZZZ-9999' } });
    for (let i = 0; i < 10; i++) {
      expect((await attempt()).statusCode).toBe(401);
    }
    const res = await attempt();
    expect(res.statusCode).toBe(429);
    expect(res.json().error.code).toBe('RATE_LIMITED');
  });
});

describe('assistente inicial: reinstalação', () => {
  it('pasta que já tem cloud e contas chama onDone logo após /storage', async () => {
    const env = createSetupEnv();
    const onDone = vi.fn<() => void>();
    const app = await buildSetupApp(env.setup, {
      jwtSecret: JWT_SECRET,
      webDir: env.newDir('sem-site'),
      onDone,
    });
    try {
      const dir = env.newDir('antiga');
      await seedExistingCloud(dir);
      const res = await app.inject({
        method: 'POST',
        url: `${BASE}/storage`,
        headers: withCode,
        payload: { path: dir },
      });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ existing: true, needsAdmin: false });
      await vi.waitFor(() => expect(onDone).toHaveBeenCalledTimes(1));
    } finally {
      await app.close();
      env.close();
    }
  });
});

describe('app completa', () => {
  it('GET /setup/status responde {setup:false}', async () => {
    const ctx = await createTestApp();
    try {
      const res = await ctx.app.inject({ method: 'GET', url: `${BASE}/status` });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ setup: false });
    } finally {
      await ctx.close();
    }
  });
});
