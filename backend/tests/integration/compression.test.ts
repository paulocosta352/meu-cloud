import { gunzipSync } from 'node:zlib';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('compressão das respostas HTTP', () => {
  let t: TestContext;
  let ana: TestUser;

  /** Texto repetitivo (comprime bem) e com mais de 1 KB. */
  const BIG = Buffer.from('linha de texto repetida para comprimir bem\n'.repeat(500));

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    const body = multipart([
      { filename: 'grande.txt', content: BIG },
      { filename: 'grande.json', content: Buffer.from(JSON.stringify({ x: 'a'.repeat(5000) })) },
    ]);
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/files/upload`,
      headers: { ...ana.auth, ...body.headers },
      payload: body.payload,
    });
    expect(res.statusCode).toBe(201);
    // Muitos ficheiros: a listagem em JSON passa de 1 KB.
    for (let i = 0; i < 40; i++) {
      const b = multipart([{ filename: `ficheiro-com-nome-comprido-${i}.txt`, content: 'x' }]);
      await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload`,
        headers: { ...ana.auth, ...b.headers },
        payload: b.payload,
      });
    }
  });
  afterEach(() => t.close());

  const get = (url: string, encoding?: string, extra: Record<string, string> = {}) =>
    t.app.inject({
      url: `${API}${url}`,
      headers: { ...ana.auth, ...(encoding ? { 'accept-encoding': encoding } : {}), ...extra },
    });

  describe('respostas JSON', () => {
    it('vêm em gzip quando o cliente aceita gzip', async () => {
      const res = await get('/files', 'gzip');
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-encoding']).toBe('gzip');
      const plain = JSON.parse(gunzipSync(res.rawPayload).toString('utf8'));
      expect(plain.entries.length).toBeGreaterThan(40);
    });

    it('vêm em brotli quando o cliente aceita brotli', async () => {
      const res = await get('/files', 'br');
      expect(res.headers['content-encoding']).toBe('br');
    });

    it('preferem brotli quando o cliente aceita os dois', async () => {
      const res = await get('/files', 'gzip, br');
      expect(res.headers['content-encoding']).toBe('br');
    });

    it('não vêm comprimidas sem Accept-Encoding', async () => {
      const res = await get('/files');
      expect(res.headers['content-encoding']).toBeUndefined();
      expect(res.json().entries.length).toBeGreaterThan(40);
    });

    it('respostas pequenas (< 1 KB) não são comprimidas', async () => {
      const res = await get('/files?path=nao-existe', 'gzip');
      expect(res.headers['content-encoding']).toBeUndefined();
    });
  });

  describe('ficheiros dos utilizadores', () => {
    it('/files/download não vem comprimido', async () => {
      const res = await get('/files/download?path=grande.txt', 'gzip, br');
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-encoding']).toBeUndefined();
      expect(res.headers['cache-control']).toContain('no-transform');
      expect(res.rawPayload.equals(BIG)).toBe(true);
    });

    it('/files/view não vem comprimido (nem texto nem JSON)', async () => {
      for (const name of ['grande.txt', 'grande.json']) {
        const res = await get(`/files/view?path=${name}`, 'gzip, br');
        expect(res.statusCode).toBe(200);
        expect(res.headers['content-encoding']).toBeUndefined();
        expect(Number(res.headers['content-length'])).toBe(res.rawPayload.length);
      }
    });

    it('Range no download continua a dar 206 com os bytes certos', async () => {
      const res = await get('/files/download?path=grande.txt', 'gzip, br', {
        range: 'bytes=10-109',
      });
      expect(res.statusCode).toBe(206);
      expect(res.headers['content-encoding']).toBeUndefined();
      expect(res.headers['content-range']).toBe(`bytes 10-109/${BIG.length}`);
      expect(res.rawPayload.equals(BIG.subarray(10, 110))).toBe(true);
    });

    it('Range no view continua a dar 206 com os bytes certos', async () => {
      const res = await get('/files/view?path=grande.txt', 'br', { range: 'bytes=-50' });
      expect(res.statusCode).toBe(206);
      expect(res.headers['content-encoding']).toBeUndefined();
      expect(res.rawPayload.equals(BIG.subarray(BIG.length - 50))).toBe(true);
    });
  });
});
