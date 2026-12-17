import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { multipart, type MultipartFile } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('ficheiros', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const upload = (who: TestUser, files: MultipartFile[], query = '') => {
    const body = multipart(files);
    return t.app.inject({
      method: 'POST',
      url: `${API}/files/upload${query}`,
      headers: { ...who.auth, ...body.headers },
      payload: body.payload,
    });
  };
  const list = (who: TestUser, query = '') =>
    t.app.inject({ url: `${API}/files${query}`, headers: who.auth });
  const get = (who: TestUser, url: string, headers: Record<string, string> = {}) =>
    t.app.inject({ url: `${API}/files${url}`, headers: { ...who.auth, ...headers } });

  describe('upload e listagem', () => {
    it('envia vários ficheiros e lista-os com tipo e tamanho', async () => {
      const res = await upload(ana, [
        { filename: 'notas.txt', content: 'olá' },
        { filename: 'foto.PNG', content: Buffer.alloc(10) },
      ]);
      expect(res.statusCode).toBe(201);
      expect(res.json().uploaded).toHaveLength(2);

      const { entries } = (await list(ana)).json();
      expect(entries).toEqual([
        expect.objectContaining({
          name: 'foto.PNG',
          type: 'file',
          size: 10,
          mimeType: 'image/png',
        }),
        expect.objectContaining({ name: 'notas.txt', size: 4, mimeType: 'text/plain' }),
      ]);
    });

    it('não substitui ficheiros com o mesmo nome', async () => {
      await upload(ana, [{ filename: 'a.txt', content: '1' }]);
      const res = await upload(ana, [{ filename: 'a.txt', content: '2' }]);
      expect(res.json().uploaded[0].name).toBe('a (1).txt');
    });

    it('cria a pasta de destino se não existir', async () => {
      await upload(ana, [{ filename: 'a.txt', content: '1' }], '?path=viagens/2024');
      const res = await list(ana, '?path=viagens/2024');
      expect(res.json().path).toBe('viagens/2024');
      expect(res.json().entries[0].path).toBe('viagens/2024/a.txt');
    });

    it('pastas aparecem primeiro, com ordenação natural', async () => {
      await upload(ana, [
        { filename: 'foto10.jpg', content: '' },
        { filename: 'foto2.jpg', content: '' },
      ]);
      await t.app.inject({
        method: 'POST',
        url: `${API}/files/folders`,
        headers: ana.auth,
        payload: { name: 'zzz' },
      });
      const names = (await list(ana)).json().entries.map((e: { name: string }) => e.name);
      expect(names).toEqual(['zzz', 'foto2.jpg', 'foto10.jpg']);
    });

    it('recusa ficheiros maiores que o limite e não deixa restos', async () => {
      await t.close();
      t = await createTestApp({ maxFileSizeBytes: 100 });
      ana = await t.createUser('ana');
      const res = await upload(ana, [{ filename: 'grande.bin', content: Buffer.alloc(1000) }]);
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('FILE_TOO_LARGE');
      expect(fs.readdirSync(t.container.layout.userDir(ana.user.id))).toEqual([]);
    });

    it('envio sem ficheiros -> NO_FILES_UPLOADED', async () => {
      const body = multipart([], { nota: 'só texto' });
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload`,
        headers: { ...ana.auth, ...body.headers },
        payload: body.payload,
      });
      expect(res.json().error.code).toBe('NO_FILES_UPLOADED');
    });

    it('pedido que não é multipart -> VALIDATION_ERROR', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload`,
        headers: ana.auth,
        payload: { a: 1 },
      });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('upload sem sessão -> UNAUTHENTICATED', async () => {
      const body = multipart([{ filename: 'a.txt', content: '1' }]);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload`,
        headers: body.headers,
        payload: body.payload,
      });
      expect(res.statusCode).toBe(401);
    });
  });

  describe('espaços pessoais e partilhado', () => {
    it('cada utilizador só vê o seu espaço pessoal', async () => {
      await upload(ana, [{ filename: 'privado.txt', content: 'da ana' }]);

      expect((await list(rui)).json().entries).toEqual([]);
      const res = await get(rui, '/download?path=privado.txt');
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('não é possível sair do próprio espaço com "../"', async () => {
      await upload(ana, [{ filename: 'privado.txt', content: 'da ana' }]);
      const attempts = [
        `/download?path=../${ana.user.id}/privado.txt`,
        '/?path=..',
        '/?path=../../system',
        `/download?space=shared&path=../users/${ana.user.id}/privado.txt`,
      ];
      for (const url of attempts) {
        const res = await get(rui, url);
        expect(res.statusCode, url).toBe(400);
        expect(res.json().error.code).toBe('INVALID_PATH');
      }
    });

    it('o espaço partilhado é comum a todos', async () => {
      await upload(ana, [{ filename: 'comum.txt', content: 'para todos' }], '?space=shared');

      expect((await list(rui, '?space=shared')).json().entries[0].name).toBe('comum.txt');
      const res = await get(rui, '/download?space=shared&path=comum.txt');
      expect(res.body).toBe('para todos');

      // and doesn't appear in anyone's personal space
      expect((await list(ana)).json().entries).toEqual([]);
    });

    it('espaço inválido -> VALIDATION_ERROR', async () => {
      const res = await list(ana, '?space=dos-outros');
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });

    it('no disco fica users/<id>/ e shared/', async () => {
      await upload(ana, [{ filename: 'p.txt', content: '' }]);
      await upload(ana, [{ filename: 's.txt', content: '' }], '?space=shared');
      const root = t.storageDir;
      expect(fs.existsSync(path.join(root, 'users', String(ana.user.id), 'p.txt'))).toBe(true);
      expect(fs.existsSync(path.join(root, 'shared', 's.txt'))).toBe(true);
    });
  });

  describe('download e visualização', () => {
    beforeEach(async () => {
      await upload(ana, [
        { filename: 'férias ção.txt', content: 'conteúdo com acentos' },
        { filename: 'video.mp4', content: Buffer.from('0123456789') },
      ]);
    });

    it('download: anexo, binário, com o nome (acentos incluídos)', async () => {
      const res = await get(ana, `/download?path=${encodeURIComponent('férias ção.txt')}`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('conteúdo com acentos');
      expect(res.headers['content-type']).toBe('application/octet-stream');
      expect(res.headers['content-disposition']).toContain('attachment');
      expect(res.headers['content-disposition']).toContain(
        `filename*=UTF-8''${encodeURIComponent('férias ção.txt')}`,
      );
    });

    it('visualização: inline, com o tipo MIME real e proteções', async () => {
      const res = await get(ana, '/view?path=video.mp4');
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-type']).toBe('video/mp4');
      expect(res.headers['content-disposition']).toMatch(/^inline/);
      expect(res.headers['accept-ranges']).toBe('bytes');
      expect(res.headers['x-content-type-options']).toBe('nosniff');
    });

    it('suporta pedidos parciais (Range) para vídeo e retoma de downloads', async () => {
      const res = await get(ana, '/view?path=video.mp4', { range: 'bytes=2-5' });
      expect(res.statusCode).toBe(206);
      expect(res.body).toBe('2345');
      expect(res.headers['content-range']).toBe('bytes 2-5/10');
      expect(res.headers['content-length']).toBe('4');

      const resume = await get(ana, '/download?path=video.mp4', { range: 'bytes=7-' });
      expect(resume.statusCode).toBe(206);
      expect(resume.body).toBe('789');
    });

    it('Range fora do ficheiro -> 416', async () => {
      const res = await get(ana, '/view?path=video.mp4', { range: 'bytes=50-' });
      expect(res.statusCode).toBe(416);
      expect(res.headers['content-range']).toBe('bytes */10');
      expect(res.json().error.code).toBe('RANGE_NOT_SATISFIABLE');
    });

    it('erros: inexistente, pasta em vez de ficheiro, ficheiro em vez de pasta', async () => {
      await t.app.inject({
        method: 'POST',
        url: `${API}/files/folders`,
        headers: ana.auth,
        payload: { name: 'pasta' },
      });
      expect((await get(ana, '/download?path=nada.txt')).json().error.code).toBe('FILE_NOT_FOUND');
      expect((await get(ana, '/download?path=pasta')).json().error.code).toBe('NOT_A_FILE');
      expect((await list(ana, '?path=video.mp4')).json().error.code).toBe('NOT_A_FOLDER');
      expect((await list(ana, '?path=nao-existe')).json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('path é obrigatório no download', async () => {
      const res = await get(ana, '/download');
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });
  });

  describe('pastas e apagar', () => {
    const mkdir = (who: TestUser, payload: object, query = '') =>
      t.app.inject({
        method: 'POST',
        url: `${API}/files/folders${query}`,
        headers: who.auth,
        payload,
      });
    const remove = (who: TestUser, query: string) =>
      t.app.inject({ method: 'DELETE', url: `${API}/files${query}`, headers: who.auth });

    it('cria pastas (também dentro de outras) e recusa duplicados', async () => {
      expect((await mkdir(ana, { name: 'fotos' })).statusCode).toBe(201);
      const nested = await mkdir(ana, { path: 'fotos', name: '2024' });
      expect(nested.json().folder).toMatchObject({ path: 'fotos/2024', type: 'folder' });

      const dup = await mkdir(ana, { name: 'fotos' });
      expect(dup.statusCode).toBe(409);
      expect(dup.json().error.code).toBe('ALREADY_EXISTS');
    });

    it('recusa nomes inválidos e pais inexistentes', async () => {
      expect((await mkdir(ana, { name: '..' })).json().error.code).toBe('INVALID_NAME');
      expect((await mkdir(ana, { path: 'nao/existe', name: 'x' })).json().error.code).toBe(
        'FILE_NOT_FOUND',
      );
    });

    it('apaga ficheiros e pastas com conteúdo', async () => {
      await upload(ana, [{ filename: 'a.txt', content: '' }], '?path=fotos/2024');
      await upload(ana, [{ filename: 'b.txt', content: '' }]);

      expect((await remove(ana, '?path=b.txt')).statusCode).toBe(204);
      expect((await remove(ana, '?path=fotos')).statusCode).toBe(204);
      expect((await list(ana)).json().entries).toEqual([]);
    });

    it('não apaga a raiz do espaço nem coisas inexistentes', async () => {
      expect((await remove(ana, '?path=.')).json().error.code).toBe('CANNOT_DELETE_ROOT');
      expect((await remove(ana, '?path=fotos/..')).json().error.code).toBe('CANNOT_DELETE_ROOT');
      expect((await remove(ana, '?path=nada')).json().error.code).toBe('FILE_NOT_FOUND');
    });

    it('não apaga ficheiros de outro utilizador', async () => {
      await upload(ana, [{ filename: 'a.txt', content: '' }]);
      expect((await remove(rui, '?path=a.txt')).statusCode).toBe(404);
      expect((await list(ana)).json().entries).toHaveLength(1);
    });
  });
});
