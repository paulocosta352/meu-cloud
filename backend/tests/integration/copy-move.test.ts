import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('copiar e mover', () => {
  let t: TestContext;
  let ana: TestUser;
  let admin: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    admin = await t.createUser('admin', 'admin');
  });
  afterEach(() => t.close());

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const sharedDir = () => t.container.layout.sharedDir;
  const write = (dir: string, rel: string, content = 'x') => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const exists = (dir: string, rel: string) => fs.existsSync(path.join(dir, rel));
  const send = (
    op: 'copy' | 'move',
    paths: string[],
    to: { space: string; path?: string },
    space = 'personal',
  ) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/files/${op}?space=${space}`,
      headers: ana.auth,
      payload: { paths, to },
    });

  describe('copiar', () => {
    it('copia ficheiros e pastas (com conteúdo) para outra pasta', async () => {
      write(anaDir(), 'a.txt', 'abc');
      write(anaDir(), 'fotos/1.jpg', '1');
      fs.mkdirSync(path.join(anaDir(), 'destino'));
      const res = await send('copy', ['a.txt', 'fotos'], { space: 'personal', path: 'destino' });
      expect(res.statusCode).toBe(200);
      expect(res.json().items.map((i: { path: string }) => i.path)).toEqual([
        'destino/a.txt',
        'destino/fotos',
      ]);
      expect(exists(anaDir(), 'a.txt')).toBe(true); // o original fica
      expect(fs.readFileSync(path.join(anaDir(), 'destino/fotos/1.jpg'), 'utf8')).toBe('1');
    });

    it('copiar para a mesma pasta cria "nome (1)"', async () => {
      write(anaDir(), 'a.txt');
      const res = await send('copy', ['a.txt'], { space: 'personal', path: '' });
      expect(res.json().items[0].path).toBe('a (1).txt');
    });

    it('do pessoal para o partilhado', async () => {
      write(anaDir(), 'a.txt', 'abc');
      await send('copy', ['a.txt'], { space: 'shared' });
      expect(exists(sharedDir(), 'a.txt')).toBe(true);
      expect(exists(anaDir(), 'a.txt')).toBe(true);
    });

    it('respeita a quota do destino', async () => {
      write(anaDir(), 'a.txt', '1234567890');
      await t.app.inject({
        method: 'PUT',
        url: `${API}/users/${ana.user.id}/quota`,
        headers: admin.auth,
        payload: { quotaBytes: 15 },
      });
      const res = await send('copy', ['a.txt'], { space: 'personal' });
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('QUOTA_EXCEEDED');
      expect(fs.readdirSync(anaDir())).toEqual(['a.txt']);
    });

    it('atualiza o espaço ocupado', async () => {
      write(anaDir(), 'a.txt', '12345');
      await t.app.inject({ url: `${API}/storage`, headers: ana.auth }); // preenche a cache
      await send('copy', ['a.txt'], { space: 'personal' });
      const storage = await t.app.inject({ url: `${API}/storage`, headers: ana.auth });
      expect(storage.json().me.bytes).toBe(10);
    });
  });

  describe('mover', () => {
    it('move para outra pasta (sai da origem)', async () => {
      write(anaDir(), 'a.txt');
      fs.mkdirSync(path.join(anaDir(), 'destino'));
      const res = await send('move', ['a.txt'], { space: 'personal', path: 'destino' });
      expect(res.json().items[0].path).toBe('destino/a.txt');
      expect(exists(anaDir(), 'a.txt')).toBe(false);
      expect(exists(anaDir(), 'destino/a.txt')).toBe(true);
    });

    it('mover para a pasta onde já está não muda nada', async () => {
      write(anaDir(), 'p/a.txt');
      const res = await send('move', ['p/a.txt'], { space: 'personal', path: 'p' });
      expect(res.json().items[0].path).toBe('p/a.txt');
      expect(fs.readdirSync(path.join(anaDir(), 'p'))).toEqual(['a.txt']);
    });

    it('nome ocupado no destino fica "nome (1)"', async () => {
      write(anaDir(), 'a.txt', 'novo');
      write(anaDir(), 'p/a.txt', 'velho');
      const res = await send('move', ['a.txt'], { space: 'personal', path: 'p' });
      expect(res.json().items[0].path).toBe('p/a (1).txt');
    });

    it('do partilhado para o pessoal', async () => {
      write(sharedDir(), 's.txt');
      await send('move', ['s.txt'], { space: 'personal' }, 'shared');
      expect(exists(sharedDir(), 's.txt')).toBe(false);
      expect(exists(anaDir(), 's.txt')).toBe(true);
    });

    it('não deixa mover uma pasta para dentro dela própria', async () => {
      write(anaDir(), 'p/sub/a.txt');
      for (const dest of ['p', 'p/sub']) {
        const res = await send('move', ['p'], { space: 'personal', path: dest });
        expect(res.statusCode).toBe(400);
        expect(res.json().error.code).toBe('INVALID_DESTINATION');
      }
      expect(exists(anaDir(), 'p/sub/a.txt')).toBe(true);
    });
  });

  describe('validação', () => {
    it('destino inexistente -> 404; destino que é ficheiro -> 400', async () => {
      write(anaDir(), 'a.txt');
      write(anaDir(), 'b.txt');
      expect((await send('copy', ['a.txt'], { space: 'personal', path: 'nada' })).statusCode).toBe(
        404,
      );
      const res = await send('copy', ['a.txt'], { space: 'personal', path: 'b.txt' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('NOT_A_FOLDER');
    });

    it('se uma das origens não existir, não faz nada', async () => {
      write(anaDir(), 'a.txt');
      fs.mkdirSync(path.join(anaDir(), 'd'));
      const res = await send('move', ['a.txt', 'nada.txt'], { space: 'personal', path: 'd' });
      expect(res.statusCode).toBe(404);
      expect(exists(anaDir(), 'a.txt')).toBe(true);
    });

    it('não deixa copiar a raiz nem sair do espaço', async () => {
      expect((await send('copy', [''], { space: 'personal' })).statusCode).toBe(400);
      write(anaDir(), 'a.txt');
      const res = await send('copy', ['a.txt'], { space: 'personal', path: '../..' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_PATH');
    });

    it('não consegue mexer no espaço pessoal de outra pessoa', async () => {
      write(t.container.layout.userDir(admin.user.id), 'segredo.txt');
      const res = await send('copy', ['segredo.txt'], { space: 'shared' });
      expect(res.statusCode).toBe(404); // procura no espaço da própria ana
    });

    it('exige sessão', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/copy`,
        payload: { paths: ['a'], to: { space: 'personal' } },
      });
      expect(res.statusCode).toBe(401);
    });
  });
});
