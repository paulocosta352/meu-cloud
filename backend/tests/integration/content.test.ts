import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('pesquisa dentro dos ficheiros (rotas)', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const write = (dir: string, rel: string, content: string) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const scan = (who: TestUser | undefined, query = '') =>
    t.app.inject({ method: 'POST', url: `${API}/content/scan${query}`, headers: who?.auth });
  const status = (who: TestUser, query = '') =>
    t.app.inject({ url: `${API}/content/status${query}`, headers: who.auth });
  const search = (who: TestUser | undefined, query: string) =>
    t.app.inject({ url: `${API}/content/search?${query}`, headers: who?.auth });
  const scanAndWait = async (who: TestUser, query = '') => {
    expect((await scan(who, query)).statusCode).toBe(202);
    for (let i = 0; i < 500; i++) {
      const s = (await status(who, query)).json();
      if (s.state === 'done' || s.state === 'failed') return s;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('o scan não terminou');
  };
  const pathsOf = (res: { json(): { results: { path: string }[] } }) =>
    res.json().results.map((r) => r.path);

  it('sem sessão devolve 401 em todas as rotas', async () => {
    expect((await scan(undefined)).statusCode).toBe(401);
    expect((await search(undefined, 'q=a')).statusCode).toBe(401);
    expect((await t.app.inject({ url: `${API}/content/status` })).statusCode).toBe(401);
  });

  it('o scan responde 202 e acaba em done com o total indexado', async () => {
    write(t.container.layout.userDir(ana.user.id), 'a.txt', 'olá mundo');
    const first = await scan(ana);
    expect(first.statusCode).toBe(202);
    expect(first.json().state).toBe('scanning');
    const done = await scanAndWait(ana);
    expect(done).toMatchObject({ state: 'done', indexed: 1, error: null });
  });

  it('encontra o texto e devolve caminho, nome e excerto', async () => {
    write(
      t.container.layout.userDir(ana.user.id),
      'docs/nota.txt',
      'o relatório anual está pronto',
    );
    await scanAndWait(ana);
    const res = await search(ana, 'q=relatorio');
    expect(res.statusCode).toBe(200);
    const [hit] = res.json().results;
    expect(hit).toMatchObject({ path: 'docs/nota.txt', name: 'nota.txt' });
    expect(hit.snippet).toContain('«relatório»');
  });

  it('o parâmetro path limita a pesquisa a uma pasta', async () => {
    const dir = t.container.layout.userDir(ana.user.id);
    write(dir, 'Docs/a.txt', 'tesouro');
    write(dir, 'DocsX/b.txt', 'tesouro');
    write(dir, 'c.txt', 'tesouro');
    await scanAndWait(ana);
    expect(pathsOf(await search(ana, 'q=tesouro&path=Docs'))).toEqual(['Docs/a.txt']);
  });

  it('sem o parâmetro q devolve 400', async () => {
    expect((await search(ana, 'path=Docs')).statusCode).toBe(400);
  });

  it('q vazio devolve 400', async () => {
    expect((await search(ana, 'q=')).statusCode).toBe(400);
  });

  it('q com mais de 200 caracteres devolve 400, com 200 passa', async () => {
    expect((await search(ana, `q=${'a'.repeat(201)}`)).statusCode).toBe(400);
    expect((await search(ana, `q=${'a'.repeat(200)}`)).statusCode).toBe(200);
  });

  it('um espaço desconhecido devolve 400', async () => {
    expect((await search(ana, 'q=a&space=outro')).statusCode).toBe(400);
    expect((await scan(ana, '?space=outro')).statusCode).toBe(400);
  });

  it('q com aspas, OR e parênteses não rebenta', async () => {
    write(t.container.layout.userDir(ana.user.id), 'a.txt', 'gato');
    await scanAndWait(ana);
    for (const q of ['"gato', 'gato OR cao', '(gato', '*', '"', 'NOT']) {
      const res = await search(ana, `q=${encodeURIComponent(q)}`);
      expect(res.statusCode, q).toBe(200);
    }
  });

  it('só símbolos dá uma lista vazia', async () => {
    const res = await search(ana, `q=${encodeURIComponent('"*"')}`);
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ results: [] });
  });

  it('uma pessoa não encontra os ficheiros de outra', async () => {
    write(t.container.layout.userDir(ana.user.id), 'a.txt', 'segredo');
    await scanAndWait(ana);
    await scanAndWait(rui);
    expect((await search(rui, 'q=segredo')).json().results).toEqual([]);
    expect((await search(ana, 'q=segredo')).json().results).toHaveLength(1);
  });

  it('o espaço partilhado vê-se de qualquer conta e não mistura com o pessoal', async () => {
    write(t.container.layout.sharedDir, 'comum.txt', 'novidade');
    write(t.container.layout.userDir(ana.user.id), 'minha.txt', 'novidade');
    await scanAndWait(ana, '?space=shared');
    await scanAndWait(ana);
    expect(pathsOf(await search(rui, 'q=novidade&space=shared'))).toEqual(['comum.txt']);
    expect(pathsOf(await search(ana, 'q=novidade'))).toEqual(['minha.txt']);
  });

  it('o estado inicial é idle', async () => {
    expect((await status(ana)).json()).toMatchObject({ state: 'idle', indexed: 0 });
  });
});
