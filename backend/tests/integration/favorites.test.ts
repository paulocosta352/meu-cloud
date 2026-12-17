import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('favoritos e recentes', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  const write = (rel: string, content: string, minutesAgo: number, dir = anaDir()) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    const when = new Date(Date.now() - minutesAgo * 60_000);
    fs.utimesSync(full, when, when);
  };
  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const req = (who: TestUser, method: 'GET' | 'POST' | 'DELETE', url: string) =>
    t.app.inject({ method, url: `${API}${url}`, headers: who.auth });

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    write('velho.txt', 'a', 600);
    write('Fotos/2024/novo.jpg', 'b', 1);
    write('Fotos/meio.jpg', 'c', 60);
    write('Fotos/envio.part', 'x', 0);
  });
  afterEach(() => t.close());

  describe('recentes', () => {
    it('os ficheiros de todo o espaço, do mais recente para o mais antigo (sem pastas)', async () => {
      const res = await req(ana, 'GET', '/files/recent');
      expect(res.statusCode).toBe(200);
      expect(res.json().entries.map((e: { path: string }) => e.path)).toEqual([
        'Fotos/2024/novo.jpg',
        'Fotos/meio.jpg',
        'velho.txt',
      ]);
    });

    it('no máximo 50', async () => {
      for (let i = 0; i < 60; i++) write(`muitos/f${i}.txt`, 'x', i);
      const res = await req(ana, 'GET', '/files/recent');
      expect(res.json().entries).toHaveLength(50);
      expect(res.json().entries[0].path).toBe('muitos/f0.txt');
    });

    it('cada um vê os do seu espaço; o partilhado é de todos', async () => {
      expect((await req(rui, 'GET', '/files/recent')).json().entries).toEqual([]);
      write('comum.txt', 'z', 5, t.container.layout.sharedDir);
      const shared = (await req(rui, 'GET', '/files/recent?space=shared')).json().entries;
      expect(shared.map((e: { path: string }) => e.path)).toEqual(['comum.txt']);
    });
  });

  describe('favoritos', () => {
    it('marcar, listar (mais recentes primeiro) e desmarcar', async () => {
      expect((await req(ana, 'POST', '/favorites?path=velho.txt')).statusCode).toBe(201);
      const res = await req(ana, 'POST', '/favorites?path=Fotos');
      expect(res.json().favorite).toMatchObject({
        space: 'personal',
        entry: { name: 'Fotos', type: 'folder' },
      });
      // Marking twice doesn't duplicate.
      await req(ana, 'POST', '/favorites?path=Fotos');

      const list = (await req(ana, 'GET', '/favorites')).json().favorites;
      expect(list.map((f: { entry: { path: string } }) => f.entry.path).sort()).toEqual([
        'Fotos',
        'velho.txt',
      ]);

      expect((await req(ana, 'DELETE', '/favorites?path=Fotos')).statusCode).toBe(204);
      const after = (await req(ana, 'GET', '/favorites')).json().favorites;
      expect(after.map((f: { entry: { path: string } }) => f.entry.path)).toEqual(['velho.txt']);
    });

    it('são de cada pessoa', async () => {
      await req(ana, 'POST', '/favorites?path=velho.txt');
      expect((await req(rui, 'GET', '/favorites')).json().favorites).toEqual([]);
    });

    it('item apagado ou com outro nome: sai dos favoritos sozinho', async () => {
      await req(ana, 'POST', '/favorites?path=velho.txt');
      fs.renameSync(path.join(anaDir(), 'velho.txt'), path.join(anaDir(), 'novo-nome.txt'));
      expect((await req(ana, 'GET', '/favorites')).json().favorites).toEqual([]);
      const rows = t.container.db.prepare('SELECT COUNT(*) AS n FROM favorites').get() as {
        n: number;
      };
      expect(rows.n).toBe(0);
    });

    it('erros: não existe, raiz, ../', async () => {
      expect((await req(ana, 'POST', '/favorites?path=nada')).json().error.code).toBe(
        'FILE_NOT_FOUND',
      );
      expect((await req(ana, 'POST', '/favorites?path=.')).json().error.code).toBe('INVALID_PATH');
      expect((await req(ana, 'POST', '/favorites?path=../x')).json().error.code).toBe(
        'INVALID_PATH',
      );
    });

    it('no espaço partilhado', async () => {
      write('comum.txt', 'z', 5, t.container.layout.sharedDir);
      await req(rui, 'POST', '/favorites?space=shared&path=comum.txt');
      const list = (await req(rui, 'GET', '/favorites')).json().favorites;
      expect(list[0]).toMatchObject({ space: 'shared', entry: { path: 'comum.txt' } });
    });
  });
});

describe('favoritos: limpeza em lote dos que já não existem', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const dirOf = (who: TestUser) => {
    const dir = t.container.layout.userDir(who.user.id);
    fs.mkdirSync(dir, { recursive: true });
    return dir;
  };
  const fav = (who: TestUser, p: string) =>
    t.app.inject({ method: 'POST', url: `${API}/favorites?path=${p}`, headers: who.auth });
  const list = async (who: TestUser) =>
    (
      (await t.app.inject({ url: `${API}/favorites`, headers: who.auth })).json().favorites as {
        entry: { path: string };
      }[]
    )
      .map((f) => f.entry.path)
      .sort();
  const count = (userId: number) =>
    (
      t.container.db
        .prepare('SELECT COUNT(*) AS n FROM favorites WHERE user_id = ?')
        .get(userId) as { n: number }
    ).n;

  it('apaga todos os favoritos inexistentes de uma vez e mantém os que existem', async () => {
    for (const n of ['a.txt', 'b.txt', 'c.txt', 'd.txt']) {
      fs.writeFileSync(path.join(dirOf(ana), n), n);
      await fav(ana, n);
    }
    fs.rmSync(path.join(dirOf(ana), 'a.txt'));
    fs.rmSync(path.join(dirOf(ana), 'b.txt'));
    fs.rmSync(path.join(dirOf(ana), 'c.txt'));
    expect(count(ana.user.id)).toBe(4);

    expect(await list(ana)).toEqual(['d.txt']);
    expect(count(ana.user.id)).toBe(1);
  });

  it('não mexe nos favoritos de outras pessoas', async () => {
    for (const who of [ana, rui]) {
      fs.writeFileSync(path.join(dirOf(who), 'x.txt'), 'x');
      await fav(who, 'x.txt');
    }
    fs.rmSync(path.join(dirOf(ana), 'x.txt'));
    expect(await list(ana)).toEqual([]);
    expect(count(rui.user.id)).toBe(1);
    expect(await list(rui)).toEqual(['x.txt']);
  });

  it('se todos desapareceram, a lista fica vazia e a tabela limpa', async () => {
    fs.mkdirSync(path.join(dirOf(ana), 'pasta'));
    fs.writeFileSync(path.join(dirOf(ana), 'f.txt'), 'f');
    await fav(ana, 'pasta');
    await fav(ana, 'f.txt');
    fs.rmSync(path.join(dirOf(ana), 'pasta'), { recursive: true });
    fs.rmSync(path.join(dirOf(ana), 'f.txt'));
    expect(await list(ana)).toEqual([]);
    expect(count(ana.user.id)).toBe(0);
  });

  it('a pasta que passou a ficheiro com o mesmo nome continua favorita; apagada, sai', async () => {
    fs.mkdirSync(path.join(dirOf(ana), 'p'));
    await fav(ana, 'p');
    fs.rmSync(path.join(dirOf(ana), 'p'), { recursive: true });
    fs.writeFileSync(path.join(dirOf(ana), 'p'), 'agora é ficheiro');
    expect(await list(ana)).toEqual(['p']);
    fs.rmSync(path.join(dirOf(ana), 'p'));
    expect(await list(ana)).toEqual([]);
  });
});
