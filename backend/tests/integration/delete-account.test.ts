import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import {
  API,
  createTestApp,
  DEFAULT_PASSWORD,
  type TestContext,
  type TestUser,
} from '../helpers/test-app.ts';

describe('apagar a própria conta', () => {
  let t: TestContext;
  let ana: TestUser;
  let admin: TestUser;

  const del = (who: TestUser | undefined, currentPassword: string) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/auth/delete-account`,
      headers: who?.auth,
      payload: { currentPassword },
    });

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });
  afterEach(() => t.close());

  it('apaga a conta e os ficheiros pessoais; o partilhado fica', async () => {
    const mine = path.join(t.container.layout.userDir(ana.user.id), 'a.txt');
    fs.mkdirSync(path.dirname(mine), { recursive: true });
    fs.writeFileSync(mine, 'x');
    const shared = path.join(t.container.layout.sharedDir, 'comum.txt');
    fs.writeFileSync(shared, 'y');
    await t.app.inject({
      method: 'POST',
      url: `${API}/favorites?path=a.txt`,
      headers: ana.auth,
    });

    expect((await del(ana, DEFAULT_PASSWORD)).statusCode).toBe(204);
    expect(fs.existsSync(t.container.layout.userDir(ana.user.id))).toBe(false);
    expect(fs.existsSync(shared)).toBe(true);
    expect(t.container.usersRepository.findById(ana.user.id)).toBeUndefined();
    const favs = t.container.db.prepare('SELECT COUNT(*) AS n FROM favorites').get() as {
      n: number;
    };
    expect(favs.n).toBe(0);

    // The session stops working and the username can no longer sign in.
    const me = await t.app.inject({ method: 'GET', url: `${API}/auth/me`, headers: ana.auth });
    expect(me.statusCode).toBe(401);
    const login = await t.app.inject({
      method: 'POST',
      url: `${API}/auth/login`,
      payload: { username: 'ana', password: DEFAULT_PASSWORD },
    });
    expect(login.statusCode).toBe(401);
  });

  it('password errada: não apaga nada', async () => {
    const res = await del(ana, 'errada-123');
    expect(res.statusCode).toBe(401);
    expect(res.json().error.code).toBe('INVALID_CURRENT_PASSWORD');
    expect(t.container.usersRepository.findById(ana.user.id)).toBeDefined();
  });

  it('exige sessão iniciada', async () => {
    expect((await del(undefined, DEFAULT_PASSWORD)).statusCode).toBe(401);
  });

  it('o único admin não se pode apagar; havendo outro, pode', async () => {
    const res = await del(admin, DEFAULT_PASSWORD);
    expect(res.statusCode).toBe(409);
    expect(res.json().error.code).toBe('LAST_ADMIN');

    const chefe = await t.createUser('chefe', 'admin');
    expect((await del(chefe, DEFAULT_PASSWORD)).statusCode).toBe(204);
    expect((await del(admin, DEFAULT_PASSWORD)).json().error.code).toBe('LAST_ADMIN');
  });

  describe('o que a conta deixa para trás', () => {
    const post = (who: TestUser, url: string, payload?: object) =>
      t.app.inject({ method: 'POST', url: `${API}${url}`, headers: who.auth, payload });
    const count = (table: string) =>
      (t.container.db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get() as { n: number }).n;
    const write = (dir: string, rel: string) => {
      const full = path.join(dir, rel);
      fs.mkdirSync(path.dirname(full), { recursive: true });
      fs.writeFileSync(full, 'x');
    };
    let rui: TestUser;

    beforeEach(async () => {
      rui = await t.createUser('rui');
      write(t.container.layout.userDir(ana.user.id), 'Família/foto.jpg');
      write(t.container.layout.userDir(rui.user.id), 'rui.txt');
    });

    it('os links públicos da conta deixam de funcionar; os dos outros ficam', async () => {
      const mine = (await post(ana, '/links', { path: 'Família' })).json().link.token as string;
      const other = (await post(rui, '/links', { path: 'rui.txt' })).json().link.token as string;
      expect(count('share_links')).toBe(2);

      await del(ana, DEFAULT_PASSWORD);

      expect(count('share_links')).toBe(1);
      const gone = await t.app.inject({ url: `${API}/public/${mine}` });
      expect(gone.statusCode).toBe(404);
      const kept = await t.app.inject({ url: `${API}/public/${other}` });
      expect(kept.statusCode).toBe(200);
    });

    it('pastas partilhadas pela conta (e com a conta) desaparecem das duas pontas', async () => {
      await post(ana, '/shares', { path: 'Família', username: 'rui' });
      write(t.container.layout.userDir(rui.user.id), 'Rui/a.txt');
      await post(rui, '/shares', { path: 'Rui', username: 'ana' });
      expect(count('folder_shares')).toBe(2);

      await del(ana, DEFAULT_PASSWORD);

      expect(count('folder_shares')).toBe(0);
      const incoming = await t.app.inject({
        url: `${API}/shares/incoming`,
        headers: rui.auth,
      });
      expect(incoming.json().shares).toEqual([]);
    });

    it('o Lixo pessoal vai-se: registos e pastas em trash/ ficam órfãos e são limpos', async () => {
      await t.app.inject({
        method: 'DELETE',
        url: `${API}/files?path=Fam%C3%ADlia`,
        headers: ana.auth,
      });
      const [item] = t.container.db.prepare('SELECT id FROM trash_items').all() as { id: number }[];
      const trashDir = path.join(t.container.layout.trashDir, String(item!.id));
      expect(fs.existsSync(trashDir)).toBe(true);

      await del(ana, DEFAULT_PASSWORD);

      expect(count('trash_items')).toBe(0);
      await t.container.trashService.purgeExpired();
      expect(fs.existsSync(trashDir)).toBe(false);
    });

    it('o Lixo pessoal dos outros não é tocado pela limpeza', async () => {
      await t.app.inject({ method: 'DELETE', url: `${API}/files?path=rui.txt`, headers: rui.auth });
      const [item] = t.container.db.prepare('SELECT id FROM trash_items').all() as { id: number }[];
      await del(ana, DEFAULT_PASSWORD);
      await t.container.trashService.purgeExpired();
      expect(fs.existsSync(path.join(t.container.layout.trashDir, String(item!.id)))).toBe(true);
      expect(count('trash_items')).toBe(1);
    });

    it('o que apagou do espaço partilhado fica no Lixo partilhado', async () => {
      write(t.container.layout.sharedDir, 'comum.txt');
      await t.app.inject({
        method: 'DELETE',
        url: `${API}/files?space=shared&path=comum.txt`,
        headers: ana.auth,
      });

      await del(ana, DEFAULT_PASSWORD);

      const list = await t.app.inject({
        url: `${API}/trash?space=shared`,
        headers: rui.auth,
      });
      expect(list.json().items.map((i: { name: string }) => i.name)).toEqual(['comum.txt']);
    });

    it('envios por acabar são removidos com a conta', async () => {
      const created = await post(ana, '/uploads', { path: '', name: 'a.bin', size: 10 });
      expect(created.statusCode).toBe(201);
      expect(count('uploads')).toBe(1);
      await del(ana, DEFAULT_PASSWORD);
      expect(count('uploads')).toBe(0);
    });

    it('o nome da conta apagada pode ser usado de novo, com pasta nova e vazia', async () => {
      await del(ana, DEFAULT_PASSWORD);
      const nova = await t.createUser('ana');
      expect(nova.user.id).not.toBe(ana.user.id);
      const list = await t.app.inject({ url: `${API}/files`, headers: nova.auth });
      expect(list.json().entries).toEqual([]);
    });

    it('pedido sem currentPassword: 400 e a conta fica', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/delete-account`,
        headers: ana.auth,
        payload: {},
      });
      expect(res.statusCode).toBe(400);
      expect(t.container.usersRepository.findById(ana.user.id)).toBeDefined();
    });

    it('apagar duas vezes: o segundo pedido já não tem sessão válida', async () => {
      expect((await del(ana, DEFAULT_PASSWORD)).statusCode).toBe(204);
      expect((await del(ana, DEFAULT_PASSWORD)).statusCode).toBe(401);
    });
  });
});
