import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('links públicos', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    const dir = t.container.layout.userDir(ana.user.id);
    for (const [rel, content] of [
      ['Férias/praia.jpg', 'foto'],
      ['Férias/2024/mar.txt', 'onda'],
      ['segredo.txt', 'não partilhar'],
      ['nota.txt', 'olá'],
    ]) {
      fs.mkdirSync(path.join(dir, path.dirname(rel!)), { recursive: true });
      fs.writeFileSync(path.join(dir, rel!), content!);
    }
  });
  afterEach(() => t.close());

  const create = (who: TestUser, body: object, space = 'personal') =>
    t.app.inject({
      method: 'POST',
      url: `${API}/links?space=${space}`,
      headers: who.auth,
      payload: body,
    });
  const pub = (url: string, method: 'GET' | 'POST' = 'GET', payload?: object) =>
    t.app.inject({ method, url: `${API}/public/${url}`, payload });
  const tokenFor = async (body: object) => (await create(ana, body)).json().link.token as string;

  it('criar um link de pasta: devolve o token e fica na lista do dono', async () => {
    const res = await create(ana, { path: 'Férias' });
    expect(res.statusCode).toBe(201);
    const link = res.json().link;
    expect(link).toMatchObject({
      path: 'Férias',
      name: 'Férias',
      type: 'folder',
      hasPassword: false,
      space: 'personal',
    });
    expect(link.token).toMatch(/^\d+\.[\w-]{32}$/);
    // Expires in 7 days by default.
    const days = (Date.parse(link.expiresAt) - Date.parse(link.createdAt)) / 86_400_000;
    expect(days).toBeCloseTo(7);

    const mine = await t.app.inject({ method: 'GET', url: `${API}/links`, headers: ana.auth });
    expect(mine.json().links.map((l: { token: string }) => l.token)).toEqual([link.token]);
    // The token isn't stored in the DB: it is derived.
    const row = t.container.db.prepare('SELECT * FROM share_links').get() as object;
    expect(JSON.stringify(row)).not.toContain(link.token.split('.')[1]);
  });

  it('validade: sem fim (null) ou 1/7/30 dias; outros valores são recusados', async () => {
    expect(
      (await create(ana, { path: 'nota.txt', expiresInDays: null })).json().link.expiresAt,
    ).toBeNull();
    expect((await create(ana, { path: 'nota.txt', expiresInDays: 3 })).statusCode).toBe(400);
  });

  it('não dá para partilhar o que não existe nem a raiz', async () => {
    expect((await create(ana, { path: 'nada.txt' })).json().error.code).toBe('FILE_NOT_FOUND');
    expect((await create(ana, { path: '/' })).json().error.code).toBe('INVALID_PATH');
  });

  describe('quem abre o link (sem sessão)', () => {
    it('vê a pasta e as subpastas, com caminhos relativos à pasta partilhada', async () => {
      const token = await tokenFor({ path: 'Férias' });
      const info = (await pub(token)).json();
      expect(info).toMatchObject({ name: 'Férias', type: 'folder', needsPassword: false });

      const root = (await pub(`${token}/files`)).json();
      expect(root.path).toBe('');
      expect(root.entries.map((e: { path: string }) => e.path)).toEqual(['2024', 'praia.jpg']);
      const sub = (await pub(`${token}/files?path=2024`)).json();
      expect(sub.entries.map((e: { path: string }) => e.path)).toEqual(['2024/mar.txt']);
    });

    it('descarrega e vê ficheiros da pasta (com Range)', async () => {
      const token = await tokenFor({ path: 'Férias' });
      const dl = await pub(`${token}/download?path=praia.jpg`);
      expect(dl.statusCode).toBe(200);
      expect(dl.body).toBe('foto');
      expect(dl.headers['content-disposition']).toContain('attachment');
      const view = await t.app.inject({
        method: 'GET',
        url: `${API}/public/${token}/view?path=2024/mar.txt`,
        headers: { range: 'bytes=1-2' },
      });
      expect(view.statusCode).toBe(206);
      expect(view.body).toBe('nd');
    });

    it('não consegue sair da pasta partilhada com ../', async () => {
      const token = await tokenFor({ path: 'Férias' });
      const res = await pub(`${token}/download?path=../segredo.txt`);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_PATH');
    });

    it('link de um ficheiro: só esse ficheiro', async () => {
      const token = await tokenFor({ path: 'nota.txt' });
      expect((await pub(token)).json()).toMatchObject({ name: 'nota.txt', type: 'file', size: 4 });
      expect((await pub(`${token}/download`)).body).toBe('olá');
      expect((await pub(`${token}/download?path=x`)).statusCode).toBe(400);
      expect((await pub(`${token}/files`)).json().error.code).toBe('NOT_A_FOLDER');
    });

    it('token falsificado ou de um link revogado: 404', async () => {
      const token = await tokenFor({ path: 'nota.txt' });
      const [id] = token.split('.');
      expect((await pub(`${id}.${'A'.repeat(32)}`)).json().error.code).toBe('LINK_NOT_FOUND');
      expect((await pub('lixo')).statusCode).toBe(404);

      const linkId = Number(id);
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/links/${linkId}`,
        headers: ana.auth,
      });
      expect(del.statusCode).toBe(204);
      expect((await pub(token)).statusCode).toBe(404);
    });

    it('expira na data escolhida', async () => {
      const token = await tokenFor({ path: 'nota.txt', expiresInDays: 1 });
      vi.useFakeTimers({ now: Date.now() + 2 * 86_400_000, toFake: ['Date'] });
      try {
        expect((await pub(token)).json().error.code).toBe('LINK_NOT_FOUND');
        expect(t.container.linksService.purgeExpired()).toBe(1);
      } finally {
        vi.useRealTimers();
      }
    });

    it('o item mudou de nome ou foi apagado: o link deixa de funcionar', async () => {
      const token = await tokenFor({ path: 'nota.txt' });
      fs.rmSync(path.join(t.container.layout.userDir(ana.user.id), 'nota.txt'));
      expect((await pub(token)).json().error.code).toBe('LINK_NOT_FOUND');
    });
  });

  describe('com password', () => {
    it('sem a password só se sabe que é preciso; com ela, acesso de 1 h só a este link', async () => {
      const token = await tokenFor({ path: 'Férias', password: 'gato123' });
      expect((await pub(token)).json()).toEqual({
        needsPassword: true,
        expiresAt: expect.any(String),
      });
      expect((await pub(`${token}/files`)).json().error.code).toBe('LINK_PASSWORD_REQUIRED');

      const wrong = await pub(`${token}/unlock`, 'POST', { password: 'cão' });
      expect(wrong.statusCode).toBe(401);
      expect(wrong.json().error.code).toBe('LINK_PASSWORD_WRONG');

      const ok = await pub(`${token}/unlock`, 'POST', { password: 'gato123' });
      const { access } = ok.json();
      expect((await pub(`${token}?access=${access}`)).json().name).toBe('Férias');
      expect((await pub(`${token}/files?access=${access}`)).statusCode).toBe(200);

      // The access token doesn't work for another link or as an API session.
      const other = await tokenFor({ path: 'nota.txt', password: 'x' });
      expect((await pub(`${other}/download?access=${access}`)).statusCode).toBe(401);
      const asSession = await t.app.inject({
        method: 'GET',
        url: `${API}/files`,
        headers: { authorization: `Bearer ${access}` },
      });
      expect(asSession.statusCode).toBe(401);
    });
  });

  describe('dono e permissões', () => {
    it('outra pessoa não pode revogar o meu link; o admin pode', async () => {
      const id = (await create(ana, { path: 'nota.txt' })).json().link.id;
      const byRui = await t.app.inject({
        method: 'DELETE',
        url: `${API}/links/${id}`,
        headers: rui.auth,
      });
      expect(byRui.json().error.code).toBe('LINK_NOT_FOUND');
      const admin = await t.createUser('chefe', 'admin');
      const byAdmin = await t.app.inject({
        method: 'DELETE',
        url: `${API}/links/${id}`,
        headers: admin.auth,
      });
      expect(byAdmin.statusCode).toBe(204);
    });

    it('cada um só vê os seus links', async () => {
      await create(ana, { path: 'nota.txt' });
      const mine = await t.app.inject({ method: 'GET', url: `${API}/links`, headers: rui.auth });
      expect(mine.json().links).toEqual([]);
    });

    it('o link de um ficheiro pessoal mostra o ficheiro do dono, não de quem o abre', async () => {
      fs.mkdirSync(t.container.layout.userDir(rui.user.id), { recursive: true });
      fs.writeFileSync(path.join(t.container.layout.userDir(rui.user.id), 'nota.txt'), 'do rui');
      const token = await tokenFor({ path: 'nota.txt' });
      expect((await pub(`${token}/download`)).body).toBe('olá');
    });

    it('criar exige sessão', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/links`,
        payload: { path: 'x' },
      });
      expect(res.statusCode).toBe(401);
    });
  });
});
