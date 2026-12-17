import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, DEFAULT_PASSWORD, createTestApp, type TestContext } from '../helpers/test-app.ts';

describe('email e recuperação de password', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(() => t.close());

  const post = (url: string, payload: object, headers: Record<string, string> = {}) =>
    t.app.inject({ method: 'POST', url: `${API}/auth/${url}`, payload, headers });
  const forgot = (login: string) => post('forgot-password', { login });
  const reset = (login: string, code: string, newPassword = 'password-nova') =>
    post('reset-password', { login, code, newPassword });
  const login = (username: string, password: string) => post('login', { username, password });
  const newInvite = () => t.container.invitesService.create(null, { role: 'user' }).code;

  /** Cria a "ana" com email. */
  async function anaWithEmail() {
    const ana = await t.createUser('ana');
    t.container.usersService.setEmail('ana', 'ana@exemplo.pt');
    return ana;
  }

  /** Código de 6 dígitos do último email enviado. */
  function lastCode(): string {
    const text = t.mailer.sent.at(-1)!.text;
    return /\b(\d{6})\b/.exec(text)![1]!;
  }

  /** Um código de 6 dígitos garantidamente diferente do certo. */
  const wrongCode = (code: string) => (code === '000000' ? '111111' : '000000');

  describe('registo com email', () => {
    it('guarda o email normalizado e devolve-o no utilizador público', async () => {
      const res = await post('register', {
        acceptTerms: true,
        inviteCode: newInvite(),
        username: 'ana',
        email: ' Ana@Exemplo.PT ',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(201);
      expect(res.json().user.email).toBe('ana@exemplo.pt');
    });

    it('exige o campo email', async () => {
      const res = await post('register', {
        acceptTerms: true,
        inviteCode: newInvite(),
        username: 'ana',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('recusa email inválido indicando o campo', async () => {
      const res = await post('register', {
        acceptTerms: true,
        inviteCode: newInvite(),
        username: 'ana',
        email: 'nao-e-email',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
      expect(res.json().error.details).toEqual([{ field: 'email', message: 'Email inválido' }]);
    });

    it('email repetido (sem distinguir maiúsculas) dá EMAIL_TAKEN e não gasta o convite', async () => {
      await anaWithEmail();
      const code = newInvite();
      const res = await post('register', {
        acceptTerms: true,
        inviteCode: code,
        username: 'rui',
        email: 'ANA@exemplo.pt',
        password: 'password-ok',
      });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('EMAIL_TAKEN');

      const retry = await post('register', {
        acceptTerms: true,
        inviteCode: code,
        username: 'rui',
        email: 'rui@exemplo.pt',
        password: 'password-ok',
      });
      expect(retry.statusCode).toBe(201);
    });

    it('/auth/me inclui o email', async () => {
      const { auth } = await anaWithEmail();
      const me = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(me.json().user.email).toBe('ana@exemplo.pt');
    });
  });

  describe('pedir código (forgot-password)', () => {
    it('envia um email com um código de 6 dígitos para o email da conta', async () => {
      await anaWithEmail();
      const res = await forgot('ana');
      expect(res.statusCode).toBe(202);
      expect(t.mailer.sent).toHaveLength(1);
      expect(t.mailer.sent[0]!.to).toBe('ana@exemplo.pt');
      expect(lastCode()).toMatch(/^\d{6}$/);
    });

    it('aceita o email (sem distinguir maiúsculas) em vez do nome', async () => {
      await anaWithEmail();
      const res = await forgot('ANA@Exemplo.pt');
      expect(res.statusCode).toBe(202);
      expect(t.mailer.sent).toHaveLength(1);
    });

    it('responde igual (202) para contas inexistentes, sem enviar email', async () => {
      await anaWithEmail();
      const existing = await forgot('ana');
      const missing = await forgot('ninguem');
      const missingEmail = await forgot('ninguem@exemplo.pt');
      expect(missing.statusCode).toBe(202);
      expect(missingEmail.statusCode).toBe(202);
      expect(missing.json()).toEqual(existing.json());
      expect(t.mailer.sent).toHaveLength(1);
    });

    it('conta sem email: responde 202 mas não envia nada', async () => {
      await t.createUser('ana');
      const res = await forgot('ana');
      expect(res.statusCode).toBe(202);
      expect(t.mailer.sent).toHaveLength(0);
    });

    it('recusa pedido sem login', async () => {
      const res = await post('forgot-password', {});
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('não guarda o código em claro na base de dados', async () => {
      await anaWithEmail();
      await forgot('ana');
      const row = t.container.db.prepare('SELECT code_hash FROM password_resets').get() as {
        code_hash: string;
      };
      expect(row.code_hash).not.toContain(lastCode());
    });
  });

  describe('nova password com código (reset-password)', () => {
    it('com o código certo muda a password e devolve sessão iniciada', async () => {
      await anaWithEmail();
      await forgot('ana');
      const res = await reset('ana', lastCode());
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.user).toMatchObject({ username: 'ana', email: 'ana@exemplo.pt' });
      expect(body.user).not.toHaveProperty('passwordHash');

      const me = await t.app.inject({
        url: `${API}/auth/me`,
        headers: { authorization: `Bearer ${body.token}` },
      });
      expect(me.statusCode).toBe(200);
      expect((await login('ana', 'password-nova')).statusCode).toBe(200);
      expect((await login('ana', DEFAULT_PASSWORD)).statusCode).toBe(401);
    });

    it('aceita o email como login', async () => {
      await anaWithEmail();
      await forgot('ana@exemplo.pt');
      const res = await reset('ana@exemplo.pt', lastCode());
      expect(res.statusCode).toBe(200);
    });

    it('termina as sessões antigas', async () => {
      const { auth } = await anaWithEmail();
      await forgot('ana');
      await reset('ana', lastCode());
      const old = await t.app.inject({ url: `${API}/auth/me`, headers: auth });
      expect(old.statusCode).toBe(401);
    });

    it('o código só pode ser usado uma vez', async () => {
      await anaWithEmail();
      await forgot('ana');
      const code = lastCode();
      expect((await reset('ana', code)).statusCode).toBe(200);
      const again = await reset('ana', code, 'outra-password');
      expect(again.statusCode).toBe(400);
      expect(again.json().error.code).toBe('RESET_CODE_INVALID');
    });

    it('código errado dá RESET_CODE_INVALID e a password não muda', async () => {
      await anaWithEmail();
      await forgot('ana');
      const res = await reset('ana', wrongCode(lastCode()));
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('RESET_CODE_INVALID');
      expect((await login('ana', DEFAULT_PASSWORD)).statusCode).toBe(200);
    });

    it('sem pedido feito ou com conta inexistente dá RESET_CODE_INVALID', async () => {
      await anaWithEmail();
      for (const who of ['ana', 'ninguem']) {
        const res = await reset(who, '123456');
        expect(res.statusCode).toBe(400);
        expect(res.json().error.code).toBe('RESET_CODE_INVALID');
      }
    });

    it('código expirado dá RESET_CODE_INVALID', async () => {
      await anaWithEmail();
      await forgot('ana');
      t.container.db
        .prepare('UPDATE password_resets SET expires_at = ?')
        .run(new Date(Date.now() - 1000).toISOString());
      const res = await reset('ana', lastCode());
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('RESET_CODE_INVALID');
    });

    it('após 5 tentativas erradas, nem o código certo serve', async () => {
      await anaWithEmail();
      await forgot('ana');
      const code = lastCode();
      for (let i = 0; i < 5; i++) {
        expect((await reset('ana', wrongCode(code))).statusCode).toBe(400);
      }
      const res = await reset('ana', code);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('RESET_CODE_INVALID');
    });

    it('com 4 tentativas erradas o código certo ainda serve', async () => {
      await anaWithEmail();
      await forgot('ana');
      const code = lastCode();
      for (let i = 0; i < 4; i++) await reset('ana', wrongCode(code));
      expect((await reset('ana', code)).statusCode).toBe(200);
    });

    it('pedir de novo invalida o código anterior', async () => {
      await anaWithEmail();
      await forgot('ana');
      const first = lastCode();
      await forgot('ana');
      const second = lastCode();
      // Muito raramente os dois códigos aleatórios coincidem; aí só se verifica o segundo.
      if (first !== second) {
        expect((await reset('ana', first)).json().error.code).toBe('RESET_CODE_INVALID');
      }
      expect((await reset('ana', second)).statusCode).toBe(200);
    });

    it('valida a nova password sem gastar o código', async () => {
      await anaWithEmail();
      await forgot('ana');
      const code = lastCode();
      const res = await reset('ana', code, 'curta');
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
      expect((await reset('ana', code)).statusCode).toBe(200);
    });

    it('recusa campos em falta', async () => {
      const res = await post('reset-password', { login: 'ana' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });
  });

  describe('mudar email (change-email)', () => {
    const changeEmail = (auth: Record<string, string>, currentPassword: string, email: string) =>
      post('change-email', { currentPassword, email }, auth);

    it('muda o email com a password certa (normalizado)', async () => {
      const { auth } = await t.createUser('ana');
      const res = await changeEmail(auth, DEFAULT_PASSWORD, ' Nova@Exemplo.pt');
      expect(res.statusCode).toBe(200);
      expect(res.json().user.email).toBe('nova@exemplo.pt');
      await forgot('nova@exemplo.pt');
      expect(t.mailer.sent[0]!.to).toBe('nova@exemplo.pt');
    });

    it('exige sessão iniciada', async () => {
      const res = await post('change-email', {
        currentPassword: DEFAULT_PASSWORD,
        email: 'a@exemplo.pt',
      });
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('exige a password atual', async () => {
      const { auth } = await t.createUser('ana');
      const res = await changeEmail(auth, 'errada-123', 'a@exemplo.pt');
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('INVALID_CURRENT_PASSWORD');
    });

    it('recusa email inválido', async () => {
      const { auth } = await t.createUser('ana');
      const res = await changeEmail(auth, DEFAULT_PASSWORD, 'invalido');
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('recusa o email de outra conta, mas aceita o próprio', async () => {
      const { auth } = await anaWithEmail();
      await t.createUser('rui');
      t.container.usersService.setEmail('rui', 'rui@exemplo.pt');

      const taken = await changeEmail(auth, DEFAULT_PASSWORD, 'rui@exemplo.pt');
      expect(taken.statusCode).toBe(409);
      expect(taken.json().error.code).toBe('EMAIL_TAKEN');

      const same = await changeEmail(auth, DEFAULT_PASSWORD, 'ana@exemplo.pt');
      expect(same.statusCode).toBe(200);
    });
  });

  it('recuperar a password desbloqueia a conta bloqueada por passwords erradas', async () => {
    await anaWithEmail();
    for (let i = 0; i < 10; i++) await login('ana', 'errada');
    expect((await login('ana', DEFAULT_PASSWORD)).statusCode).toBe(429);

    expect((await forgot('ana')).statusCode).toBeLessThan(300);
    expect((await reset('ana', lastCode())).statusCode).toBeLessThan(300);
    expect((await login('ana', 'password-nova')).statusCode).toBe(200);
  });
});
