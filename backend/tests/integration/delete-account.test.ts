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

    // A sessão deixa de servir e já não se entra com o nome.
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
});
