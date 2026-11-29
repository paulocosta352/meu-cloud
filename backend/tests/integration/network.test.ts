import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('rede do servidor (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });
  afterEach(async () => {
    vi.restoreAllMocks();
    await t.close();
  });

  const download = (who: TestUser | undefined, query = '') =>
    t.app.inject({ url: `${API}/network/speedtest/download${query}`, headers: who?.auth });
  const upload = (who: TestUser | undefined, data: Buffer) =>
    t.app.inject({
      method: 'PUT',
      url: `${API}/network/speedtest/upload`,
      headers: { ...who?.auth, 'content-type': 'application/octet-stream' },
      payload: data,
    });
  const traffic = (who?: TestUser) =>
    t.app.inject({ url: `${API}/network/traffic`, headers: who?.auth });
  const internet = (who?: TestUser) =>
    t.app.inject({ method: 'POST', url: `${API}/network/internet-test`, headers: who?.auth });

  describe('descarga de teste', () => {
    it('devolve exatamente os bytes pedidos, com Content-Length', async () => {
      const res = await download(ana, '?bytes=300000');
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-length']).toBe('300000');
      expect(res.headers['content-type']).toBe('application/octet-stream');
      expect(res.headers['cache-control']).toBe('no-store');
      expect(res.rawPayload.length).toBe(300000);
    });

    it('um tamanho que não é múltiplo do bloco também fica certo', async () => {
      const res = await download(ana, '?bytes=1');
      expect(res.rawPayload.length).toBe(1);
      const res2 = await download(ana, `?bytes=${256 * 1024 + 7}`);
      expect(res2.rawPayload.length).toBe(256 * 1024 + 7);
    });

    it('sem bytes usa 10 000 000', async () => {
      const res = await download(ana);
      expect(res.headers['content-length']).toBe('10000000');
    });

    it('acima de 200 MB devolve 400', async () => {
      expect((await download(ana, `?bytes=${200 * 1024 * 1024 + 1}`)).statusCode).toBe(400);
    });

    it('zero, negativo ou texto devolvem 400', async () => {
      expect((await download(ana, '?bytes=0')).statusCode).toBe(400);
      expect((await download(ana, '?bytes=-5')).statusCode).toBe(400);
      expect((await download(ana, '?bytes=abc')).statusCode).toBe(400);
    });

    it('sem sessão devolve 401', async () => {
      expect((await download(undefined, '?bytes=10')).statusCode).toBe(401);
    });
  });

  describe('envio de teste', () => {
    it('conta os bytes recebidos', async () => {
      const res = await upload(ana, Buffer.alloc(5000));
      expect(res.statusCode).toBe(200);
      expect(res.json().bytes).toBe(5000);
      expect(res.json().serverMs).toBeGreaterThanOrEqual(0);
    });

    it('conta bem um envio grande (vários blocos)', async () => {
      const res = await upload(ana, Buffer.alloc(3 * 1024 * 1024 + 11));
      expect(res.statusCode).toBe(200);
      expect(res.json().bytes).toBe(3 * 1024 * 1024 + 11);
    });

    it('um envio vazio conta 0 bytes', async () => {
      const res = await upload(ana, Buffer.alloc(0));
      expect(res.statusCode).toBe(200);
      expect(res.json().bytes).toBe(0);
    });

    it('sem sessão devolve 401', async () => {
      expect((await upload(undefined, Buffer.alloc(10))).statusCode).toBe(401);
    });
  });

  describe('tráfego (só admin)', () => {
    it('o admin recebe o estado e a lista de pontos', async () => {
      const res = await traffic(admin);
      expect(res.statusCode).toBe(200);
      expect(typeof res.json().available).toBe('boolean');
      expect(Array.isArray(res.json().samples)).toBe(true);
    });

    it('uma pessoa normal recebe 403', async () => {
      expect((await traffic(ana)).statusCode).toBe(403);
    });

    it('sem sessão devolve 401', async () => {
      expect((await traffic()).statusCode).toBe(401);
    });
  });

  describe('teste de internet (só admin)', () => {
    const okFetch = () =>
      vi
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response(new Uint8Array(1000)));

    it('uma pessoa normal recebe 403 e não vai à internet', async () => {
      const spy = okFetch();
      expect((await internet(ana)).statusCode).toBe(403);
      expect(spy).not.toHaveBeenCalled();
    });

    it('sem sessão devolve 401', async () => {
      const spy = okFetch();
      expect((await internet()).statusCode).toBe(401);
      expect(spy).not.toHaveBeenCalled();
    });

    it('o admin recebe latência, velocidades e servidor (com fetch falso)', async () => {
      const spy = okFetch();
      const res = await internet(admin);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ server: 'speed.cloudflare.com' });
      expect(typeof res.json().latencyMs).toBe('number');
      expect(typeof res.json().downloadMbps).toBe('number');
      expect(typeof res.json().uploadMbps).toBe('number');
      expect(spy).toHaveBeenCalledTimes(7);
    });

    it('se a internet falhar devolve 502 INTERNET_TEST_FAILED', async () => {
      vi.spyOn(globalThis, 'fetch').mockRejectedValue(new Error('sem rede'));
      const res = await internet(admin);
      expect(res.statusCode).toBe(502);
      expect(res.json().error.code).toBe('INTERNET_TEST_FAILED');
    });
  });
});
