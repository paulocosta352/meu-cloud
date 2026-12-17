import fs from 'node:fs';
import path from 'node:path';
import { Readable } from 'node:stream';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { UPLOAD_EXPIRY_MS } from '../../src/modules/uploads/uploads.service.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const CHUNK_TYPE = 'application/offset+octet-stream';

describe('envios retomáveis', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const create = (
    who: TestUser,
    body: { path?: string; name: string; size: number },
    space = 'personal',
  ) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/uploads?space=${space}`,
      headers: who.auth,
      payload: body,
    });
  const patch = (who: TestUser, id: string, offset: number, data: Buffer | string) =>
    t.app.inject({
      method: 'PATCH',
      url: `${API}/uploads/${id}`,
      headers: { ...who.auth, 'content-type': CHUNK_TYPE, 'upload-offset': String(offset) },
      payload: data,
    });
  const status = (who: TestUser, id: string) =>
    t.app.inject({ url: `${API}/uploads/${id}`, headers: who.auth });

  it('envia em vários pedaços e o ficheiro aparece no destino', async () => {
    fs.mkdirSync(path.join(anaDir(), 'docs'), { recursive: true });
    const created = await create(ana, { path: 'docs', name: 'a.txt', size: 10 });
    expect(created.statusCode).toBe(201);
    const { id, offset, chunkSize } = created.json();
    expect(offset).toBe(0);
    expect(chunkSize).toBeGreaterThan(0);

    const first = await patch(ana, id, 0, '01234');
    expect(first.json()).toMatchObject({ offset: 5, done: false, item: null });
    // Not in the folder yet (only at the end).
    expect(fs.readdirSync(path.join(anaDir(), 'docs'))).toEqual([]);

    const last = await patch(ana, id, 5, '56789');
    expect(last.json()).toMatchObject({
      offset: 10,
      done: true,
      item: { name: 'a.txt', path: 'docs/a.txt', size: 10 },
    });
    expect(fs.readFileSync(path.join(anaDir(), 'docs/a.txt'), 'utf8')).toBe('0123456789');
    // Once completed, the upload no longer exists.
    expect((await status(ana, id)).statusCode).toBe(404);
  });

  it('a pasta de destino é criada se não existir; nome ocupado fica "nome (1)"', async () => {
    fs.mkdirSync(path.join(anaDir(), 'nova'), { recursive: true });
    fs.writeFileSync(path.join(anaDir(), 'nova/a.txt'), 'velho');
    const { id } = (await create(ana, { path: 'nova', name: 'a.txt', size: 2 })).json();
    const res = await patch(ana, id, 0, 'ok');
    expect(res.json().item.path).toBe('nova/a (1).txt');

    const { id: id2 } = (await create(ana, { path: 'x/y', name: 'b.txt', size: 1 })).json();
    expect((await patch(ana, id2, 0, 'b')).json().item.path).toBe('x/y/b.txt');
  });

  it('ficheiro vazio conclui com um único pedaço vazio', async () => {
    const { id } = (await create(ana, { name: 'vazio.txt', size: 0 })).json();
    const res = await patch(ana, id, 0, '');
    expect(res.json()).toMatchObject({ done: true, item: { size: 0 } });
  });

  it('retomar: GET diz quanto chegou e continua a partir daí', async () => {
    const { id } = (await create(ana, { name: 'v.bin', size: 6 })).json();
    await patch(ana, id, 0, 'abc');
    const s = await status(ana, id);
    expect(s.json()).toMatchObject({ id, name: 'v.bin', size: 6, offset: 3 });
    const res = await patch(ana, id, 3, 'def');
    expect(res.json().done).toBe(true);
    expect(fs.readFileSync(path.join(anaDir(), 'v.bin'), 'utf8')).toBe('abcdef');
  });

  it('ligação cortada a meio de um pedaço: o que chegou conta e retoma-se dali', async () => {
    const { id } = (await create(ana, { name: 'corte.bin', size: 10 })).json();
    // A stream that sends 4 bytes and then fails (like a dropped connection).
    const broken = new Readable({
      read() {
        this.push(Buffer.from('ABCD'));
        this.destroy(new Error('ligação perdida'));
      },
    });
    await t.container.uploadsService.append(ana.user.id, id, 0, broken).catch(() => {});
    expect((await status(ana, id)).json().offset).toBe(4);
    const res = await patch(ana, id, 4, 'EFGHIJ');
    expect(res.json().done).toBe(true);
    expect(fs.readFileSync(path.join(anaDir(), 'corte.bin'), 'utf8')).toBe('ABCDEFGHIJ');
  });

  it('offset errado -> 409 UPLOAD_CONFLICT com o offset certo', async () => {
    const { id } = (await create(ana, { name: 'a.bin', size: 6 })).json();
    await patch(ana, id, 0, 'abc');
    const res = await patch(ana, id, 0, 'abc'); // repeated
    expect(res.statusCode).toBe(409);
    expect(res.json().error).toMatchObject({ code: 'UPLOAD_CONFLICT', details: { offset: 3 } });
  });

  it('mais dados do que o anunciado -> 413, sem estragar o que já estava', async () => {
    const { id } = (await create(ana, { name: 'a.bin', size: 4 })).json();
    await patch(ana, id, 0, 'ab');
    const res = await patch(ana, id, 2, 'cdEXTRA');
    expect(res.statusCode).toBe(413);
    // The excess is trimmed: it can be completed without restarting.
    expect((await status(ana, id)).json().offset).toBe(4);
  });

  it('Content-Type ou Upload-Offset errados -> 400', async () => {
    const { id } = (await create(ana, { name: 'a.bin', size: 2 })).json();
    const wrongType = await t.app.inject({
      method: 'PATCH',
      url: `${API}/uploads/${id}`,
      headers: { ...ana.auth, 'content-type': 'text/plain', 'upload-offset': '0' },
      payload: 'ab',
    });
    expect(wrongType.statusCode).toBe(400);
    const noOffset = await t.app.inject({
      method: 'PATCH',
      url: `${API}/uploads/${id}`,
      headers: { ...ana.auth, 'content-type': CHUNK_TYPE },
      payload: 'ab',
    });
    expect(noOffset.statusCode).toBe(400);
  });

  describe('enviar pastas (subpastas no destino)', () => {
    it('cria as subpastas logo ao criar o envio', async () => {
      const res = await create(ana, { path: 'docs/Fotos/2024', name: 'a.jpg', size: 1 });
      expect(res.statusCode).toBe(201);
      expect(res.json().folder).toBe('docs/Fotos/2024');
      expect(fs.statSync(path.join(anaDir(), 'docs/Fotos/2024')).isDirectory()).toBe(true);
    });

    it('subpastas novas com nomes inválidos ficam com o nome limpo', async () => {
      fs.mkdirSync(path.join(anaDir(), 'docs'), { recursive: true });
      const res = await create(ana, { path: 'docs/Fotos: 2024 /sub', name: 'a.jpg', size: 1 });
      expect(res.json().folder).toBe('docs/Fotos_ 2024/sub');
      const { id } = res.json();
      const done = await patch(ana, id, 0, 'x');
      expect(done.json().item.path).toBe('docs/Fotos_ 2024/sub/a.jpg');
    });

    it('nome de pasta reservado -> 400 INVALID_NAME', async () => {
      const res = await create(ana, { path: 'con/sub', name: 'a.jpg', size: 1 });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_NAME');
    });

    it('se uma das pastas do caminho for um ficheiro -> 400 NOT_A_FOLDER', async () => {
      fs.mkdirSync(anaDir(), { recursive: true });
      fs.writeFileSync(path.join(anaDir(), 'nota.txt'), 'x');
      for (const folder of ['nota.txt', 'nota.txt/sub']) {
        const res = await create(ana, { path: folder, name: 'a.jpg', size: 1 });
        expect(res.statusCode).toBe(400);
        expect(res.json().error.code).toBe('NOT_A_FOLDER');
      }
    });

    it('a quota é verificada antes de criar pastas', async () => {
      const admin = await t.createUser('admin', 'admin');
      await t.app.inject({
        method: 'PUT',
        url: `${API}/users/${ana.user.id}/quota`,
        headers: admin.auth,
        payload: { quotaBytes: 1 },
      });
      const res = await create(ana, { path: 'nova', name: 'a.bin', size: 2 });
      expect(res.statusCode).toBe(413);
      expect(fs.existsSync(path.join(anaDir(), 'nova'))).toBe(false);
    });
  });

  describe('verificações ao criar', () => {
    it('quota: recusa logo se o tamanho não cabe', async () => {
      const admin = await t.createUser('admin', 'admin');
      await t.app.inject({
        method: 'PUT',
        url: `${API}/users/${ana.user.id}/quota`,
        headers: admin.auth,
        payload: { quotaBytes: 100 },
      });
      const res = await create(ana, { name: 'grande.bin', size: 101 });
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('QUOTA_EXCEEDED');
    });

    it('maior do que o máximo por ficheiro -> 413 FILE_TOO_LARGE', async () => {
      const res = await create(ana, { name: 'enorme.bin', size: 6 * 1024 * 1024 });
      expect(res.statusCode).toBe(413);
      expect(res.json().error.code).toBe('FILE_TOO_LARGE');
    });

    it('nome inválido ou fuga de pasta -> 400', async () => {
      expect((await create(ana, { name: '..', size: 1 })).statusCode).toBe(400);
      expect((await create(ana, { path: '../..', name: 'a', size: 1 })).statusCode).toBe(400);
    });

    it('no espaço partilhado', async () => {
      const { id } = (await create(ana, { name: 's.txt', size: 1 }, 'shared')).json();
      await patch(ana, id, 0, 's');
      expect(fs.existsSync(path.join(t.container.layout.sharedDir, 's.txt'))).toBe(true);
    });
  });

  describe('permissões e limpeza', () => {
    it('cada um só vê e mexe nos seus envios', async () => {
      const { id } = (await create(ana, { name: 'a.bin', size: 2 })).json();
      expect((await status(rui, id)).statusCode).toBe(404);
      expect((await patch(rui, id, 0, 'ab')).statusCode).toBe(404);
      const del = await t.app.inject({
        method: 'DELETE',
        url: `${API}/uploads/${id}`,
        headers: rui.auth,
      });
      expect(del.statusCode).toBe(404);
    });

    it('cancelar apaga o ficheiro temporário', async () => {
      const { id } = (await create(ana, { name: 'a.bin', size: 4 })).json();
      await patch(ana, id, 0, 'ab');
      const res = await t.app.inject({
        method: 'DELETE',
        url: `${API}/uploads/${id}`,
        headers: ana.auth,
      });
      expect(res.statusCode).toBe(204);
      expect((await status(ana, id)).statusCode).toBe(404);
      expect(fs.readdirSync(t.container.uploadsService.uploadsDir)).toEqual([]);
    });

    it('envios abandonados há mais de 24 h são apagados', async () => {
      const { uploadsService } = t.container;
      const ctx = { userId: ana.user.id, space: 'personal' as const };
      const start = new Date('2026-01-01T00:00:00Z');
      const old = await uploadsService.create(ctx, '', 'velho.bin', 5, start);
      const recent = await uploadsService.create(
        ctx,
        '',
        'novo.bin',
        5,
        new Date(start.getTime() + UPLOAD_EXPIRY_MS),
      );
      const removed = await uploadsService.purgeStale(
        new Date(start.getTime() + UPLOAD_EXPIRY_MS + 1000),
      );
      expect(removed).toBe(1);
      expect((await status(ana, old.id)).statusCode).toBe(404);
      expect((await status(ana, recent.id)).statusCode).toBe(200);
    });

    it('limpa .part sem registo', async () => {
      const dir = t.container.uploadsService.uploadsDir;
      fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(path.join(dir, 'orfao.part'), 'x');
      await t.container.uploadsService.purgeStale();
      expect(fs.readdirSync(dir)).toEqual([]);
    });

    it('id inválido -> 400; sem sessão -> 401', async () => {
      expect((await status(ana, 'nao-e-uuid')).statusCode).toBe(400);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/uploads`,
        payload: { name: 'a', size: 1 },
      });
      expect(res.statusCode).toBe(401);
    });
  });

  it('o espaço ocupado conta o ficheiro concluído', async () => {
    await t.app.inject({ url: `${API}/storage`, headers: ana.auth }); // fills the cache
    const { id } = (await create(ana, { name: 'a.bin', size: 3 })).json();
    await patch(ana, id, 0, 'abc');
    const storage = await t.app.inject({ url: `${API}/storage`, headers: ana.auth });
    expect(storage.json().me).toMatchObject({ bytes: 3, files: 1 });
  });
});
