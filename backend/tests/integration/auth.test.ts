import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { WEB_CSP } from '../../src/app.ts';
import { hashInviteCode } from '../../src/lib/invite-code.ts';
import { API, DEFAULT_PASSWORD, createTestApp, type TestContext } from '../helpers/test-app.ts';

describe('autenticação', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(() => t.close());

  const register = (body: object) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/auth/register`,
      payload: { acceptTerms: true, ...body },
    });
  const login = (username: string, password: string) =>
    t.app.inject({ method: 'POST', url: `${API}/auth/login`, payload: { username, password } });
  const newInvite = (role: 'user' | 'admin' = 'user') =>
    t.container.invitesService.create(null, { role }).code;

  describe('registo com convite', () => {
    it('cria a conta, gasta o convite e devolve um token que funciona', async () => {
      const res = await register({
        acceptTerms: true,
        inviteCode: newInvite(),
        username: 'Ana',
        email: 'ana@exemplo.pt',
        password: 'uma-password-boa',
      });
      expect(res.statusCode).toBe(201);
      const body = res.json();
      expect(body.user).toMatchObject({ username: 'ana', role: 'user' }); // nome normalizado
      expect(body.user).not.toHaveProperty('passwordHash');

      const me = await t.app.inject({
        url: `${API}/auth/me`,
        headers: { authorization: `Bearer ${body.token}` },
      });
      expect(me.statusCode).toBe(200);
      expect(me.json().user.username).toBe('ana');
    });

    it('o convite dá o papel definido pelo admin', async () => {
      const res = await register({
        acceptTerms: true,
        inviteCode: newInvite('admin'),
        username: 'chefe',
        email: 'chefe@exemplo.pt',
        password: 'uma-password-boa',
      });
      expect(res.json().user.role).toBe('admin');
    });

    it('aceita o código em minúsculas e sem hífens', async () => {
      const code = newInvite().toLowerCase().replaceAll('-', '');
      const res = await register({
        acceptTerms: true,
        inviteCode: code,
        username: 'ana',
        email: 'ana@exemplo.pt',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(201);
    });

    it('o convite só pode ser usado uma vez', async () => {
      const code = newInvite();
      await register({
        acceptTerms: true,
        inviteCode: code,
        username: 'ana',
        email: 'ana@exemplo.pt',
        password: 'password-ok',
      });
      const res = await register({
        acceptTerms: true,
        inviteCode: code,
        username: 'rui',
        email: 'rui@exemplo.pt',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVITE_INVALID');
    });

    it('recusa convites expirados e inexistentes', async () => {
      t.container.invitesRepository.insert({
        codeHash: hashInviteCode('AAAA-BBBB-CCCC'),
        role: 'user',
        createdBy: null,
        expiresAt: new Date(Date.now() - 1000).toISOString(),
      });
      for (const inviteCode of ['AAAA-BBBB-CCCC', 'NAO-EXISTE']) {
        const res = await register({
          inviteCode,
          username: 'ana',
          email: 'ana@exemplo.pt',
          password: 'password-ok',
        });
        expect(res.json().error.code).toBe('INVITE_INVALID');
      }
    });

    it('nome já usado: erro e o convite NÃO é gasto', async () => {
      await t.createUser('ana');
      const code = newInvite();
      const res = await register({
        acceptTerms: true,
        inviteCode: code,
        username: 'ana',
        email: 'ana@exemplo.pt',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('USERNAME_TAKEN');

      const retry = await register({
        acceptTerms: true,
        inviteCode: code,
        username: 'rui',
        email: 'rui@exemplo.pt',
        password: 'password-ok',
      });
      expect(retry.statusCode).toBe(201);
    });

    it('valida o nome e a password, indicando os campos com problemas', async () => {
      const res = await register({
        acceptTerms: true,
        inviteCode: newInvite(),
        username: 'a b',
        email: 'ab@exemplo.pt',
        password: 'curta',
      });
      expect(res.statusCode).toBe(400);
      const { error } = res.json();
      expect(error.code).toBe('VALIDATION_ERROR');
      expect(error.details.map((d: { field: string }) => d.field)).toEqual([
        'username',
        'password',
      ]);
    });

    it('recusa campos em falta', async () => {
      const res = await register({ username: 'ana' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });
  });

  describe('login', () => {
    it('devolve token com as credenciais certas (nome sem distinguir maiúsculas)', async () => {
      await t.createUser('ana');
      const res = await login('ANA', DEFAULT_PASSWORD);
      expect(res.statusCode).toBe(200);
      expect(res.json().token).toEqual(expect.any(String));
    });

    it('password errada e utilizador inexistente dão o MESMO erro', async () => {
      await t.createUser('ana');
      const wrongPassword = await login('ana', 'errada-123');
      const unknownUser = await login('ninguem', 'errada-123');
      expect(wrongPassword.statusCode).toBe(401);
      expect(unknownUser.statusCode).toBe(401);
      expect(wrongPassword.json().error.code).toBe('INVALID_CREDENTIALS');
      expect(unknownUser.json().error.code).toBe('INVALID_CREDENTIALS');
    });

    it('limita tentativas por minuto', async () => {
      await t.close();
      t = await createTestApp({ authRateLimitPerMinute: 2 });
      await login('x', 'y');
      await login('x', 'y');
      const res = await login('x', 'y');
      expect(res.statusCode).toBe(429);
      expect(res.json().error.code).toBe('RATE_LIMITED');
      expect(res.json().error.details.retryAfterSeconds).toBeGreaterThan(0);
    });
  });

  describe('sessão', () => {
    it('sem token ou com token inválido -> UNAUTHENTICATED', async () => {
      for (const headers of [{}, { authorization: 'Bearer lixo' }]) {
        const res = await t.app.inject({ url: `${API}/auth/me`, headers });
        expect(res.statusCode).toBe(401);
        expect(res.json().error.code).toBe('UNAUTHENTICATED');
      }
    });

    it('token de outro servidor (outro segredo) é recusado', async () => {
      const other = await createTestApp({
        jwtSecret: 'outro-segredo-com-pelo-menos-32-caracteres',
      });
      const { auth } = await other.createUser('ana');
      await other.close();
      await t.createUser('ana');
      const res = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(res.statusCode).toBe(401);
    });
  });

  describe('mudar password', () => {
    const change = (auth: Record<string, string>, currentPassword: string, newPassword: string) =>
      t.app.inject({
        method: 'POST',
        url: `${API}/auth/change-password`,
        headers: auth,
        payload: { currentPassword, newPassword },
      });

    it('exige a password atual', async () => {
      const { auth } = await t.createUser('ana');
      const res = await change(auth, 'errada-123', 'nova-password');
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('INVALID_CURRENT_PASSWORD');
    });

    it('termina as sessões antigas e devolve um token novo', async () => {
      const { auth } = await t.createUser('ana');
      const res = await change(auth, DEFAULT_PASSWORD, 'nova-password');
      expect(res.statusCode).toBe(200);

      const oldSession = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(oldSession.statusCode).toBe(401);

      const newSession = await t.app.inject({
        url: `${API}/auth/me`,
        headers: { authorization: `Bearer ${res.json().token}` },
      });
      expect(newSession.statusCode).toBe(200);

      expect((await login('ana', 'nova-password')).statusCode).toBe(200);
      expect((await login('ana', DEFAULT_PASSWORD)).statusCode).toBe(401);
    });
  });

  describe('Licença e Termos', () => {
    it('o registo exige aceitar os Termos e guarda a aceitação', async () => {
      const body = {
        inviteCode: newInvite(),
        username: 'rui',
        email: 'rui@exemplo.pt',
        password: 'uma-password-boa',
      };
      const refused = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/register`,
        payload: body,
      });
      expect(refused.statusCode).toBe(400);
      const ok = await register({ ...body, acceptTerms: true });
      expect(ok.statusCode).toBe(201);
      expect(ok.json().user.legalAccepted).toBe(true);
    });

    it('conta antiga sem aceitação: /me diz que falta e /accept-legal resolve', async () => {
      const { auth } = await t.createUser('ana');
      const before = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(before.json().user.legalAccepted).toBe(false);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/accept-legal`,
        headers: auth,
      });
      expect(res.json().user.legalAccepted).toBe(true);
    });

    it('serve os textos sem sessão, com os dados do vendedor no lugar', async () => {
      const res = await t.app.inject({ url: `${API}/legal/license?lang=en` });
      expect(res.statusCode).toBe(200);
      expect(res.json().text).toContain('licence agreement');
      expect(res.json().text).not.toContain('{{');
      const pt = await t.app.inject({ url: `${API}/legal/terms?lang=pt` });
      expect(pt.json().text).toContain('Termos de utilização');
    });
  });

  describe('terminar sessão nos outros aparelhos', () => {
    it('invalida os tokens antigos e devolve um novo que funciona', async () => {
      const { auth } = await t.createUser('ana');
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/logout-others`,
        headers: auth,
      });
      expect(res.statusCode).toBe(200);
      const old = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(old.statusCode).toBe(401);
      const fresh = await t.app.inject({
        url: `${API}/auth/me`,
        headers: { authorization: `Bearer ${res.json().token}` },
      });
      expect(fresh.statusCode).toBe(200);
    });

    it('exige sessão', async () => {
      const res = await t.app.inject({ method: 'POST', url: `${API}/auth/logout-others` });
      expect(res.statusCode).toBe(401);
    });
  });

  it('todas as respostas levam os cabeçalhos de segurança', async () => {
    const res = await t.app.inject({ url: `${API}/auth/me` });
    expect(res.headers['content-security-policy']).toContain("frame-ancestors 'none'");
    expect(res.headers['x-frame-options']).toBe('DENY');
    expect(res.headers['referrer-policy']).toBe('no-referrer');
    expect(res.headers['x-content-type-options']).toBe('nosniff');
  });

  it('a CSP deixa carregar o mapa das Fotos e as fontes do Flutter, e mais nada de fora', () => {
    const csp = Object.fromEntries(
      WEB_CSP.split('; ').map((d) => {
        const [name, ...values] = d.split(' ');
        return [name, values];
      }),
    );
    expect(csp['img-src']).toContain('https://tile.openstreetmap.org');
    expect(csp['connect-src']).toEqual(
      expect.arrayContaining(['https://tile.openstreetmap.org', 'https://fonts.gstatic.com']),
    );
    expect(csp['font-src']).toContain('https://fonts.gstatic.com');
    expect(csp['script-src']).toEqual(["'self'", "'wasm-unsafe-eval'"]);
    expect(csp['default-src']).toEqual(["'self'"]);
  });

  describe('bloqueio depois de passwords erradas', () => {
    const fail = (ip: string, times = 1) =>
      Promise.all(
        Array.from({ length: times }, () =>
          t.container.authService.login('ana', 'errada', ip).catch(() => undefined),
        ),
      );
    const loginFrom = (ip: string) => t.container.authService.login('ana', DEFAULT_PASSWORD, ip);

    beforeEach(() => t.createUser('ana'));

    it('10 erradas do mesmo IP bloqueiam esse IP, mesmo com a password certa', async () => {
      await fail('203.0.113.9', 10);
      await expect(loginFrom('203.0.113.9')).rejects.toMatchObject({ code: 'RATE_LIMITED' });
    });

    it('um estranho a errar não tranca o dono da conta, que entra de outro IP', async () => {
      await fail('203.0.113.9', 10);
      await expect(loginFrom('192.168.1.20')).resolves.toMatchObject({ username: 'ana' });
    });

    it('100 erradas somando vários IPs bloqueiam a conta para todos', async () => {
      for (let i = 0; i < 25; i++) await fail(`198.51.100.${i}`, 4);
      await expect(loginFrom('192.168.1.20')).rejects.toMatchObject({ code: 'RATE_LIMITED' });
    });

    it('a rota de login usa o IP do pedido', async () => {
      for (let i = 0; i < 10; i++) {
        await t.app.inject({
          method: 'POST',
          url: `${API}/auth/login`,
          payload: { username: 'ana', password: 'errada' },
          remoteAddress: '203.0.113.9',
        });
      }
      const blocked = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/login`,
        payload: { username: 'ana', password: DEFAULT_PASSWORD },
        remoteAddress: '203.0.113.9',
      });
      expect(blocked.statusCode).toBe(429);
      const owner = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/login`,
        payload: { username: 'ana', password: DEFAULT_PASSWORD },
        remoteAddress: '192.168.1.20',
      });
      expect(owner.statusCode).toBe(200);
    });
  });
});
