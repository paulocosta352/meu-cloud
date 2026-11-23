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
