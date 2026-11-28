import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { multipart } from '../helpers/multipart.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const CHUNK_TYPE = 'application/offset+octet-stream';

describe('pastas dos discos (external)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let rui: TestUser;
  let outside: string;
  let disk: string;
  let id: number;

  const req = (
    who: TestUser | null,
    method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'PATCH',
    url: string,
    payload?: object,
  ) =>
    t.app.inject({
      method,
      url: `${API}${url}`,
      headers: who ? who.auth : {},
      ...(payload ? { payload } : {}),
    });
  const write = (rel: string, content = 'x') => {
    const full = path.join(disk, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const names = (res: { json(): { entries: { name: string }[] } }) =>
    res
      .json()
      .entries.map((e) => e.name)
      .sort();
  const share = (who: TestUser, userId: number, canEdit: boolean | null) =>
    req(who, 'PUT', `/admin/external/${id}/access/${userId}`, { canEdit });

  beforeEach(async () => {
    t = await createTestApp();
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    outside = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-ext-int-'));
    disk = path.join(outside, 'Fotos');
    fs.mkdirSync(disk);
    write('a.txt', 'olá');
    write('sub/b.txt', 'bê');
    write('sub/fundo/c.txt', 'cê');
    const created = await req(admin, 'POST', '/admin/external', { name: 'Fotos', path: disk });
    expect(created.statusCode).toBe(201);
    id = created.json().folder.id;
  });
  afterEach(async () => {
    vi.restoreAllMocks();
    await t.close();
    fs.rmSync(outside, { recursive: true, force: true });
  });

  describe('rotas de administração', () => {
    it.each([
      ['GET', '/admin/external'],
      ['GET', '/admin/external/browse'],
      ['POST', '/admin/external'],
      ['PUT', '/admin/external/1'],
      ['DELETE', '/admin/external/1'],
      ['PUT', '/admin/external/1/access/1'],
    ] as const)('%s %s sem login dá 401', async (method, url) => {
      expect((await req(null, method, url)).statusCode).toBe(401);
    });

    it.each([
      ['GET', '/admin/external'],
      ['GET', '/admin/external/browse'],
      ['POST', '/admin/external'],
      ['PUT', '/admin/external/1'],
      ['DELETE', '/admin/external/1'],
      ['PUT', '/admin/external/1/access/1'],
    ] as const)('%s %s como utilizador normal dá 403', async (method, url) => {
      expect((await req(ana, method, url)).statusCode).toBe(403);
    });

    it('lista as pastas com o caminho, o acesso e se está disponível', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(admin, 'GET', '/admin/external');
      expect(res.statusCode).toBe(200);
      expect(res.json().folders).toEqual([
        expect.objectContaining({
          id,
          name: 'Fotos',
          path: path.resolve(disk),
          everyone: 'none',
          available: true,
          access: [{ userId: ana.user.id, username: 'ana', canEdit: true }],
        }),
      ]);
    });

    it('cria com "todos" a ver e devolve 201', async () => {
      const other = path.join(outside, 'Outra');
      fs.mkdirSync(other);
      const res = await req(admin, 'POST', '/admin/external', {
        name: 'Outra',
        path: other,
        everyone: 'view',
      });
      expect(res.statusCode).toBe(201);
      expect(res.json().folder).toMatchObject({ name: 'Outra', everyone: 'view' });
    });

    it('criar com caminho repetido dá 409 ALREADY_EXISTS', async () => {
      const res = await req(admin, 'POST', '/admin/external', { name: 'Outra', path: disk });
      expect(res.statusCode).toBe(409);
      expect(res.json().error.code).toBe('ALREADY_EXISTS');
    });

    it('criar com caminho relativo dá STORAGE_PATH_INVALID', async () => {
      const res = await req(admin, 'POST', '/admin/external', { name: 'x', path: 'relativo' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('STORAGE_PATH_INVALID');
    });

    it('criar com "everyone" inválido dá 400', async () => {
      const res = await req(admin, 'POST', '/admin/external', {
        name: 'x',
        path: outside,
        everyone: 'tudo',
      });
      expect(res.statusCode).toBe(400);
    });

    it('criar com nome só de espaços dá INVALID_NAME', async () => {
      const res = await req(admin, 'POST', '/admin/external', { name: '  ', path: outside });
      expect(res.json().error.code).toBe('INVALID_NAME');
    });

    it('atualiza o nome e o acesso de todos', async () => {
      const res = await req(admin, 'PUT', `/admin/external/${id}`, {
        name: 'Renomeada',
        everyone: 'edit',
      });
      expect(res.statusCode).toBe(200);
      expect(res.json().folder).toMatchObject({ name: 'Renomeada', everyone: 'edit' });
    });

    it('atualizar uma pasta inexistente dá 404', async () => {
      const res = await req(admin, 'PUT', '/admin/external/99', { name: 'x' });
      expect(res.statusCode).toBe(404);
    });

    it('remover devolve 204 e deixa os ficheiros no disco', async () => {
      const res = await req(admin, 'DELETE', `/admin/external/${id}`);
      expect(res.statusCode).toBe(204);
      expect((await req(admin, 'GET', '/admin/external')).json().folders).toEqual([]);
      expect(fs.readFileSync(path.join(disk, 'a.txt'), 'utf8')).toBe('olá');
    });

    it('dar acesso a um utilizador inexistente dá USER_NOT_FOUND', async () => {
      const res = await share(admin, 999, true);
      expect(res.json().error.code).toBe('USER_NOT_FOUND');
    });

    it('canEdit com valor inválido dá 400', async () => {
      const res = await req(admin, 'PUT', `/admin/external/${id}/access/${ana.user.id}`, {
        canEdit: 'sim',
      });
      expect(res.statusCode).toBe(400);
    });

    it('browse sem path devolve os discos', async () => {
      const res = await req(admin, 'GET', '/admin/external/browse');
      expect(res.statusCode).toBe(200);
      expect(Array.isArray(res.json().disks)).toBe(true);
      expect(res.json()).not.toHaveProperty('folders');
    });

    it('browse com path devolve as subpastas (sem ficheiros nem escondidas)', async () => {
      fs.mkdirSync(path.join(disk, '.oculta'));
      fs.mkdirSync(path.join(disk, '$Lixo'));
      const res = await req(
        admin,
        'GET',
        `/admin/external/browse?path=${encodeURIComponent(disk)}`,
      );
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({
        path: disk,
        folders: [{ name: 'sub', path: path.join(disk, 'sub') }],
      });
    });

    it('browse de pasta inexistente dá FILE_NOT_FOUND', async () => {
      const res = await req(
        admin,
        'GET',
        `/admin/external/browse?path=${encodeURIComponent(path.join(disk, 'nada'))}`,
      );
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('FILE_NOT_FOUND');
    });
  });

  describe('listar e ler com ?external=', () => {
    beforeEach(async () => {
      await share(admin, ana.user.id, false);
    });

    it('lista a raiz da pasta do disco', async () => {
      const res = await req(ana, 'GET', `/files?external=${id}`);
      expect(res.statusCode).toBe(200);
      expect(names(res)).toEqual(['a.txt', 'sub']);
    });

    it('lista uma subpasta', async () => {
      const res = await req(ana, 'GET', `/files?external=${id}&path=sub`);
      expect(names(res)).toEqual(['b.txt', 'fundo']);
    });

    it('quem não tem acesso recebe 404 SHARE_NOT_FOUND', async () => {
      const res = await req(rui, 'GET', `/files?external=${id}`);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('SHARE_NOT_FOUND');
    });

    it('pasta externa inexistente dá 404', async () => {
      expect((await req(ana, 'GET', '/files?external=99')).statusCode).toBe(404);
    });

    it('view devolve o conteúdo do ficheiro', async () => {
      const res = await req(ana, 'GET', `/files/view?external=${id}&path=sub/b.txt`);
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('bê');
    });

    it('download devolve o ficheiro como anexo', async () => {
      const res = await req(ana, 'GET', `/files/download?external=${id}&path=a.txt`);
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-disposition']).toContain('attachment');
      expect(res.body).toBe('olá');
    });

    it('search procura nas subpastas da pasta do disco', async () => {
      const res = await req(ana, 'GET', `/files/search?external=${id}&q=c.txt`);
      expect(res.statusCode).toBe(200);
      expect(res.json().entries.map((e: { path: string }) => e.path)).toEqual(['sub/fundo/c.txt']);
    });

    it('recent lista os ficheiros da pasta do disco', async () => {
      const res = await req(ana, 'GET', `/files/recent?external=${id}`);
      expect(res.statusCode).toBe(200);
      expect(
        res
          .json()
          .entries.map((e: { path: string }) => e.path)
          .sort(),
      ).toEqual(['a.txt', 'sub/b.txt', 'sub/fundo/c.txt']);
    });

    it.each(['../x.txt', 'sub/../../x.txt'])('não sai da pasta: %s dá INVALID_PATH', async (p) => {
      write('../segredo.txt');
      const res = await req(ana, 'GET', `/files/view?external=${id}&path=${encodeURIComponent(p)}`);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('INVALID_PATH');
    });

    it('listar com ../ dá INVALID_PATH', async () => {
      const res = await req(ana, 'GET', `/files?external=${id}&path=${encodeURIComponent('..')}`);
      expect(res.json().error.code).toBe('INVALID_PATH');
    });
  });

  describe('ZIP', () => {
    // Lê os nomes das entradas de um ZIP pelo diretório central.
    const entryNames = (buf: Buffer): string[] => {
      const end = buf.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
      let p = buf.readUInt32LE(end + 16);
      const count = buf.readUInt16LE(end + 10);
      const out: string[] = [];
      for (let i = 0; i < count; i++) {
        const nameLen = buf.readUInt16LE(p + 28);
        const extra = buf.readUInt16LE(p + 30);
        const comment = buf.readUInt16LE(p + 32);
        out.push(buf.toString('utf8', p + 46, p + 46 + nameLen));
        p += 46 + nameLen + extra + comment;
      }
      return out.sort();
    };

    beforeEach(async () => {
      await share(admin, ana.user.id, false);
    });

    it('descarrega ficheiros e pastas da pasta do disco', async () => {
      const res = await req(ana, 'GET', `/files/zip?external=${id}&paths=a.txt&paths=sub`);
      expect(res.statusCode).toBe(200);
      expect(res.headers['content-type']).toBe('application/zip');
      expect(entryNames(res.rawPayload)).toEqual([
        'a.txt',
        'sub/',
        'sub/b.txt',
        'sub/fundo/',
        'sub/fundo/c.txt',
      ]);
    });

    it('o link assinado com external descarrega sem cabeçalho', async () => {
      const link = await req(ana, 'POST', `/files/zip-link?external=${id}`, { paths: ['a.txt'] });
      expect(link.statusCode).toBe(200);
      const res = await req(
        null,
        'GET',
        `/files/zip?external=${id}&paths=a.txt&access=${link.json().access}`,
      );
      expect(res.statusCode).toBe(200);
      expect(entryNames(res.rawPayload)).toEqual(['a.txt']);
    });

    it('o link assinado não serve para outros caminhos', async () => {
      const link = await req(ana, 'POST', `/files/zip-link?external=${id}`, { paths: ['a.txt'] });
      const res = await req(
        null,
        'GET',
        `/files/zip?external=${id}&paths=sub&access=${link.json().access}`,
      );
      expect(res.statusCode).toBe(401);
    });

    it('o link assinado de uma pasta externa não serve sem ?external=', async () => {
      const link = await req(ana, 'POST', `/files/zip-link?external=${id}`, { paths: ['a.txt'] });
      const res = await req(null, 'GET', `/files/zip?paths=a.txt&access=${link.json().access}`);
      expect(res.statusCode).toBe(401);
    });

    it('o link assinado não serve para outra pasta externa', async () => {
      const other = path.join(outside, 'Outra');
      fs.mkdirSync(other);
      write('../Outra/a.txt');
      const second = await req(admin, 'POST', '/admin/external', {
        name: 'Outra',
        path: other,
        everyone: 'view',
      });
      const link = await req(ana, 'POST', `/files/zip-link?external=${id}`, { paths: ['a.txt'] });
      const res = await req(
        null,
        'GET',
        `/files/zip?external=${second.json().folder.id}&paths=a.txt&access=${link.json().access}`,
      );
      expect(res.statusCode).toBe(401);
    });

    it('zip-link de um ficheiro que não existe dá 404', async () => {
      const res = await req(ana, 'POST', `/files/zip-link?external=${id}`, { paths: ['nada.txt'] });
      expect(res.statusCode).toBe(404);
    });
  });

  describe('escrever com "pode editar" e "só ver"', () => {
    it('só ver: criar pasta, renomear, apagar, enviar e copiar dão 403', async () => {
      await share(admin, ana.user.id, false);
      const q = `external=${id}`;
      const out = [
        await req(ana, 'POST', `/files/folders?${q}`, { path: '', name: 'nova' }),
        await req(ana, 'POST', `/files/rename?${q}`, { path: 'a.txt', name: 'z.txt' }),
        await req(ana, 'POST', `/files/trash?${q}`, { paths: ['a.txt'] }),
        await req(ana, 'POST', `/files/copy?${q}`, {
          paths: ['a.txt'],
          to: { space: 'personal', path: 'sub' },
        }),
        await req(ana, 'POST', `/uploads?${q}`, { path: '', name: 'n.txt', size: 1 }),
      ];
      expect(out.map((r) => r.statusCode)).toEqual([403, 403, 403, 403, 403]);
      expect(fs.readdirSync(disk).sort()).toEqual(['a.txt', 'sub']);
    });

    it('pode editar: cria pasta na pasta do disco', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(ana, 'POST', `/files/folders?external=${id}`, {
        path: 'sub',
        name: 'nova',
      });
      expect(res.statusCode).toBe(201);
      expect(fs.statSync(path.join(disk, 'sub/nova')).isDirectory()).toBe(true);
    });

    it('pode editar: renomeia no disco', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(ana, 'POST', `/files/rename?external=${id}`, {
        path: 'a.txt',
        name: 'z.txt',
      });
      expect(res.statusCode).toBe(200);
      expect(fs.existsSync(path.join(disk, 'z.txt'))).toBe(true);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(false);
    });

    it('"todos" a editar também deixa escrever sem acesso individual', async () => {
      await req(admin, 'PUT', `/admin/external/${id}`, { everyone: 'edit' });
      const res = await req(rui, 'POST', `/files/folders?external=${id}`, { path: '', name: 'n' });
      expect(res.statusCode).toBe(201);
    });

    it('não sai da pasta ao criar pasta com ../', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(ana, 'POST', `/files/folders?external=${id}`, {
        path: '../',
        name: 'fora',
      });
      expect(res.json().error.code).toBe('INVALID_PATH');
      expect(fs.existsSync(path.join(outside, 'fora'))).toBe(false);
    });

    it('não sai da pasta ao renomear com ../', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(ana, 'POST', `/files/rename?external=${id}`, {
        path: '../Fotos/a.txt/../../x',
        name: 'y',
      });
      expect(res.json().error.code).toBe('INVALID_PATH');
    });
  });

  describe('apagar', () => {
    beforeEach(async () => {
      await share(admin, ana.user.id, true);
    });

    it('POST /files/trash apaga de vez e devolve trashed vazio', async () => {
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, {
        paths: ['a.txt', 'sub'],
      });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ trashed: [] });
      expect(fs.readdirSync(disk)).toEqual([]);
      expect(t.container.db.prepare('SELECT id FROM trash_items').all()).toEqual([]);
    });

    it('DELETE /files de um item também apaga de vez', async () => {
      const res = await req(ana, 'DELETE', `/files?external=${id}&path=a.txt`);
      expect(res.statusCode).toBe(204);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(false);
      expect(t.container.db.prepare('SELECT id FROM trash_items').all()).toEqual([]);
    });

    it('apagar um ficheiro que não existe dá 404 e não apaga os outros', async () => {
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, {
        paths: ['a.txt', 'nada.txt'],
      });
      expect(res.statusCode).toBe(404);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(true);
    });

    it('não deixa apagar a raiz da pasta', async () => {
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, { paths: ['sub/..'] });
      expect(res.json().error.code).toBe('CANNOT_DELETE_ROOT');
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(true);
    });

    it('não sai da pasta ao apagar com ../', async () => {
      write('../fora.txt');
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, {
        paths: ['../fora.txt'],
      });
      expect(res.json().error.code).toBe('INVALID_PATH');
      expect(fs.existsSync(path.join(outside, 'fora.txt'))).toBe(true);
    });

    it('só ver não apaga nada', async () => {
      await share(admin, ana.user.id, false);
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, { paths: ['a.txt'] });
      expect(res.statusCode).toBe(403);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(true);
    });
  });

  describe('enviar ficheiros', () => {
    beforeEach(async () => {
      await share(admin, ana.user.id, true);
    });

    const patch = (who: TestUser, uploadId: string, offset: number, data: string) =>
      t.app.inject({
        method: 'PATCH',
        url: `${API}/uploads/${uploadId}`,
        headers: { ...who.auth, 'content-type': CHUNK_TYPE, 'upload-offset': String(offset) },
        payload: data,
      });

    it('envio retomável termina o ficheiro na pasta do disco', async () => {
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: 'sub',
        name: 'novo.txt',
        size: 6,
      });
      expect(created.statusCode).toBe(201);
      const uploadId = created.json().id as string;
      expect((await patch(ana, uploadId, 0, 'abc')).json()).toMatchObject({ done: false });
      const last = await patch(ana, uploadId, 3, 'def');
      expect(last.json()).toMatchObject({ done: true, item: { name: 'novo.txt' } });
      expect(fs.readFileSync(path.join(disk, 'sub/novo.txt'), 'utf8')).toBe('abcdef');
      // Nada ficou na cloud.
      expect(fs.readdirSync(t.container.layout.sharedDir)).toEqual([]);
    });

    it('envio retomável com nome ocupado fica "nome (1)" e não substitui o original', async () => {
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'a.txt',
        size: 2,
      });
      await patch(ana, created.json().id, 0, 'zz');
      expect(fs.readFileSync(path.join(disk, 'a.txt'), 'utf8')).toBe('olá');
      expect(fs.readFileSync(path.join(disk, 'a (1).txt'), 'utf8')).toBe('zz');
    });

    it('se o envio passar por EXDEV, copia e apaga o temporário', async () => {
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'outro-disco.txt',
        size: 4,
      });
      const real = fsp.rename.bind(fsp);
      const spy = vi.spyOn(fsp, 'rename').mockImplementation(async (from, to) => {
        if (String(to).endsWith('outro-disco.txt')) {
          throw Object.assign(new Error('cross-device'), { code: 'EXDEV' });
        }
        return real(from, to);
      });
      const res = await patch(ana, created.json().id, 0, 'abcd');
      expect(spy).toHaveBeenCalled();
      expect(res.json()).toMatchObject({ done: true });
      expect(fs.readFileSync(path.join(disk, 'outro-disco.txt'), 'utf8')).toBe('abcd');
      expect(res.json().item.name).toBe('outro-disco.txt');
    });

    it('um erro de rename diferente de EXDEV não é escondido', async () => {
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'falha.txt',
        size: 1,
      });
      vi.spyOn(fsp, 'rename').mockRejectedValue(
        Object.assign(new Error('sem permissão'), { code: 'EACCES' }),
      );
      const res = await patch(ana, created.json().id, 0, 'a');
      expect(res.statusCode).toBeGreaterThanOrEqual(500);
      expect(fs.existsSync(path.join(disk, 'falha.txt'))).toBe(false);
    });

    it('o envio não conta para a quota: aceita mais do que a quota da cloud', async () => {
      t.container.quotaService.setCloudQuota(5);
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'grande.bin',
        size: 20,
      });
      expect(created.statusCode).toBe(201);
      const res = await patch(ana, created.json().id, 0, 'x'.repeat(20));
      expect(res.json().done).toBe(true);
      expect(fs.statSync(path.join(disk, 'grande.bin')).size).toBe(20);
    });

    it('o envio não aumenta o uso contado da cloud', async () => {
      const before = await t.container.usageTracker.usage('shared'); // põe em cache
      const created = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'g.bin',
        size: 8,
      });
      await patch(ana, created.json().id, 0, 'x'.repeat(8));
      const after = await t.container.usageTracker.usage('shared');
      expect(after).toEqual(before);
    });

    it('envio simples (multipart) aceita mais do que a quota e fica no disco', async () => {
      t.container.quotaService.setCloudQuota(5);
      const body = multipart([{ filename: 'multi.bin', content: Buffer.alloc(50, 1) }]);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload?external=${id}&path=sub`,
        headers: { ...ana.auth, ...body.headers },
        payload: body.payload,
      });
      expect(res.statusCode).toBe(201);
      expect(fs.statSync(path.join(disk, 'sub/multi.bin')).size).toBe(50);
    });

    it('sem external a mesma quota recusa o envio (contraprova)', async () => {
      t.container.quotaService.setCloudQuota(5);
      const created = await req(ana, 'POST', '/uploads?space=shared', {
        path: '',
        name: 'grande.bin',
        size: 20,
      });
      expect(created.json().error.code).toBe('QUOTA_EXCEEDED');
    });

    it('só ver não pode enviar', async () => {
      await share(admin, ana.user.id, false);
      const body = multipart([{ filename: 'x.txt', content: 'x' }]);
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/files/upload?external=${id}`,
        headers: { ...ana.auth, ...body.headers },
        payload: body.payload,
      });
      expect(res.statusCode).toBe(403);
    });
  });

  describe('copiar e mover', () => {
    beforeEach(async () => {
      await share(admin, ana.user.id, true);
    });

    it('copiar para uma pasta fica dentro da pasta do disco', async () => {
      const res = await req(ana, 'POST', `/files/copy?external=${id}`, {
        paths: ['a.txt'],
        to: { space: 'personal', path: 'sub' },
      });
      expect(res.statusCode).toBe(200);
      expect(fs.existsSync(path.join(disk, 'sub/a.txt'))).toBe(true);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(true);
      // Nada foi parar ao espaço pessoal nem ao partilhado.
      expect(fs.existsSync(t.container.layout.userDir(ana.user.id))).toBe(false);
      expect(fs.readdirSync(t.container.layout.sharedDir)).toEqual([]);
    });

    it('mover para uma pasta fica dentro da pasta do disco', async () => {
      const res = await req(ana, 'POST', `/files/move?external=${id}`, {
        paths: ['a.txt'],
        to: { space: 'shared', path: 'sub/fundo' },
      });
      expect(res.statusCode).toBe(200);
      expect(fs.existsSync(path.join(disk, 'sub/fundo/a.txt'))).toBe(true);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(false);
      expect(fs.readdirSync(t.container.layout.sharedDir)).toEqual([]);
    });

    it('copiar não está sujeito à quota', async () => {
      t.container.quotaService.setCloudQuota(1);
      const res = await req(ana, 'POST', `/files/copy?external=${id}`, {
        paths: ['a.txt'],
        to: { space: 'personal', path: 'sub' },
      });
      expect(res.statusCode).toBe(200);
    });

    it('destino com ../ não sai da pasta', async () => {
      const res = await req(ana, 'POST', `/files/copy?external=${id}`, {
        paths: ['a.txt'],
        to: { space: 'personal', path: '../' },
      });
      expect(res.json().error.code).toBe('INVALID_PATH');
      expect(fs.existsSync(path.join(outside, 'a.txt'))).toBe(false);
    });
  });

  describe('disco desligado', () => {
    beforeEach(async () => {
      await share(admin, ana.user.id, true);
      fs.rmSync(disk, { recursive: true, force: true });
    });

    it.each([
      ['GET', '/files?external=ID'],
      ['GET', '/files/view?external=ID&path=a.txt'],
      ['GET', '/files/search?external=ID&q=a'],
      ['GET', '/files/recent?external=ID'],
    ] as const)('%s %s dá 503 EXTERNAL_UNAVAILABLE', async (method, url) => {
      const res = await req(ana, method, url.replace('ID', String(id)));
      expect(res.statusCode).toBe(503);
      expect(res.json().error.code).toBe('EXTERNAL_UNAVAILABLE');
    });

    it('escrever (criar pasta) dá 503 e não recria a pasta do disco', async () => {
      const res = await req(ana, 'POST', `/files/folders?external=${id}`, { path: '', name: 'n' });
      expect(res.statusCode).toBe(503);
      expect(fs.existsSync(disk)).toBe(false);
    });

    it('apagar dá 503', async () => {
      const res = await req(ana, 'POST', `/files/trash?external=${id}`, { paths: ['a.txt'] });
      expect(res.statusCode).toBe(503);
    });

    it('criar um envio retomável dá 503', async () => {
      const res = await req(ana, 'POST', `/uploads?external=${id}`, {
        path: '',
        name: 'a.txt',
        size: 1,
      });
      expect(res.statusCode).toBe(503);
    });

    it('a lista do admin e /shares/incoming mostram available=false', async () => {
      expect((await req(admin, 'GET', '/admin/external')).json().folders[0].available).toBe(false);
      expect((await req(ana, 'GET', '/shares/incoming')).json().disks[0].available).toBe(false);
    });
  });

  describe('GET /shares/incoming', () => {
    it('inclui "disks" com as pastas a que tenho acesso, sem o caminho', async () => {
      await share(admin, ana.user.id, true);
      const res = await req(ana, 'GET', '/shares/incoming');
      expect(res.statusCode).toBe(200);
      expect(res.json().shares).toEqual([]);
      expect(res.json().disks).toEqual([{ id, name: 'Fotos', canEdit: true, available: true }]);
    });

    it('quem não tem acesso recebe disks vazio', async () => {
      expect((await req(rui, 'GET', '/shares/incoming')).json().disks).toEqual([]);
    });

    it('"todos" a ver aparece a toda a gente com canEdit=false', async () => {
      await req(admin, 'PUT', `/admin/external/${id}`, { everyone: 'view' });
      const res = await req(rui, 'GET', '/shares/incoming');
      expect(res.json().disks).toEqual([{ id, name: 'Fotos', canEdit: false, available: true }]);
    });

    it('retirar o acesso (null) faz a pasta desaparecer', async () => {
      await share(admin, ana.user.id, true);
      await share(admin, ana.user.id, null);
      expect((await req(ana, 'GET', '/shares/incoming')).json().disks).toEqual([]);
    });
  });

  describe('apagar utilizador e pasta', () => {
    it('apagar o utilizador remove o acesso dele (cascade)', async () => {
      await share(admin, ana.user.id, true);
      await share(admin, rui.user.id, false);
      const del = await req(admin, 'DELETE', `/users/${ana.user.id}`);
      expect(del.statusCode).toBe(204);
      const folder = (await req(admin, 'GET', '/admin/external')).json().folders[0];
      expect(folder.access).toEqual([{ userId: rui.user.id, username: 'rui', canEdit: false }]);
      expect(t.container.db.prepare('SELECT * FROM external_access').all()).toHaveLength(1);
    });

    it('tirar a pasta da cloud faz o acesso dar 404 e mantém os ficheiros', async () => {
      await share(admin, ana.user.id, true);
      await req(admin, 'DELETE', `/admin/external/${id}`);
      expect((await req(ana, 'GET', `/files?external=${id}`)).statusCode).toBe(404);
      expect(t.container.db.prepare('SELECT * FROM external_access').all()).toEqual([]);
      expect(fs.existsSync(path.join(disk, 'a.txt'))).toBe(true);
    });
  });
});
