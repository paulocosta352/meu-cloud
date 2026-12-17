import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('recentes e favoritos com pastas partilhadas', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;
  let eva: TestUser;
  let shareId: number;

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const write = (rel: string, minutesAgo: number, dir = anaDir()) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, 'x');
    const when = new Date(Date.now() - minutesAgo * 60_000);
    fs.utimesSync(full, when, when);
  };
  const req = (who: TestUser, method: 'GET' | 'POST' | 'DELETE', url: string, payload?: object) =>
    t.app.inject({ method, url: `${API}${url}`, headers: who.auth, payload });
  const paths = (res: { json(): { entries: { path: string }[] } }) =>
    res.json().entries.map((e) => e.path);

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    eva = await t.createUser('eva');
    write('Família/velha.jpg', 120);
    write('Família/2024/nova.jpg', 1);
    write('Família/rascunho.part', 0);
    write('privado.txt', 0); // the most recent of all, but outside the share
    const created = await req(ana, 'POST', '/shares', { path: 'Família', username: 'rui' });
    shareId = created.json().share.id;
  });
  afterEach(() => t.close());

  describe('GET /files/recent?share=', () => {
    it('só os ficheiros da pasta partilhada, com caminhos relativos a ela', async () => {
      const res = await req(rui, 'GET', `/files/recent?share=${shareId}`);
      expect(res.statusCode).toBe(200);
      expect(paths(res)).toEqual(['2024/nova.jpg', 'velha.jpg']);
    });

    it('sem ?share= o espaço pessoal de quem recebeu continua vazio', async () => {
      expect(paths(await req(rui, 'GET', '/files/recent'))).toEqual([]);
    });

    it('o limite de 50 também vale dentro da partilha', async () => {
      for (let i = 0; i < 60; i++) write(`Família/lote/f${i}.txt`, 10 + i);
      const res = await req(rui, 'GET', `/files/recent?share=${shareId}`);
      expect(res.json().entries).toHaveLength(50);
      expect(paths(res)[0]).toBe('2024/nova.jpg');
    });

    it('quem não recebeu a partilha: 404', async () => {
      expect((await req(eva, 'GET', `/files/recent?share=${shareId}`)).statusCode).toBe(404);
    });

    it('o dono não usa o id da partilha como se fosse seu: 404', async () => {
      expect((await req(ana, 'GET', `/files/recent?share=${shareId}`)).statusCode).toBe(404);
    });

    it('partilha revogada: 404', async () => {
      await req(rui, 'DELETE', `/shares/${shareId}`);
      expect((await req(rui, 'GET', `/files/recent?share=${shareId}`)).statusCode).toBe(404);
    });

    it('pasta partilhada apagada: SHARE_NOT_FOUND', async () => {
      fs.rmSync(path.join(anaDir(), 'Família'), { recursive: true });
      const res = await req(rui, 'GET', `/files/recent?share=${shareId}`);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('SHARE_NOT_FOUND');
    });

    it('share inválido: 400', async () => {
      expect((await req(rui, 'GET', '/files/recent?share=abc')).statusCode).toBe(400);
    });

    it('exige sessão', async () => {
      const res = await t.app.inject({ url: `${API}/files/recent?share=${shareId}` });
      expect(res.statusCode).toBe(401);
    });
  });

  describe('favoritos', () => {
    it('?share= é ignorado: nunca dá acesso aos ficheiros do dono', async () => {
      const res = await req(rui, 'POST', `/favorites?share=${shareId}&path=velha.jpg`);
      expect(res.statusCode).toBe(404);
    });

    it('quem recebeu uma partilha não marca como favorito um ficheiro do dono', async () => {
      const res = await req(rui, 'POST', '/favorites?path=velha.jpg');
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('favorito do dono numa pasta que partilhou não aparece a quem a recebeu', async () => {
      await req(ana, 'POST', '/favorites?path=Família');
      expect((await req(rui, 'GET', '/favorites')).json().favorites).toEqual([]);
      expect((await req(ana, 'GET', '/favorites')).json().favorites).toHaveLength(1);
    });
  });
});
