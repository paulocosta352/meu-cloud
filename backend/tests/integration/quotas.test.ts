import fs from 'node:fs';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart, type MultipartFile } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const MB = 1024 * 1024;

describe('quotas', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });
  afterEach(() => t.close());

  const upload = (who: TestUser, files: MultipartFile[], space = 'personal') => {
    const body = multipart(files);
    return t.app.inject({
      method: 'POST',
      url: `${API}/files/upload?space=${space}`,
      headers: { ...who.auth, ...body.headers },
      payload: body.payload,
    });
  };
  const file = (bytes: number, filename = 'f.bin'): MultipartFile => ({
    filename,
    content: Buffer.alloc(bytes, 1),
  });
  const setUserQuota = (who: TestUser, id: number, quotaBytes: number | null) =>
    t.app.inject({
      method: 'PUT',
      url: `${API}/users/${id}/quota`,
      headers: who.auth,
      payload: { quotaBytes },
    });
  const setCloudQuota = (who: TestUser, quotaBytes: number | null) =>
    t.app.inject({
      method: 'PUT',
      url: `${API}/admin/storage/quota`,
      headers: who.auth,
      payload: { quotaBytes },
    });
  const storage = (who: TestUser, query = '') =>
    t.app.inject({ url: `${API}/storage${query}`, headers: who.auth });
  /** Ficheiros (incluindo temporários .part) que ficaram no disco num espaço. */
  const filesOnDisk = (dir: string) => (fs.existsSync(dir) ? fs.readdirSync(dir) : []);

  describe('definir quotas (admin)', () => {
    it('admin define e remove a quota de um utilizador; aparece em /storage', async () => {
      const res = await setUserQuota(admin, ana.user.id, 5 * MB);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ id: ana.user.id, quotaBytes: 5 * MB });
      expect((await storage(ana)).json().me.quotaBytes).toBe(5 * MB);

      await setUserQuota(admin, ana.user.id, null);
      expect((await storage(ana)).json().me.quotaBytes).toBeNull();
    });

    it('admin define a quota da cloud; aparece em /storage para todos', async () => {
      expect((await setCloudQuota(admin, 10 * MB)).statusCode).toBe(200);
      expect((await storage(ana)).json().cloud.quotaBytes).toBe(10 * MB);
      await setCloudQuota(admin, null);
      expect((await storage(ana)).json().cloud.quotaBytes).toBeNull();
    });

    it('utilizador normal não pode definir quotas', async () => {
      expect((await setUserQuota(ana, ana.user.id, 1)).statusCode).toBe(403);
      expect((await setCloudQuota(ana, 1)).statusCode).toBe(403);
    });

    it('utilizador inexistente -> 404', async () => {
      const res = await setUserQuota(admin, 999, 1);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('USER_NOT_FOUND');
    });

    it('valores inválidos -> 400', async () => {
      expect((await setUserQuota(admin, ana.user.id, -1)).statusCode).toBe(400);
      expect((await setCloudQuota(admin, 1.5)).statusCode).toBe(400);
    });
  });

  describe('quota do utilizador', () => {
    it('envio dentro da quota é aceite', async () => {
      await setUserQuota(admin, ana.user.id, 1000);
      expect((await upload(ana, [file(600)])).statusCode).toBe(201);
    });

    it('envio que claramente não cabe é recusado logo (Content-Length)', async () => {
      await setUserQuota(admin, ana.user.id, 1000);
      const res = await upload(ana, [file(200 * 1024)]);
      expect(res.statusCode).toBe(413);
      expect(res.json().error).toMatchObject({
        code: 'QUOTA_EXCEEDED',
        message: 'Sem espaço: atingiste a tua quota de armazenamento',
        details: { limitedBy: 'user' },
      });
      expect(filesOnDisk(t.container.layout.userDir(ana.user.id))).toEqual([]);
    });

    it('limite exato aplicado durante o envio; não fica nenhum ficheiro temporário', async () => {
      // 1500 bytes passam a verificação do Content-Length (folga do multipart),
      // mas o limitador corta o envio ao passar dos 1000.
      await setUserQuota(admin, ana.user.id, 1000);
      const res = await upload(ana, [file(1500)]);
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('QUOTA_EXCEEDED');
      expect(filesOnDisk(t.container.layout.userDir(ana.user.id))).toEqual([]);
    });

    it('a quota conta com o que já foi enviado antes', async () => {
      await setUserQuota(admin, ana.user.id, 1000);
      expect((await upload(ana, [file(700, 'a.bin')])).statusCode).toBe(201);
      const res = await upload(ana, [file(400, 'b.bin')]);
      expect(res.statusCode).toBe(413);
    });

    it('a quota aplica-se ao total de vários ficheiros no mesmo envio', async () => {
      await setUserQuota(admin, ana.user.id, 1000);
      const res = await upload(ana, [file(600, 'a.bin'), file(600, 'b.bin')]);
      expect(res.statusCode).toBe(413);
    });

    it('apagar liberta espaço para novos envios', async () => {
      await setUserQuota(admin, ana.user.id, 1000);
      await upload(ana, [file(700, 'a.bin')]);
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/files?path=a.bin`,
        headers: ana.auth,
      });
      expect(del.statusCode).toBe(204);
      expect((await upload(ana, [file(700, 'b.bin')])).statusCode).toBe(201);
    });

    it('não se aplica ao espaço partilhado', async () => {
      await setUserQuota(admin, ana.user.id, 10);
      expect((await upload(ana, [file(500)], 'shared')).statusCode).toBe(201);
    });
  });

  describe('quota da cloud', () => {
    it('aplica-se ao espaço partilhado e soma todos os utilizadores', async () => {
      await setCloudQuota(admin, 1000);
      expect((await upload(admin, [file(600)])).statusCode).toBe(201);
      const res = await upload(ana, [file(600)], 'shared');
      expect(res.statusCode).toBe(413);
      expect(res.json().error).toMatchObject({
        message: 'Sem espaço: a quota de armazenamento da cloud foi atingida',
        details: { limitedBy: 'cloud' },
      });
    });

    it('decide o limite mais apertado entre a cloud e o utilizador', async () => {
      await setCloudQuota(admin, 500);
      await setUserQuota(admin, ana.user.id, 5000);
      const res = await upload(ana, [file(800)]);
      expect(res.json().error.details).toEqual({ limitedBy: 'cloud' });
    });
  });

  describe('cache do uso', () => {
    it('/storage reflete os envios sem recalcular', async () => {
      await storage(ana); // preenche a cache
      await upload(ana, [file(300)]);
      expect((await storage(ana)).json().me).toMatchObject({ bytes: 300, files: 1 });
    });

    it('refresh=true recalcula (apanha ficheiros copiados diretamente para o disco)', async () => {
      await storage(ana);
      fs.mkdirSync(t.container.layout.userDir(ana.user.id), { recursive: true });
      fs.writeFileSync(`${t.container.layout.userDir(ana.user.id)}/externo.txt`, '1234');
      expect((await storage(ana)).json().me.bytes).toBe(0); // ainda da cache
      expect((await storage(ana, '?refresh=true')).json().me.bytes).toBe(4);
    });

    it('pastas de utilizadores removidos (ficheiros mantidos) contam para a cloud', async () => {
      await upload(ana, [file(100)]);
      await t.app.inject({
        method: 'DELETE',
        url: `${API}/users/${ana.user.id}`,
        headers: admin.auth,
      });
      const body = (await storage(admin)).json();
      expect(body.cloud.usedBytes).toBe(100);
      expect(body.users).toHaveLength(1);
    });
  });
});
