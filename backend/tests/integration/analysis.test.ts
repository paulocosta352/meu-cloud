import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('análise de espaço (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let rui: TestUser;
  let eva: TestUser;
  let outside: string;

  const req = (who: TestUser | null, method: 'GET' | 'POST' | 'PUT', url: string, body?: object) =>
    t.app.inject({
      method,
      url: `${API}${url}`,
      headers: who ? who.auth : {},
      ...(body ? { payload: body } : {}),
    });

  const put = (dir: string, rel: string, content: string) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const anaDir = () => t.container.layout.userDir(ana.user.id);

  /** Runs the analysis and waits for it to finish; returns the final state. */
  const analyse = async (who: TestUser, query = '') => {
    const started = await req(who, 'POST', `/analysis${query}`);
    expect(started.statusCode).toBe(202);
    for (let i = 0; i < 500; i++) {
      const res = await req(who, 'GET', `/analysis${query}`);
      const body = res.json();
      if (body.state === 'done' || body.state === 'failed') return body;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('a análise não terminou');
  };

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    eva = await t.createUser('eva');
    outside = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-analysis-int-'));
  });
  afterEach(async () => {
    await t.close();
    fs.rmSync(outside, { recursive: true, force: true });
  });

  it.each([
    ['GET', '/analysis'],
    ['POST', '/analysis'],
    ['GET', '/analysis/folders'],
  ] as const)('%s %s sem sessão dá 401', async (method, url) => {
    expect((await req(null, method, url)).statusCode).toBe(401);
  });

  it('antes de analisar o estado é idle', async () => {
    const res = await req(ana, 'GET', '/analysis');
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ state: 'idle', result: null });
  });

  it('POST responde 202 e o GET acaba em done com o resultado', async () => {
    put(anaDir(), 'a.txt', 'olá');
    put(anaDir(), 'fotos/b.jpg', 'foto');
    const started = await req(ana, 'POST', '/analysis');
    expect(started.statusCode).toBe(202);
    expect(['scanning', 'hashing', 'done']).toContain(started.json().state);

    const done = await analyse(ana);
    expect(done.state).toBe('done');
    expect(done.result).toMatchObject({ totalFiles: 2, totalBytes: 8 });
    expect(done.result.byKind.image).toEqual({ bytes: 4, files: 1 });
  });

  it('deteta duplicados no espaço pessoal', async () => {
    put(anaDir(), 'a.txt', 'repetido');
    put(anaDir(), 'copia/a.txt', 'repetido');
    const done = await analyse(ana);
    expect(done.result.duplicates).toHaveLength(1);
    expect(done.result.duplicateBytes).toBe(8);
  });

  it('a análise de uma pessoa não aparece à outra', async () => {
    put(anaDir(), 'a.txt', 'segredo da ana');
    await analyse(ana);
    expect((await req(rui, 'GET', '/analysis')).json()).toMatchObject({
      state: 'idle',
      result: null,
    });
    const doRui = await analyse(rui);
    expect(doRui.result.totalFiles).toBe(0);
    expect((await req(ana, 'GET', '/analysis')).json().result.totalFiles).toBe(1);
  });

  it('?space=shared analisa o espaço partilhado, separado do pessoal', async () => {
    put(anaDir(), 'a.txt', 'pessoal');
    put(t.container.layout.sharedDir, 'comum.txt', '123');
    const shared = await analyse(ana, '?space=shared');
    expect(shared.result).toMatchObject({ totalFiles: 1, totalBytes: 3 });
    const personal = await req(ana, 'GET', '/analysis');
    expect(personal.json().state).toBe('idle');
    // the shared state is visible to other users too
    expect((await req(rui, 'GET', '/analysis?space=shared')).json().state).toBe('done');
  });

  it('space inválido dá 400', async () => {
    expect((await req(ana, 'GET', '/analysis?space=outro')).statusCode).toBe(400);
  });

  describe('pasta partilhada comigo (?share=)', () => {
    let shareId: number;
    beforeEach(async () => {
      put(anaDir(), 'Família/foto.jpg', 'foto');
      put(anaDir(), 'Família/2024/praia.txt', 'mar');
      put(anaDir(), 'privado.txt', 'só meu');
      const res = await req(ana, 'POST', '/shares', { path: 'Família', username: 'rui' });
      shareId = res.json().share.id;
    });

    it('quem recebeu analisa só a pasta partilhada', async () => {
      const done = await analyse(rui, `?share=${shareId}`);
      expect(done.result).toMatchObject({ totalFiles: 2, totalBytes: 7 });
      const largest = done.result.largest.map((f: { path: string }) => f.path);
      expect(largest).not.toContain('privado.txt');
    });

    it('as pastas devolvidas são relativas à pasta partilhada', async () => {
      await analyse(rui, `?share=${shareId}`);
      const res = await req(rui, 'GET', `/analysis/folders?share=${shareId}`);
      expect(res.json().folders).toEqual([{ path: '2024', bytes: 3, files: 1 }]);
    });

    it('pessoa sem acesso recebe 404', async () => {
      expect((await req(eva, 'GET', `/analysis?share=${shareId}`)).statusCode).toBe(404);
      expect((await req(eva, 'POST', `/analysis?share=${shareId}`)).statusCode).toBe(404);
      expect((await req(eva, 'GET', `/analysis/folders?share=${shareId}`)).statusCode).toBe(404);
    });

    it('partilha inexistente dá 404', async () => {
      expect((await req(rui, 'POST', '/analysis?share=9999')).statusCode).toBe(404);
    });

    it('share inválido dá 400', async () => {
      expect((await req(rui, 'GET', '/analysis?share=0')).statusCode).toBe(400);
    });
  });

  describe('pasta de disco (?external=)', () => {
    let disk: string;
    let id: number;
    beforeEach(async () => {
      disk = path.join(outside, 'Fotos');
      fs.mkdirSync(disk);
      put(disk, 'a.jpg', '12345');
      put(disk, 'sub/b.jpg', '12345');
      put(disk, 'sub/fundo/c.txt', 'xy');
      const created = await req(admin, 'POST', '/admin/external', { name: 'Fotos', path: disk });
      expect(created.statusCode).toBe(201);
      id = created.json().folder.id;
    });

    it('quem tem acesso analisa a pasta do disco', async () => {
      await req(admin, 'PUT', `/admin/external/${id}/access/${ana.user.id}`, { canEdit: false });
      const done = await analyse(ana, `?external=${id}`);
      expect(done.result).toMatchObject({ totalFiles: 3, totalBytes: 12 });
      expect(done.result.duplicates).toHaveLength(1);
    });

    it('sem acesso dá 404', async () => {
      expect((await req(rui, 'GET', `/analysis?external=${id}`)).statusCode).toBe(404);
      expect((await req(rui, 'POST', `/analysis?external=${id}`)).statusCode).toBe(404);
      expect((await req(rui, 'GET', `/analysis/folders?external=${id}`)).statusCode).toBe(404);
    });

    it('acesso só de leitura chega para analisar', async () => {
      await req(admin, 'PUT', `/admin/external/${id}/access/${rui.user.id}`, { canEdit: false });
      expect((await req(rui, 'POST', `/analysis?external=${id}`)).statusCode).toBe(202);
    });

    it('pasta de disco inexistente dá 404', async () => {
      expect((await req(admin, 'POST', '/analysis?external=9999')).statusCode).toBe(404);
    });
  });

  describe('/analysis/folders', () => {
    beforeEach(async () => {
      put(anaDir(), 'A/a1.txt', '1234567890');
      put(anaDir(), 'A/fundo/a2.txt', '12345');
      put(anaDir(), 'B/b1.txt', '123');
    });

    it('antes de analisar devolve lista vazia', async () => {
      const res = await req(ana, 'GET', '/analysis/folders');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ folders: [] });
    });

    it('na raiz lista as subpastas por tamanho', async () => {
      await analyse(ana);
      const res = await req(ana, 'GET', '/analysis/folders');
      expect(res.json().folders).toEqual([
        { path: 'A', bytes: 15, files: 2 },
        { path: 'B', bytes: 3, files: 1 },
      ]);
    });

    it('?path= entra numa pasta', async () => {
      await analyse(ana);
      const res = await req(ana, 'GET', '/analysis/folders?path=A');
      expect(res.json().folders).toEqual([{ path: 'A/fundo', bytes: 5, files: 1 }]);
    });

    it('não mostra pastas de outra pessoa', async () => {
      await analyse(ana);
      expect((await req(rui, 'GET', '/analysis/folders')).json()).toEqual({ folders: [] });
    });
  });
});
