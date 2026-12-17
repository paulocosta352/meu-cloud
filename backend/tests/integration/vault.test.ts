import { VAULT_MAX_BLOB_BYTES } from '../../src/modules/vault/vault.service.ts';
import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart } from '../helpers/multipart.ts';
import {
  API,
  createTestApp,
  DEFAULT_PASSWORD,
  type TestContext,
  type TestUser,
} from '../helpers/test-app.ts';

describe('cofre encriptado (rotas)', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const getMeta = (who?: TestUser) => t.app.inject({ url: `${API}/vault`, headers: who?.auth });
  const putMeta = (who: TestUser | undefined, payload: unknown) =>
    t.app.inject({
      method: 'PUT',
      url: `${API}/vault`,
      headers: who?.auth,
      payload: payload as object,
    });
  const putBlob = (who: TestUser | undefined, id: string, data: Buffer | string) =>
    t.app.inject({
      method: 'PUT',
      url: `${API}/vault/blobs/${id}`,
      headers: { ...who?.auth, 'content-type': 'application/octet-stream' },
      payload: data,
    });
  const getBlob = (who: TestUser | undefined, id: string) =>
    t.app.inject({ url: `${API}/vault/blobs/${id}`, headers: who?.auth });
  const delBlob = (who: TestUser | undefined, id: string) =>
    t.app.inject({ method: 'DELETE', url: `${API}/vault/blobs/${id}`, headers: who?.auth });
  const list = (who?: TestUser) => t.app.inject({ url: `${API}/vault/blobs`, headers: who?.auth });
  const destroy = (who?: TestUser) =>
    t.app.inject({ method: 'DELETE', url: `${API}/vault`, headers: who?.auth });

  it('sem sessão devolve 401 em todas as rotas', async () => {
    expect((await getMeta()).statusCode).toBe(401);
    expect((await putMeta(undefined, { meta: {} })).statusCode).toBe(401);
    expect((await destroy()).statusCode).toBe(401);
    expect((await list()).statusCode).toBe(401);
    expect((await putBlob(undefined, 'a', 'x')).statusCode).toBe(401);
    expect((await getBlob(undefined, 'a')).statusCode).toBe(401);
    expect((await delBlob(undefined, 'a')).statusCode).toBe(401);
  });

  describe('dados do cofre', () => {
    it('sem cofre devolve vault: null', async () => {
      const res = await getMeta(ana);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ vault: null });
    });

    it('guarda e devolve os dados', async () => {
      const put = await putMeta(ana, { meta: { salt: 'abc', iterations: 5 } });
      expect(put.statusCode).toBe(200);
      expect(put.json().vault.meta).toEqual({ salt: 'abc', iterations: 5 });
      const res = await getMeta(ana);
      expect(res.json().vault).toMatchObject({ meta: { salt: 'abc', iterations: 5 } });
      expect(typeof res.json().vault.updatedAt).toBe('string');
    });

    it('sem o campo meta devolve 400', async () => {
      expect((await putMeta(ana, {})).statusCode).toBe(400);
    });

    it('ignora campos a mais (só o meta é guardado)', async () => {
      const res = await putMeta(ana, { meta: { a: 1 }, extra: 1 });
      expect(res.statusCode).toBe(200);
      expect(res.json().vault).toMatchObject({ meta: { a: 1 } });
      expect(JSON.stringify(res.json())).not.toContain('extra');
    });

    it('com meta que não é um objeto devolve 400', async () => {
      expect((await putMeta(ana, { meta: 'texto' })).statusCode).toBe(400);
    });

    it('cada pessoa só vê o seu cofre', async () => {
      await putMeta(ana, { meta: { dono: 'ana' } });
      expect((await getMeta(rui)).json()).toEqual({ vault: null });
      await putMeta(rui, { meta: { dono: 'rui' } });
      expect((await getMeta(ana)).json().vault.meta).toEqual({ dono: 'ana' });
    });
  });

  describe('blocos', () => {
    beforeEach(async () => {
      await putMeta(ana, { meta: {} });
    });

    it('o cofre conta para a quota da conta (não se enche o disco por aqui)', async () => {
      t.container.quotaService.setUserQuota(ana.user.id, 1000);
      expect((await putBlob(ana, 'a', Buffer.alloc(600))).statusCode).toBe(201);
      const over = await putBlob(ana, 'b', Buffer.alloc(600));
      expect(over.statusCode).toBe(413);
      expect(over.json().error.code).toBe('QUOTA_EXCEEDED');
      // Substituir um bloco liberta o tamanho do antigo.
      expect((await putBlob(ana, 'a', Buffer.alloc(900))).statusCode).toBe(201);
    });

    it('os ficheiros normais também contam com o que está no Cofre', async () => {
      t.container.quotaService.setUserQuota(ana.user.id, 1000);
      expect((await putBlob(ana, 'a', Buffer.alloc(900))).statusCode).toBe(201);
      const body = multipart([{ filename: 'f.bin', content: Buffer.alloc(500, 1) }]);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload?space=personal`,
        headers: { ...ana.auth, ...body.headers },
        payload: body.payload,
      });
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('QUOTA_EXCEEDED');
    });

    it('vários blocos enviados ao mesmo tempo não passam a quota juntos', async () => {
      t.container.quotaService.setUserQuota(ana.user.id, 1000);
      const results = await Promise.all(
        ['a', 'b', 'c', 'd', 'e'].map((id) => putBlob(ana, id, Buffer.alloc(300))),
      );
      const ok = results.filter((r) => r.statusCode === 201).length;
      expect(ok).toBe(3);
      expect(results.filter((r) => r.statusCode === 413)).toHaveLength(2);
      const dir = path.join(t.container.layout.root, 'vaults', String(ana.user.id));
      const total = fs
        .readdirSync(dir)
        .reduce((n, f) => n + fs.statSync(path.join(dir, f)).size, 0);
      expect(total).toBeLessThanOrEqual(1000);
    });

    it('PUT devolve 201 com id e tamanho', async () => {
      const res = await putBlob(ana, 'abc', Buffer.from([1, 2, 3, 4]));
      expect(res.statusCode).toBe(201);
      expect(res.json()).toEqual({ id: 'abc', size: 4 });
    });

    it('GET devolve exatamente os mesmos bytes', async () => {
      const data = Buffer.from(Array.from({ length: 1000 }, (_, i) => i % 256));
      await putBlob(ana, 'abc', data);
      const res = await getBlob(ana, 'abc');
      expect(res.statusCode).toBe(200);
      expect(res.rawPayload.equals(data)).toBe(true);
    });

    it('GET aceita pedidos por intervalo de bytes', async () => {
      await putBlob(ana, 'abc', 'abcdefghij');
      const res = await t.app.inject({
        url: `${API}/vault/blobs/abc`,
        headers: { ...ana.auth, range: 'bytes=2-4' },
      });
      expect(res.statusCode).toBe(206);
      expect(res.payload).toBe('cde');
    });

    it('a lista mostra os blocos com tamanho', async () => {
      await putBlob(ana, 'a', 'xx');
      await putBlob(ana, 'b', 'xxx');
      const res = await list(ana);
      expect(res.statusCode).toBe(200);
      expect(
        res.json().blobs.sort((x: { id: string }, y: { id: string }) => x.id.localeCompare(y.id)),
      ).toEqual([
        { id: 'a', size: 2 },
        { id: 'b', size: 3 },
      ]);
    });

    it('DELETE apaga o bloco (204) e depois GET dá 404', async () => {
      await putBlob(ana, 'abc', 'x');
      expect((await delBlob(ana, 'abc')).statusCode).toBe(204);
      expect((await getBlob(ana, 'abc')).statusCode).toBe(404);
      expect((await list(ana)).json().blobs).toEqual([]);
    });

    it('GET de um bloco que não existe dá 404', async () => {
      expect((await getBlob(ana, 'nada')).statusCode).toBe(404);
    });

    it('um id inválido dá 400', async () => {
      expect((await putBlob(ana, 'a.b', 'x')).statusCode).toBe(400);
      expect((await getBlob(ana, 'a%20b')).statusCode).toBe(400);
      expect((await putBlob(ana, 'a'.repeat(65), 'x')).statusCode).toBe(400);
    });

    it('sem cofre criado o PUT dá 404 VAULT_NOT_FOUND', async () => {
      const res = await putBlob(rui, 'abc', 'x');
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('VAULT_NOT_FOUND');
    });

    it('um bloco acima do limite dá 413 e não fica nada no disco', async () => {
      // Em produção o limite é de 4 GB; aqui um limite pequeno testa a mesma regra.
      const max = 1024 * 1024;
      const small = await createTestApp({}, { vaultMaxBytes: max });
      try {
        const eva = await small.createUser('eva');
        await small.app.inject({
          method: 'PUT',
          url: `${API}/vault`,
          headers: eva.auth,
          payload: { meta: {} },
        });
        const res = await small.app.inject({
          method: 'PUT',
          url: `${API}/vault/blobs/grande`,
          headers: { ...eva.auth, 'content-type': 'application/octet-stream' },
          payload: Buffer.alloc(max + 1),
        });
        expect(res.statusCode).toBe(413);
        const left = await small.app.inject({ url: `${API}/vault/blobs`, headers: eva.auth });
        expect(left.json().blobs).toEqual([]);
      } finally {
        await small.close();
      }
    });

    it('o limite de produção é de 4 GB por ficheiro (mais a encriptação)', () => {
      expect(VAULT_MAX_BLOB_BYTES).toBeGreaterThan(4 * 1024 ** 3);
    });

    describe('limite de tamanho', () => {
      /** App à parte com um limite pequeno (o de produção, 4 GB, não se testa a sério). */
      const withLimit = async (max: number) => {
        const small = await createTestApp({}, { vaultMaxBytes: max });
        const eva = await small.createUser('eva');
        await small.app.inject({
          method: 'PUT',
          url: `${API}/vault`,
          headers: eva.auth,
          payload: { meta: {} },
        });
        const put = (id: string, data: Buffer) =>
          small.app.inject({
            method: 'PUT',
            url: `${API}/vault/blobs/${id}`,
            headers: { ...eva.auth, 'content-type': 'application/octet-stream' },
            payload: data,
          });
        return { small, eva, put };
      };

      it('um bloco com exatamente o limite é aceite (201)', async () => {
        const max = 4096;
        const { small, put } = await withLimit(max);
        try {
          const res = await put('exato', Buffer.alloc(max, 7));
          expect(res.statusCode).toBe(201);
          expect(res.json()).toEqual({ id: 'exato', size: max });
        } finally {
          await small.close();
        }
      });

      it('um limite maior do que 1 MB não é travado pelo limite normal do servidor', async () => {
        // O limite por defeito dos pedidos é 1 MB: os blocos do cofre vão em stream e passam.
        const max = 3 * 1024 * 1024;
        const { small, put } = await withLimit(max);
        try {
          const res = await put('grande', Buffer.alloc(2 * 1024 * 1024 + 5, 1));
          expect(res.statusCode).toBe(201);
          expect(res.json().size).toBe(2 * 1024 * 1024 + 5);
        } finally {
          await small.close();
        }
      });

      it('1 byte acima do limite dá 413 FILE_TOO_LARGE', async () => {
        const max = 4096;
        const { small, put } = await withLimit(max);
        try {
          const res = await put('grande', Buffer.alloc(max + 1));
          expect(res.statusCode).toBe(413);
          expect(res.json().error.code).toBe('FILE_TOO_LARGE');
        } finally {
          await small.close();
        }
      });

      it('um envio recusado não estraga o bloco que já existia', async () => {
        const max = 4096;
        const { small, eva, put } = await withLimit(max);
        try {
          await put('abc', Buffer.from('original'));
          expect((await put('abc', Buffer.alloc(max + 1))).statusCode).toBe(413);
          const res = await small.app.inject({
            url: `${API}/vault/blobs/abc`,
            headers: eva.auth,
          });
          expect(res.payload).toBe('original');
        } finally {
          await small.close();
        }
      });

      it('o limite vale para cada bloco, não para o cofre todo', async () => {
        const max = 4096;
        const { small, put } = await withLimit(max);
        try {
          expect((await put('a', Buffer.alloc(max))).statusCode).toBe(201);
          expect((await put('b', Buffer.alloc(max))).statusCode).toBe(201);
        } finally {
          await small.close();
        }
      });

      it('o limite de produção cobre um ficheiro de 4 GB encriptado aos bocados de 1 MB', () => {
        // Formato da app: 8 bytes de cabeçalho + (nonce 12 + etiqueta 16) por bocado + dados.
        const encrypted4Gb = 8 + 4096 * 28 + 4 * 1024 ** 3;
        expect(VAULT_MAX_BLOB_BYTES).toBeGreaterThanOrEqual(encrypted4Gb);
        // ...mas continua a ser um limite: não deixa passar muito mais do que isso.
        expect(VAULT_MAX_BLOB_BYTES).toBeLessThan(4 * 1024 ** 3 + 1024 ** 2);
      });

      it('sem override a app usa o limite de produção', () => {
        const service = t.container.vaultService as unknown as { maxBlobBytes: number };
        expect(service.maxBlobBytes).toBe(VAULT_MAX_BLOB_BYTES);
      });

      it('com override a app usa o limite dado', async () => {
        const { small } = await withLimit(1234);
        try {
          const service = small.container.vaultService as unknown as { maxBlobBytes: number };
          expect(service.maxBlobBytes).toBe(1234);
        } finally {
          await small.close();
        }
      });
    });

    it('uma pessoa não lê nem apaga os blocos de outra', async () => {
      await putMeta(rui, { meta: {} });
      await putBlob(ana, 'abc', 'segredo');
      expect((await getBlob(rui, 'abc')).statusCode).toBe(404);
      expect((await list(rui)).json().blobs).toEqual([]);
      await delBlob(rui, 'abc');
      expect((await getBlob(ana, 'abc')).payload).toBe('segredo');
    });

    it('os blocos do cofre não aparecem nos ficheiros pessoais', async () => {
      await putBlob(ana, 'abc', 'segredo');
      const res = await t.app.inject({ url: `${API}/files`, headers: ana.auth });
      expect(JSON.stringify(res.json())).not.toContain('abc');
    });
  });

  describe('apagar o cofre', () => {
    it('apaga os dados e os blocos (204)', async () => {
      await putMeta(ana, { meta: {} });
      await putBlob(ana, 'abc', 'x');
      expect((await destroy(ana)).statusCode).toBe(204);
      expect((await getMeta(ana)).json()).toEqual({ vault: null });
      expect((await list(ana)).json().blobs).toEqual([]);
      expect(fs.existsSync(path.join(t.storageDir, 'vaults', String(ana.user.id)))).toBe(false);
    });

    it('não toca no cofre de outra pessoa', async () => {
      await putMeta(ana, { meta: {} });
      await putMeta(rui, { meta: { fica: true } });
      await putBlob(rui, 'abc', 'x');
      await destroy(ana);
      expect((await getMeta(rui)).json().vault.meta).toEqual({ fica: true });
      expect((await list(rui)).json().blobs).toHaveLength(1);
    });

    it('sem cofre também dá 204', async () => {
      expect((await destroy(ana)).statusCode).toBe(204);
    });
  });

  it('apagar a conta apaga a pasta vaults/<id> e os dados do cofre', async () => {
    await putMeta(ana, { meta: {} });
    await putBlob(ana, 'abc', 'x');
    const dir = path.join(t.storageDir, 'vaults', String(ana.user.id));
    expect(fs.existsSync(dir)).toBe(true);
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/auth/delete-account`,
      headers: ana.auth,
      payload: { currentPassword: DEFAULT_PASSWORD },
    });
    expect(res.statusCode).toBe(204);
    expect(fs.existsSync(dir)).toBe(false);
    const row = t.container.db.prepare('SELECT COUNT(*) AS n FROM vaults').get() as { n: number };
    expect(row.n).toBe(0);
  });
});
