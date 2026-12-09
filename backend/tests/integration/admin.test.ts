import fs from 'node:fs';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('administração (convites e utilizadores)', () => {
  let t: TestContext;
  let admin: TestUser;
  let user: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    user = await t.createUser('ana');
  });
  afterEach(() => t.close());

  describe('permissões', () => {
    it.each([
      ['GET', '/invites'],
      ['POST', '/invites'],
      ['DELETE', '/invites/1'],
      ['GET', '/users'],
      ['DELETE', '/users/1'],
      ['GET', '/admin/storage'],
    ] as const)('%s %s é só para admin', async (method, url) => {
      const res = await t.app.inject({ method, url: API + url, headers: user.auth });
      expect(res.statusCode).toBe(403);
      expect(res.json().error.code).toBe('FORBIDDEN');
    });
  });

  describe('convites', () => {
    it('cria, lista e revoga', async () => {
      const created = await t.app.inject({
        method: 'POST',
        url: `${API}/invites`,
        headers: admin.auth,
        payload: { expiresInDays: 3 },
      });
      expect(created.statusCode).toBe(201);
      const { invite } = created.json();
      expect(invite.code).toMatch(/^\w{4}-\w{4}-\w{4}$/);
      expect(invite.status).toBe('active');
      expect(invite.createdBy).toBe(admin.user.id);

      const list = await t.app.inject({ url: `${API}/invites`, headers: admin.auth });
      const listed = list.json().invites;
      expect(listed).toHaveLength(1);
      expect(listed[0]).not.toHaveProperty('code'); // o código nunca volta a aparecer

      const revoked = await t.app.inject({
        method: 'DELETE',
        url: `${API}/invites/${invite.id}`,
        headers: admin.auth,
      });
      expect(revoked.statusCode).toBe(204);

      const register = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/register`,
        payload: {
          acceptTerms: true,
          inviteCode: invite.code,
          username: 'rui',
          email: 'rui@exemplo.pt',
          password: 'password-ok',
        },
      });
      expect(register.json().error.code).toBe('INVITE_INVALID');
    });

    it('mostra o estado "used" depois de usado', async () => {
      const { code } = t.container.invitesService.create(admin.user.id);
      await t.app.inject({
        method: 'POST',
        url: `${API}/auth/register`,
        payload: {
          acceptTerms: true,
          inviteCode: code,
          username: 'rui',
          email: 'rui@exemplo.pt',
          password: 'password-ok',
        },
      });
      const list = await t.app.inject({ url: `${API}/invites`, headers: admin.auth });
      expect(list.json().invites[0].status).toBe('used');
    });

    it('valida a validade máxima', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/invites`,
        headers: admin.auth,
        payload: { expiresInDays: 365 },
      });
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('revogar convite inexistente -> INVITE_NOT_FOUND', async () => {
      const res = await t.app.inject({
        method: 'DELETE',
        url: `${API}/invites/999`,
        headers: admin.auth,
      });
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('INVITE_NOT_FOUND');
    });
  });

  describe('utilizadores', () => {
    it('lista sem expor hashes', async () => {
      const res = await t.app.inject({ url: `${API}/users`, headers: admin.auth });
      const users = res.json().users;
      expect(users.map((u: { username: string }) => u.username)).toEqual(['admin', 'ana']);
      expect(users[0]).not.toHaveProperty('passwordHash');
    });

    it('remover um utilizador invalida as sessões dele e mantém os ficheiros', async () => {
      const body = multipart([{ filename: 'a.txt', content: 'x' }]);
      await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload`,
        headers: { ...user.auth, ...body.headers },
        payload: body.payload,
      });
      const res = await t.app.inject({
        method: 'DELETE',
        url: `${API}/users/${user.user.id}`,
        headers: admin.auth,
      });
      expect(res.statusCode).toBe(204);

      const me = await t.app.inject({ url: `${API}/auth/me`, headers: user.auth });
      expect(me.statusCode).toBe(401);
      expect(fs.existsSync(t.container.layout.userDir(user.user.id))).toBe(true);
    });

    it('com deleteFiles=true apaga também os ficheiros', async () => {
      fs.mkdirSync(t.container.layout.userDir(user.user.id), { recursive: true });
      await t.app.inject({
        method: 'DELETE',
        url: `${API}/users/${user.user.id}?deleteFiles=true`,
        headers: admin.auth,
      });
      expect(fs.existsSync(t.container.layout.userDir(user.user.id))).toBe(false);
    });

    it('o admin não se pode remover a si próprio', async () => {
      const res = await t.app.inject({
        method: 'DELETE',
        url: `${API}/users/${admin.user.id}`,
        headers: admin.auth,
      });
      expect(res.json().error.code).toBe('CANNOT_DELETE_SELF');
    });

    it('utilizador inexistente -> USER_NOT_FOUND', async () => {
      const res = await t.app.inject({
        method: 'DELETE',
        url: `${API}/users/999`,
        headers: admin.auth,
      });
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('USER_NOT_FOUND');
    });
  });
});
