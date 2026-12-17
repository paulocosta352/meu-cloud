import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { issueFileToken } from '../../src/http/auth-guards.ts';
import { multipart } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('links assinados para ficheiros', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  const upload = async (who: TestUser, filename: string, content: string, query = '') => {
    const body = multipart([{ filename, content }]);
    const res = await t.app.inject({
      method: 'POST',
      url: `${API}/files/upload${query}`,
      headers: { ...who.auth, ...body.headers },
      payload: body.payload,
    });
    expect(res.statusCode).toBe(201);
  };

  const requestLink = (who: TestUser, query: string) =>
    t.app.inject({ method: 'POST', url: `${API}/files/link${query}`, headers: who.auth });

  /** Requests a link and returns the `access` token. */
  const linkFor = async (who: TestUser, query: string): Promise<string> => {
    const res = await requestLink(who, query);
    expect(res.statusCode).toBe(200);
    return res.json().access;
  };

  /** Request WITHOUT an Authorization header (like the video player or a browser download). */
  const anon = (url: string) => t.app.inject({ url: `${API}${url}` });

  /** Request with the token in the Authorization header. */
  const withBearer = (token: string, url: string, method: 'GET' | 'POST' = 'GET') =>
    t.app.inject({ method, url: `${API}${url}`, headers: { authorization: `Bearer ${token}` } });

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    await upload(ana, 'a.txt', 'conteúdo da ana');
    await upload(ana, 'b.txt', 'outro');
    await upload(rui, 'a.txt', 'conteúdo do rui');
    await upload(ana, 'p.txt', 'partilhado', '?space=shared');
  });
  afterEach(() => t.close());

  describe('POST /files/link', () => {
    it('devolve access e expiresIn 15m', async () => {
      const res = await requestLink(ana, '?path=a.txt');
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ access: expect.any(String), expiresIn: '15m' });
    });

    it('o token tem scope file, o espaço e o caminho, e expira em 15 minutos', async () => {
      const access = await linkFor(ana, '?space=shared&path=p.txt');
      const payload = t.app.jwt.decode<{
        iat: number;
        exp: number;
        scope: string;
        space: string;
        path: string;
      }>(access)!;
      expect(payload.exp - payload.iat).toBe(15 * 60);
      expect(payload).toMatchObject({ scope: 'file', space: 'shared', path: 'p.txt' });
    });

    it('ficheiro inexistente -> 404 FILE_NOT_FOUND', async () => {
      const res = await requestLink(ana, '?path=nao-existe.txt');
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('ficheiro de outro utilizador não existe no meu espaço -> 404', async () => {
      const res = await requestLink(rui, '?path=b.txt');
      expect(res.statusCode).toBe(404);
    });

    it('sem sessão -> UNAUTHENTICATED', async () => {
      const res = await t.app.inject({ method: 'POST', url: `${API}/files/link?path=a.txt` });
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('path é obrigatório -> VALIDATION_ERROR', async () => {
      const res = await requestLink(ana, '');
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });
  });

  describe('usar o link em /files/view e /files/download', () => {
    it('view sem cabeçalho Authorization funciona com o link', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files/view?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('conteúdo da ana');
      expect(res.headers['content-disposition']).toMatch(/^inline/);
    });

    it('download sem cabeçalho Authorization funciona com o link', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files/download?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('conteúdo da ana');
      expect(res.headers['content-disposition']).toContain('attachment');
    });

    it('funciona no espaço partilhado com space=shared', async () => {
      const access = await linkFor(ana, '?space=shared&path=p.txt');
      const res = await anon(`/files/view?space=shared&path=p.txt&access=${access}`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('partilhado');
    });

    it('link pedido com space=personal funciona sem space (defeito personal)', async () => {
      const access = await linkFor(ana, '?space=personal&path=a.txt');
      const res = await anon(`/files/view?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(200);
    });

    it('link para outro ficheiro -> UNAUTHENTICATED', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files/view?path=b.txt&access=${access}`);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('link sem path na query -> não dá acesso', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files/view?access=${access}`);
      expect(res.statusCode).not.toBe(200);
    });

    it('link do pessoal usado no partilhado -> UNAUTHENTICATED', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files/view?space=shared&path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(401);
    });

    it('link do partilhado usado sem space (pessoal) -> UNAUTHENTICATED', async () => {
      const access = await linkFor(ana, '?space=shared&path=p.txt');
      const res = await anon(`/files/view?path=p.txt&access=${access}`);
      expect(res.statusCode).toBe(401);
    });

    it('o link de B dá o ficheiro do espaço de B, nunca o de A com o mesmo nome', async () => {
      const access = await linkFor(rui, '?path=a.txt');
      const res = await anon(`/files/view?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('conteúdo do rui');
    });

    it('access inválido -> UNAUTHENTICATED', async () => {
      const res = await anon('/files/view?path=a.txt&access=lixo');
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('access assinado com outro segredo -> UNAUTHENTICATED', async () => {
      const other = await createTestApp({
        jwtSecret: 'outro-segredo-diferente-com-mais-de-32-caracteres',
      });
      try {
        const forged = issueFileToken(other.app, ana.user, 'personal', 'a.txt');
        const res = await anon(`/files/view?path=a.txt&access=${forged}`);
        expect(res.statusCode).toBe(401);
      } finally {
        await other.close();
      }
    });

    it('link expirado -> UNAUTHENTICATED', async () => {
      const expired = t.app.jwt.sign(
        {
          sub: String(ana.user.id),
          ver: ana.user.tokenVersion,
          scope: 'file',
          space: 'personal',
          path: 'a.txt',
        },
        { expiresIn: -10 },
      );
      const res = await anon(`/files/view?path=a.txt&access=${expired}`);
      expect(res.statusCode).toBe(401);
    });

    it('um token de sessão em ?access não serve (falta scope file)', async () => {
      const res = await anon(`/files/view?path=a.txt&access=${ana.token}`);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('depois de mudar a password (token_version) o link deixa de valer', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      t.container.usersRepository.updatePassword(ana.user.id, 'hash-novo');
      const res = await anon(`/files/view?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(401);
    });

    it('depois de remover o utilizador o link deixa de valer', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      t.container.usersRepository.delete(ana.user.id);
      const res = await anon(`/files/download?path=a.txt&access=${access}`);
      expect(res.statusCode).toBe(401);
    });
  });

  describe('o link não serve como sessão', () => {
    it('?access em rotas sem allowFileLink -> UNAUTHENTICATED', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await anon(`/files?access=${access}`);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('?access não autentica o pedido de novos links', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/link?path=a.txt&access=${access}`,
      });
      expect(res.statusCode).not.toBe(200);
    });

    it('token de link no cabeçalho Authorization -> UNAUTHENTICATED na listagem', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await withBearer(access, '/files');
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('UNAUTHENTICATED');
    });

    it('token de link no cabeçalho também não serve no próprio /files/view', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await withBearer(access, '/files/view?path=a.txt');
      expect(res.statusCode).toBe(401);
    });

    it('token de link no cabeçalho não permite pedir novos links', async () => {
      const access = await linkFor(ana, '?path=a.txt');
      const res = await withBearer(access, '/files/link?path=b.txt', 'POST');
      expect(res.statusCode).toBe(401);
    });

    it('o token de sessão continua a funcionar no cabeçalho', async () => {
      const res = await withBearer(ana.token, '/files/view?path=a.txt');
      expect(res.statusCode).toBe(200);
    });
  });
});
