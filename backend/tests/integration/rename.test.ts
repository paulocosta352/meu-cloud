import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('mudar o nome', () => {
  let t: TestContext;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
  });
  afterEach(() => t.close());

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const write = (dir: string, rel: string, content = 'x') => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const rename = (filePath: string, name: string, space = 'personal') =>
    t.app.inject({
      method: 'POST',
      url: `${API}/files/rename?space=${space}`,
      headers: ana.auth,
      payload: { path: filePath, name },
    });

  it('muda o nome de um ficheiro na mesma pasta', async () => {
    write(anaDir(), 'docs/a.txt', 'abc');
    const res = await rename('docs/a.txt', 'b.txt');
    expect(res.statusCode).toBe(200);
    expect(res.json().item).toMatchObject({ name: 'b.txt', path: 'docs/b.txt', type: 'file' });
    expect(fs.readFileSync(path.join(anaDir(), 'docs/b.txt'), 'utf8')).toBe('abc');
    expect(fs.existsSync(path.join(anaDir(), 'docs/a.txt'))).toBe(false);
  });

  it('muda o nome de uma pasta (com o conteúdo)', async () => {
    write(anaDir(), 'velha/1.txt');
    const res = await rename('velha', 'nova');
    expect(res.json().item).toMatchObject({ path: 'nova', type: 'folder', itemCount: 1 });
    expect(fs.existsSync(path.join(anaDir(), 'nova/1.txt'))).toBe(true);
  });

  it('no espaço partilhado', async () => {
    write(t.container.layout.sharedDir, 's.txt');
    const res = await rename('s.txt', 't.txt', 'shared');
    expect(res.statusCode).toBe(200);
    expect(fs.existsSync(path.join(t.container.layout.sharedDir, 't.txt'))).toBe(true);
  });

  it('só mudar maiúsculas/minúsculas é permitido', async () => {
    write(anaDir(), 'foto.JPG');
    const res = await rename('foto.JPG', 'foto.jpg');
    expect(res.statusCode).toBe(200);
    expect(fs.readdirSync(anaDir())).toEqual(['foto.jpg']);
  });

  it('o mesmo nome não muda nada', async () => {
    write(anaDir(), 'a.txt');
    const res = await rename('a.txt', 'a.txt');
    expect(res.statusCode).toBe(200);
    expect(res.json().item.name).toBe('a.txt');
  });

  it('nome já usado na pasta -> 409 ALREADY_EXISTS', async () => {
    write(anaDir(), 'a.txt', 'a');
    write(anaDir(), 'b.txt', 'b');
    const res = await rename('a.txt', 'b.txt');
    expect(res.statusCode).toBe(409);
    expect(res.json().error.code).toBe('ALREADY_EXISTS');
    expect(fs.readFileSync(path.join(anaDir(), 'b.txt'), 'utf8')).toBe('b');
  });

  it('nomes inválidos -> 400 INVALID_NAME', async () => {
    write(anaDir(), 'a.txt');
    for (const name of ['..', 'con', '   ']) {
      const res = await rename('a.txt', name);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_NAME');
    }
  });

  it('o novo nome não pode levar a outra pasta (barras são limpas)', async () => {
    write(anaDir(), 'p/a.txt');
    const res = await rename('p/a.txt', '../../fora.txt');
    expect(res.statusCode).toBe(200);
    // Only the last segment counts: it stays in the same folder.
    expect(res.json().item.path).toBe('p/fora.txt');
  });

  it('não existe -> 404; raiz -> 400; sem sessão -> 401', async () => {
    expect((await rename('nada.txt', 'x.txt')).statusCode).toBe(404);
    const root = await rename('.', 'x');
    expect(root.statusCode).toBe(400);
    expect(root.json().error.code).toBe('CANNOT_RENAME_ROOT');
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/files/rename`,
      payload: { path: 'a', name: 'b' },
    });
    expect(res.statusCode).toBe(401);
  });
});
