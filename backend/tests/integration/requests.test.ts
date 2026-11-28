import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { multipart, type MultipartFile } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('pedidos de ficheiros', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  const dirOf = (u: TestUser) => t.container.layout.userDir(u.user.id);
  const listDir = (dir: string) => (fs.existsSync(dir) ? fs.readdirSync(dir).sort() : []);

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    fs.mkdirSync(path.join(dirOf(ana), 'Casamento'), { recursive: true });
    fs.writeFileSync(path.join(dirOf(ana), 'Casamento', 'segredo.txt'), 'privado');
  });
  afterEach(() => t.close());

  const create = (who: TestUser | undefined, body: object, space = 'personal') =>
    t.app.inject({
      method: 'POST',
      url: `${API}/file-requests?space=${space}`,
      headers: who?.auth,
      payload: body,
    });
  const body = (extra: object = {}) => ({
    path: 'Casamento',
    title: 'Fotos do casamento',
    expiresInDays: 7,
    ...extra,
  });
  const tokenFor = async (extra: object = {}, who = ana, space = 'personal') =>
    (await create(who, body(extra), space)).json().request.token as string;
  const idOf = (token: string) => Number(token.split('.')[0]);
  const pub = (url: string, method: 'GET' | 'POST' = 'GET', payload?: object) =>
    t.app.inject({ method, url: `${API}/public/requests/${url}`, payload });
  const send = (url: string, files: MultipartFile[]) => {
    const mp = multipart(files);
    return t.app.inject({
      method: 'POST',
      url: `${API}/public/requests/${url}`,
      headers: mp.headers,
      payload: mp.payload,
    });
  };
  const file = (filename: string, content = 'conteudo'): MultipartFile => ({ filename, content });
  const unlock = async (token: string, password: string) =>
    (await pub(`${token}/unlock`, 'POST', { password })).json().access as string;

  describe('gerir pedidos (com sessão)', () => {
    it('criar devolve 201 com o token e o pedido aparece na lista do dono', async () => {
      const res = await create(ana, body());
      expect(res.statusCode).toBe(201);
      const r = res.json().request;
      expect(r).toMatchObject({
        path: 'Casamento',
        title: 'Fotos do casamento',
        space: 'personal',
        hasPassword: false,
      });
      expect(r.token).toMatch(/^\d+\.[\w-]{32}$/);

      const mine = await t.app.inject({
        method: 'GET',
        url: `${API}/file-requests`,
        headers: ana.auth,
      });
      expect(mine.json().requests.map((x: { id: number }) => x.id)).toEqual([r.id]);
    });

    it('sem sessão: 401 em criar, listar e apagar', async () => {
      expect((await create(undefined, body())).statusCode).toBe(401);
      const list = await t.app.inject({ method: 'GET', url: `${API}/file-requests` });
      expect(list.statusCode).toBe(401);
      const del = await t.app.inject({ method: 'DELETE', url: `${API}/file-requests/1` });
      expect(del.statusCode).toBe(401);
    });

    it('cada um só vê os seus pedidos', async () => {
      await create(ana, body());
      const mine = await t.app.inject({
        method: 'GET',
        url: `${API}/file-requests`,
        headers: rui.auth,
      });
      expect(mine.json().requests).toEqual([]);
    });

    it('a lista vem do mais recente para o mais antigo', async () => {
      const a = (await create(ana, body({ title: 'A' }))).json().request.id;
      await new Promise((r) => setTimeout(r, 5));
      const b = (await create(ana, body({ title: 'B' }))).json().request.id;
      const list = await t.app.inject({
        method: 'GET',
        url: `${API}/file-requests`,
        headers: ana.auth,
      });
      expect(list.json().requests.map((x: { id: number }) => x.id)).toEqual([b, a]);
    });

    it('pasta inexistente: 404 FILE_NOT_FOUND', async () => {
      const res = await create(ana, body({ path: 'Nada' }));
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('ficheiro em vez de pasta: NOT_A_FOLDER', async () => {
      const res = await create(ana, body({ path: 'Casamento/segredo.txt' }));
      expect(res.json().error.code).toBe('NOT_A_FOLDER');
    });

    it('título vazio ou só com espaços é recusado', async () => {
      expect((await create(ana, body({ title: '' }))).statusCode).toBe(400);
      const res = await create(ana, body({ title: '   ' }));
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_NAME');
    });

    it('validade: 1, 7, 30 e null são aceites; outros valores e omissão são recusados', async () => {
      for (const expiresInDays of [1, 7, 30]) {
        expect((await create(ana, body({ expiresInDays }))).statusCode).toBe(201);
      }
      const never = await create(ana, body({ expiresInDays: null }));
      expect(never.json().request.expiresAt).toBeNull();
      expect((await create(ana, body({ expiresInDays: 3 }))).statusCode).toBe(400);
      const semValidade = { path: 'Casamento', title: 'Fotos' };
      expect((await create(ana, semValidade)).statusCode).toBe(400);
    });

    it('com password: hasPassword true e o corpo não devolve a password nem o hash', async () => {
      const res = await create(ana, body({ password: 'gato123' }));
      expect(res.json().request.hasPassword).toBe(true);
      expect(res.body).not.toContain('gato123');
      expect(res.body).not.toContain('$2');
    });

    it('apagar: 204 e o link deixa de funcionar; os ficheiros recebidos ficam', async () => {
      const token = await tokenFor();
      await send(`${token}/upload`, [file('foto.jpg')]);
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/file-requests/${idOf(token)}`,
        headers: ana.auth,
      });
      expect(del.statusCode).toBe(204);
      expect((await pub(token)).statusCode).toBe(404);
      expect((await send(`${token}/upload`, [file('outra.jpg')])).statusCode).toBe(404);
      expect(listDir(path.join(dirOf(ana), 'Casamento'))).toEqual(['foto.jpg', 'segredo.txt']);
    });

    it('apagar o pedido de outra pessoa: 404 REQUEST_NOT_FOUND e o link continua a funcionar', async () => {
      const token = await tokenFor();
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/file-requests/${idOf(token)}`,
        headers: rui.auth,
      });
      expect(del.statusCode).toBe(404);
      expect(del.json().error.code).toBe('REQUEST_NOT_FOUND');
      expect((await pub(token)).statusCode).toBe(200);
    });

    it('apagar um id inválido: 400', async () => {
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/file-requests/0`,
        headers: ana.auth,
      });
      expect(del.statusCode).toBe(400);
    });

    it('apagar a conta do dono apaga os pedidos dele (cascade)', async () => {
      await create(ana, body());
      await create(rui, body({ path: '' }));
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/delete-account`,
        headers: ana.auth,
        payload: { currentPassword: 'password-de-teste' },
      });
      expect(res.statusCode).toBeLessThan(300);
      const rows = t.container.db.prepare('SELECT owner_id FROM file_requests').all() as {
        owner_id: number;
      }[];
      expect(rows.map((r) => r.owner_id)).toEqual([rui.user.id]);
    });
  });

  describe('quem abre o link (sem sessão)', () => {
    it('vê título, dono e se precisa de password; nunca o caminho nem o conteúdo', async () => {
      const token = await tokenFor();
      const res = await pub(token);
      expect(res.statusCode).toBe(200);
      const info = res.json();
      expect(info).toEqual({
        title: 'Fotos do casamento',
        owner: 'ana',
        needsPassword: false,
        expiresAt: expect.any(String),
      });
      expect(res.body).not.toContain('Casamento"');
      expect(res.body).not.toContain('segredo');
    });

    it('com password: needsPassword true até apresentar o acesso', async () => {
      const token = await tokenFor({ password: 'gato123' });
      expect((await pub(token)).json()).toMatchObject({
        title: 'Fotos do casamento',
        needsPassword: true,
      });
      const access = await unlock(token, 'gato123');
      expect((await pub(`${token}?access=${access}`)).json().needsPassword).toBe(false);
    });

    it('acesso inválido (lixo) mantém needsPassword true', async () => {
      const token = await tokenFor({ password: 'gato123' });
      expect((await pub(`${token}?access=lixo`)).json().needsPassword).toBe(true);
    });

    it('token falsificado, sem ponto ou inexistente: 404 REQUEST_NOT_FOUND', async () => {
      const token = await tokenFor();
      for (const bad of [
        `${idOf(token)}.${'A'.repeat(32)}`,
        '12345',
        `999.${'A'.repeat(32)}`,
        'lixo',
      ]) {
        const res = await pub(bad);
        expect(res.statusCode).toBe(404);
        expect(res.json().error.code).toBe('REQUEST_NOT_FOUND');
      }
    });

    it('pedido expirado: 404, no info e no envio', async () => {
      const token = await tokenFor({ expiresInDays: 1 });
      vi.useFakeTimers({ now: Date.now() + 2 * 86_400_000, toFake: ['Date'] });
      try {
        expect((await pub(token)).json().error.code).toBe('REQUEST_NOT_FOUND');
        const res = await send(`${token}/upload`, [file('foto.jpg')]);
        expect(res.statusCode).toBe(404);
        expect(res.json().error.code).toBe('REQUEST_NOT_FOUND');
      } finally {
        vi.useRealTimers();
      }
      expect(listDir(path.join(dirOf(ana), 'Casamento'))).toEqual(['segredo.txt']);
    });
  });

  describe('password (unlock)', () => {
    it('password errada: 401 LINK_PASSWORD_WRONG', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const res = await pub(`${token}/unlock`, 'POST', { password: 'cão' });
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('LINK_PASSWORD_WRONG');
    });

    it('password certa devolve um acesso que permite enviar', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const res = await pub(`${token}/unlock`, 'POST', { password: 'gato123' });
      expect(res.statusCode).toBe(200);
      const { access } = res.json();
      expect(access).toEqual(expect.any(String));
      expect((await send(`${token}/upload?access=${access}`, [file('a.jpg')])).statusCode).toBe(
        201,
      );
    });

    it('unlock sem o campo password: 400', async () => {
      const token = await tokenFor({ password: 'gato123' });
      expect((await pub(`${token}/unlock`, 'POST', {})).statusCode).toBe(400);
    });

    it('unlock de um token inexistente: 404', async () => {
      const res = await pub(`999.${'A'.repeat(32)}/unlock`, 'POST', { password: 'x' });
      expect(res.statusCode).toBe(404);
    });

    it('o acesso de outro pedido é recusado', async () => {
      const a = await tokenFor({ password: 'gato123' });
      const b = await tokenFor({ password: 'gato123' });
      const accessA = await unlock(a, 'gato123');
      const res = await send(`${b}/upload?access=${accessA}`, [file('a.jpg')]);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('LINK_PASSWORD_REQUIRED');
    });

    it('o acesso de um link público (scope share) é recusado', async () => {
      const link = await t.app.inject({
        method: 'POST',
        url: `${API}/links`,
        headers: ana.auth,
        payload: { path: 'Casamento', password: 'gato123' },
      });
      const linkToken = link.json().link.token as string;
      const unlocked = await t.app.inject({
        method: 'POST',
        url: `${API}/public/${linkToken}/unlock`,
        payload: { password: 'gato123' },
      });
      const shareAccess = unlocked.json().access as string;
      const token = await tokenFor({ password: 'gato123' });
      const res = await send(`${token}/upload?access=${shareAccess}`, [file('a.jpg')]);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('LINK_PASSWORD_REQUIRED');
    });

    it('o token de sessão normal não serve como acesso', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const res = await send(`${token}/upload?access=${ana.token}`, [file('a.jpg')]);
      expect(res.statusCode).toBe(401);
    });

    it('o acesso de um pedido não serve como sessão da API', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const access = await unlock(token, 'gato123');
      const res = await t.app.inject({
        method: 'GET',
        url: `${API}/file-requests`,
        headers: { authorization: `Bearer ${access}` },
      });
      expect(res.statusCode).toBe(401);
    });

    it('limita tentativas de password por minuto', async () => {
      await t.close();
      t = await createTestApp({ authRateLimitPerMinute: 2 });
      ana = await t.createUser('ana');
      fs.mkdirSync(path.join(dirOf(ana), 'Casamento'), { recursive: true });
      const token = await tokenFor({ password: 'gato123' });
      await pub(`${token}/unlock`, 'POST', { password: 'x' });
      await pub(`${token}/unlock`, 'POST', { password: 'x' });
      const res = await pub(`${token}/unlock`, 'POST', { password: 'x' });
      expect(res.statusCode).toBe(429);
      expect(res.json().error.code).toBe('RATE_LIMITED');
    });

    it('limita também os envios por minuto', async () => {
      await t.close();
      t = await createTestApp({ authRateLimitPerMinute: 2 });
      ana = await t.createUser('ana');
      fs.mkdirSync(path.join(dirOf(ana), 'Casamento'), { recursive: true });
      const token = await tokenFor();
      await send(`${token}/upload`, [file('1.jpg')]);
      await send(`${token}/upload`, [file('2.jpg')]);
      const res = await send(`${token}/upload`, [file('3.jpg')]);
      expect(res.statusCode).toBe(429);
    });
  });

  describe('enviar ficheiros', () => {
    it('sem password: guarda na pasta do pedido e responde só com os nomes recebidos', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload`, [
        file('foto1.jpg', 'um'),
        file('foto2.jpg', 'dois'),
      ]);
      expect(res.statusCode).toBe(201);
      expect(res.json()).toEqual({ received: ['foto1.jpg', 'foto2.jpg'] });
      const dir = path.join(dirOf(ana), 'Casamento');
      expect(fs.readFileSync(path.join(dir, 'foto1.jpg'), 'utf8')).toBe('um');
      expect(fs.readFileSync(path.join(dir, 'foto2.jpg'), 'utf8')).toBe('dois');
    });

    it('a resposta nunca revela o que já estava na pasta', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload`, [file('foto.jpg')]);
      expect(res.body).not.toContain('segredo');
      expect(Object.keys(res.json())).toEqual(['received']);
    });

    it('com password e sem acesso: 401 LINK_PASSWORD_REQUIRED e nada é guardado', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const res = await send(`${token}/upload`, [file('foto.jpg')]);
      expect(res.statusCode).toBe(401);
      expect(res.json().error.code).toBe('LINK_PASSWORD_REQUIRED');
      expect(listDir(path.join(dirOf(ana), 'Casamento'))).toEqual(['segredo.txt']);
    });

    it('com password e acesso errado (lixo): LINK_PASSWORD_REQUIRED', async () => {
      const token = await tokenFor({ password: 'gato123' });
      const res = await send(`${token}/upload?access=lixo`, [file('foto.jpg')]);
      expect(res.json().error.code).toBe('LINK_PASSWORD_REQUIRED');
    });

    it('pedido sem password ignora um access qualquer', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload?access=lixo`, [file('foto.jpg')]);
      expect(res.statusCode).toBe(201);
    });

    it('?from= cria uma subpasta com esse nome', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload?from=${encodeURIComponent('Tia Maria')}`, [
        file('foto.jpg'),
      ]);
      expect(res.statusCode).toBe(201);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'Tia Maria', 'foto.jpg'))).toBe(true);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'foto.jpg'))).toBe(false);
    });

    it('?from= com "/" ou "../" não sai da pasta do pedido', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload?from=${encodeURIComponent('../../x')}`, [
        file('a.jpg'),
      ]);
      expect(res.statusCode).toBe(201);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'x', 'a.jpg'))).toBe(true);
      expect(listDir(dirOf(ana))).toEqual(['Casamento']);
    });

    it('?from=.. é recusado (INVALID_NAME) e nada é guardado', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload?from=..`, [file('a.jpg')]);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_NAME');
      expect(listDir(dirOf(ana))).toEqual(['Casamento']);
    });

    it('?from= com um nome que já é um ficheiro: NOT_A_FOLDER', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload?from=segredo.txt`, [file('a.jpg')]);
      expect(res.json().error.code).toBe('NOT_A_FOLDER');
    });

    it('?from= vazio guarda na pasta do pedido', async () => {
      const token = await tokenFor();
      await send(`${token}/upload?from=`, [file('a.jpg')]);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'a.jpg'))).toBe(true);
    });

    it('nomes repetidos ficam "nome (1)" e não substituem o que lá estava', async () => {
      const token = await tokenFor();
      await send(`${token}/upload`, [file('foto.jpg', 'primeira')]);
      const res = await send(`${token}/upload`, [file('foto.jpg', 'segunda')]);
      expect(res.json().received).toEqual(['foto (1).jpg']);
      const dir = path.join(dirOf(ana), 'Casamento');
      expect(fs.readFileSync(path.join(dir, 'foto.jpg'), 'utf8')).toBe('primeira');
      expect(fs.readFileSync(path.join(dir, 'foto (1).jpg'), 'utf8')).toBe('segunda');
    });

    it('não substitui um ficheiro do dono com o mesmo nome', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload`, [file('segredo.txt', 'novo')]);
      expect(res.json().received).toEqual(['segredo (1).txt']);
      expect(fs.readFileSync(path.join(dirOf(ana), 'Casamento', 'segredo.txt'), 'utf8')).toBe(
        'privado',
      );
    });

    it('um nome com caminho no filename fica só com o nome', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload`, [file('../../fora.txt')]);
      expect(res.json().received).toEqual(['fora.txt']);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'fora.txt'))).toBe(true);
    });

    it('sem ficheiros: 400 NO_FILES_UPLOADED', async () => {
      const token = await tokenFor();
      const res = await send(`${token}/upload`, []);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('NO_FILES_UPLOADED');
    });

    it('token falsificado no envio: 404 e nada é guardado', async () => {
      const token = await tokenFor();
      const res = await send(`${idOf(token)}.${'A'.repeat(32)}/upload`, [file('a.jpg')]);
      expect(res.statusCode).toBe(404);
      expect(listDir(path.join(dirOf(ana), 'Casamento'))).toEqual(['segredo.txt']);
    });

    it('a pasta do pedido apagada entretanto: o envio recria-a na pasta do dono', async () => {
      const token = await tokenFor();
      fs.rmSync(path.join(dirOf(ana), 'Casamento'), { recursive: true });
      const res = await send(`${token}/upload`, [file('a.jpg')]);
      expect(res.statusCode).toBe(201);
      expect(fs.existsSync(path.join(dirOf(ana), 'Casamento', 'a.jpg'))).toBe(true);
    });

    it('o envio conta para o espaço usado do dono', async () => {
      const token = await tokenFor();
      await send(`${token}/upload`, [file('a.bin', 'x'.repeat(500))]);
      const storage = await t.app.inject({
        method: 'GET',
        url: `${API}/storage`,
        headers: ana.auth,
      });
      expect(storage.json().me.bytes).toBe(507);
    });
  });

  describe('quota do dono', () => {
    let admin: TestUser;
    const setQuota = (id: number, quotaBytes: number | null) =>
      t.app.inject({
        method: 'PUT',
        url: `${API}/users/${id}/quota`,
        headers: admin.auth,
        payload: { quotaBytes },
      });

    beforeEach(async () => {
      admin = await t.createUser('admin', 'admin');
    });

    it('envio acima da quota de quem pediu: 413 QUOTA_EXCEEDED e nada fica na pasta', async () => {
      await setQuota(ana.user.id, 1000);
      const token = await tokenFor();
      const res = await send(`${token}/upload`, [file('grande.bin', 'x'.repeat(200 * 1024))]);
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('QUOTA_EXCEEDED');
      expect(listDir(path.join(dirOf(ana), 'Casamento'))).toEqual(['segredo.txt']);
    });

    it('a quota de quem envia é irrelevante: conta a do dono', async () => {
      await setQuota(rui.user.id, 10);
      const token = await tokenFor();
      expect((await send(`${token}/upload`, [file('a.bin', 'x'.repeat(300))])).statusCode).toBe(
        201,
      );
    });

    it('envio dentro da quota é aceite', async () => {
      await setQuota(ana.user.id, 100_000);
      const token = await tokenFor();
      expect((await send(`${token}/upload`, [file('a.bin', 'x'.repeat(300))])).statusCode).toBe(
        201,
      );
    });
  });

  describe('espaço partilhado', () => {
    it('o pedido num espaço partilhado guarda na pasta partilhada', async () => {
      fs.mkdirSync(path.join(t.container.layout.sharedDir, 'Equipa'), { recursive: true });
      const res = await create(ana, body({ path: 'Equipa' }), 'shared');
      expect(res.statusCode).toBe(201);
      expect(res.json().request.space).toBe('shared');
      const token = res.json().request.token as string;
      const up = await send(`${token}/upload`, [file('relatorio.pdf')]);
      expect(up.statusCode).toBe(201);
      expect(
        fs.existsSync(path.join(t.container.layout.sharedDir, 'Equipa', 'relatorio.pdf')),
      ).toBe(true);
      expect(listDir(dirOf(ana))).toEqual(['Casamento']);
    });

    it('pasta que só existe no espaço pessoal não serve para o espaço partilhado', async () => {
      const res = await create(ana, body(), 'shared');
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('espaço desconhecido: 400', async () => {
      expect((await create(ana, body(), 'outro')).statusCode).toBe(400);
    });
  });

  describe('limpeza periódica', () => {
    it('chama purgeExpired a cada minuto', async () => {
      await t.close();
      vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
      try {
        t = await createTestApp();
        const spy = vi.spyOn(t.container.fileRequestsService, 'purgeExpired');
        expect(spy).not.toHaveBeenCalled();
        await vi.advanceTimersByTimeAsync(60_000);
        expect(spy).toHaveBeenCalledTimes(1);
        await vi.advanceTimersByTimeAsync(60_000);
        expect(spy).toHaveBeenCalledTimes(2);
      } finally {
        vi.useRealTimers();
      }
    });

    it('a limpeza apaga os pedidos expirados da base de dados', async () => {
      await create(ana, body({ expiresInDays: 1 }));
      await create(ana, body({ expiresInDays: null }));
      vi.useFakeTimers({ now: Date.now() + 2 * 86_400_000, toFake: ['Date'] });
      try {
        expect(t.container.fileRequestsService.purgeExpired()).toBe(1);
      } finally {
        vi.useRealTimers();
      }
      const list = await t.app.inject({
        method: 'GET',
        url: `${API}/file-requests`,
        headers: ana.auth,
      });
      expect(list.json().requests).toHaveLength(1);
    });
  });
});
