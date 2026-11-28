import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const EN = { 'accept-language': 'en-GB,en;q=0.9' };

describe('mensagens traduzidas nos erros reais da API', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
  });
  afterEach(() => t.close());

  const upload = (who: TestUser, headers: Record<string, string>, bytes: number) => {
    const body = multipart([{ filename: 'f.bin', content: Buffer.alloc(bytes, 1) }]);
    return t.app.inject({
      method: 'POST',
      url: `${API}/files/upload`,
      headers: { ...who.auth, ...body.headers, ...headers },
      payload: body.payload,
    });
  };
  const put = (url: string, payload: object) =>
    t.app.inject({ method: 'PUT', url: `${API}${url}`, headers: admin.auth, payload });

  it('quota do utilizador excedida: frase em inglês e código igual', async () => {
    await put(`/users/${ana.user.id}/quota`, { quotaBytes: 1000 });
    const res = await upload(ana, EN, 200 * 1024);
    expect(res.statusCode).toBe(413);
    expect(res.json().error).toMatchObject({
      code: 'QUOTA_EXCEEDED',
      message: "Out of space: you've reached your storage quota",
    });
  });

  it('quota da cloud excedida: frase da cloud, em inglês e em português', async () => {
    await put('/admin/storage/quota', { quotaBytes: 1000 });
    const en = await upload(ana, EN, 200 * 1024);
    expect(en.json().error.message).toBe("Out of space: the cloud's storage quota was reached");
    expect(en.json().error.details).toEqual({ limitedBy: 'cloud' });
    const pt = await upload(ana, {}, 200 * 1024);
    expect(pt.json().error.message).toBe(
      'Sem espaço: a quota de armazenamento da cloud foi atingida',
    );
  });

  it('validade do convite fora dos limites: recusada pelo schema, também em inglês', async () => {
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/invites`,
      headers: { ...admin.auth, ...EN },
      payload: { expiresInDays: 365 },
    });
    expect(res.statusCode).toBe(400);
    expect(res.json().error).toMatchObject({
      code: 'VALIDATION_ERROR',
      message: 'Invalid request',
    });
  });

  it('pedido que não é multipart: erro de validação', async () => {
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/files/upload`,
      headers: { ...ana.auth, ...EN, 'content-type': 'text/plain' },
      payload: 'x',
    });
    expect(res.statusCode).toBeGreaterThanOrEqual(400);
    expect(res.json().error.code).toBe('VALIDATION_ERROR');
  });

  it('password errada ao apagar a conta: mensagem em inglês', async () => {
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/auth/delete-account`,
      headers: { ...ana.auth, ...EN },
      payload: { currentPassword: 'errada-123' },
    });
    expect(res.json().error.message).toBe('Your current password is wrong');
  });

  it('Accept-Language com língua desconhecida cai no português', async () => {
    const res = await t.app.inject({
      url: `${API}/nao-existe`,
      headers: { 'accept-language': 'de-DE,de;q=0.9' },
    });
    expect(res.json().error.message).toBe('Rota não encontrada: GET /api/v1/nao-existe');
  });

  describe('forgot-password', () => {
    const forgot = (headers: Record<string, string>, login = 'ninguem') =>
      t.app.inject({
        method: 'POST',
        url: `${API}/auth/forgot-password`,
        headers,
        payload: { login },
      });

    it('202 com a frase em inglês', async () => {
      const res = await forgot(EN);
      expect(res.statusCode).toBe(202);
      expect(res.json().message).toBe(
        'If the account exists and has an email, a recovery code was sent.',
      );
    });

    it('202 com a frase em português por defeito (conta inexistente não se revela)', async () => {
      const res = await forgot({});
      expect(res.statusCode).toBe(202);
      expect(res.json().message).toBe(
        'Se a conta existir e tiver email, foi enviado um código de recuperação.',
      );
      expect(t.mailer.sent).toHaveLength(0);
    });

    it('a resposta é igual para uma conta que existe', async () => {
      t.container.usersService.setEmail('ana', 'ana@exemplo.pt');
      const res = await forgot(EN, 'ana');
      expect(res.statusCode).toBe(202);
      expect(res.json().message).toBe(
        'If the account exists and has an email, a recovery code was sent.',
      );
      expect(t.mailer.sent).toHaveLength(1);
    });
  });
});
