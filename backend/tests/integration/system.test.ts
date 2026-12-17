import fs from 'node:fs';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext } from '../helpers/test-app.ts';

describe('sistema e tratamento de erros', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(() => t.close());

  it('health: ok quando o armazenamento está disponível', async () => {
    const res = await t.app.inject({ url: `${API}/health` });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ status: 'ok', storage: 'available' });
  });

  it('disco "desligado" (sem marcador): health degradado e ficheiros recusados com 503', async () => {
    const { auth } = await t.createUser('ana');
    fs.rmSync(t.container.layout.markerFile);

    const health = await t.app.inject({ url: `${API}/health` });
    expect(health.statusCode).toBe(503);
    expect(health.json()).toMatchObject({ status: 'degraded', storage: 'unavailable' });

    const files = await t.app.inject({ url: `${API}/files`, headers: auth });
    expect(files.statusCode).toBe(503);
    expect(files.json().error.code).toBe('STORAGE_UNAVAILABLE');
  });

  it('admin/storage mostra o espaço em disco', async () => {
    const { auth } = await t.createUser('admin', 'admin');
    const res = await t.app.inject({ url: `${API}/admin/storage`, headers: auth });
    expect(res.statusCode).toBe(200);
    expect(res.json().disk.totalBytes).toBeGreaterThan(0);
    expect(res.json().users).toBe(1);
  });

  describe('GET /storage', () => {
    const write = (dir: string, name: string, content: string) => {
      fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(`${dir}/${name}`, content);
    };

    it('exige sessão', async () => {
      const res = await t.app.inject({ url: `${API}/storage` });
      expect(res.statusCode).toBe(401);
    });

    it('utilizador normal vê o disco, a cloud e o seu espaço, sem caminho nem outros utilizadores', async () => {
      const ana = await t.createUser('ana');
      const rui = await t.createUser('rui');
      const { layout } = t.container;
      write(layout.userDir(ana.user.id), 'a.txt', '12345');
      write(layout.userDir(rui.user.id), 'r.txt', '123');
      write(layout.sharedDir, 's.txt', '12');

      const res = await t.app.inject({ url: `${API}/storage`, headers: ana.auth });
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.location).toEqual({ available: true });
      expect(body.disk.totalBytes).toBeGreaterThan(0);
      expect(body.disk.usedBytes).toBe(body.disk.totalBytes - body.disk.freeBytes);
      expect(body.cloud).toEqual({
        usedBytes: 10,
        files: 3,
        personalBytes: 8,
        sharedBytes: 2,
        sharedFiles: 1,
        users: 2,
        quotaBytes: null,
      });
      expect(body.me).toEqual({ bytes: 5, files: 1, quotaBytes: null });
      expect(body.users).toBeUndefined();
    });

    it('admin vê também o caminho e o uso de cada utilizador', async () => {
      const admin = await t.createUser('admin', 'admin');
      const ana = await t.createUser('ana');
      write(t.container.layout.userDir(ana.user.id), 'a.txt', '1234');

      const res = await t.app.inject({ url: `${API}/storage`, headers: admin.auth });
      const body = res.json();
      expect(body.location.path).toBe(t.container.layout.root);
      expect(body.users).toEqual([
        { id: admin.user.id, username: 'admin', bytes: 0, files: 0, quotaBytes: null },
        { id: ana.user.id, username: 'ana', bytes: 4, files: 1, quotaBytes: null },
      ]);
    });

    it('disco indisponível -> 503', async () => {
      const { auth } = await t.createUser('ana');
      fs.rmSync(t.container.layout.markerFile);
      const res = await t.app.inject({ url: `${API}/storage`, headers: auth });
      expect(res.statusCode).toBe(503);
      expect(res.json().error.code).toBe('STORAGE_UNAVAILABLE');
    });
  });

  it('Accept-Language: en devolve as mensagens em inglês (também nos campos)', async () => {
    const headers = { 'accept-language': 'en-GB,en;q=0.9' };
    const res = await t.app.inject({ url: `${API}/nao-existe`, headers });
    expect(res.json().error.message).toBe('Route not found: GET /api/v1/nao-existe');
    const reg = await t.app.inject({
      method: 'POST',
      url: `${API}/auth/register`,
      headers,
      payload: {
        acceptTerms: true,
        inviteCode: 'x',
        username: 'A',
        email: 'a@exemplo.pt',
        password: '1',
      },
    });
    expect(reg.json().error.details).toContainEqual({
      field: 'password',
      message: 'Between 8 and 72 characters',
    });
  });

  it('rota inexistente devolve o formato de erro padrão', async () => {
    const res = await t.app.inject({ url: `${API}/nao-existe?x=1` });
    expect(res.statusCode).toBe(404);
    expect(res.json()).toEqual({
      error: {
        code: 'ROUTE_NOT_FOUND',
        message: 'Rota não encontrada: GET /api/v1/nao-existe',
        requestId: expect.any(String),
      },
    });
  });

  it('o requestId do erro é o mesmo do cabeçalho X-Request-Id', async () => {
    const res = await t.app.inject({ url: `${API}/auth/me` });
    expect(res.json().error.requestId).toBe(res.headers['x-request-id']);
  });

  it('JSON mal formado -> VALIDATION_ERROR', async () => {
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/auth/login`,
      headers: { 'content-type': 'application/json' },
      payload: '{"username": ',
    });
    expect(res.statusCode).toBe(400);
    expect(res.json().error.code).toBe('VALIDATION_ERROR');
  });

  it('erro inesperado -> 500 sem revelar detalhes internos', async () => {
    const { auth } = await t.createUser('ana');
    t.container.filesService.list = async () => {
      throw new Error('segredo interno');
    };
    const res = await t.app.inject({ url: `${API}/files`, headers: auth });
    expect(res.statusCode).toBe(500);
    expect(res.json().error.code).toBe('INTERNAL_ERROR');
    expect(res.body).not.toContain('segredo interno');
  });
});
