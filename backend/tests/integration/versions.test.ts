import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const CHUNK_TYPE = 'application/offset+octet-stream';

describe('versões de ficheiros', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;
  let eva: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    eva = await t.createUser('eva');
  });
  afterEach(() => {
    vi.useRealTimers();
    return t.close();
  });

  const dirOf = (u: TestUser) => t.container.layout.userDir(u.user.id);
  const write = (u: TestUser, rel: string, content: string) => {
    const full = path.join(dirOf(u), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const read = (u: TestUser, rel: string) => fs.readFileSync(path.join(dirOf(u), rel), 'utf8');
  const names = (u: TestUser, rel = '') => fs.readdirSync(path.join(dirOf(u), rel)).sort();
  const req = (
    who: TestUser | null,
    method: 'GET' | 'POST' | 'PUT',
    url: string,
    payload?: object,
    extra: Record<string, string> = {},
  ) =>
    t.app.inject({
      method,
      url: `${API}${url}`,
      headers: { ...(who ? who.auth : {}), ...extra },
      ...(payload ? { payload } : {}),
    });
  /** Uploads [content] as file [name] into a folder, in two chunks, with or without replace. */
  const upload = async (
    who: TestUser,
    name: string,
    content: string,
    opts: { replace?: boolean; folder?: string; query?: string } = {},
  ) => {
    const created = await req(who, 'POST', `/uploads${opts.query ?? '?space=personal'}`, {
      path: opts.folder ?? '',
      name,
      size: content.length,
      ...(opts.replace === undefined ? {} : { replace: opts.replace }),
    });
    expect(created.statusCode).toBe(201);
    const res = await t.app.inject({
      method: 'PATCH',
      url: `${API}/uploads/${created.json().id}`,
      headers: { ...who.auth, 'content-type': CHUNK_TYPE, 'upload-offset': '0' },
      payload: content,
    });
    expect(res.statusCode).toBe(200);
    return res.json();
  };
  const versionsOf = async (who: TestUser, file: string, query = '') =>
    (await req(who, 'GET', `/versions?path=${encodeURIComponent(file)}${query}`)).json()
      .versions as { id: number; size: number }[];

  describe('envio retomável com replace', () => {
    it('substituir guarda o anterior como versão e não cria "nome (1)"', async () => {
      write(ana, 'a.txt', 'velho');
      const done = await upload(ana, 'a.txt', 'novo!!', { replace: true });
      expect(done.item.path).toBe('a.txt');
      expect(names(ana)).toEqual(['a.txt']);
      expect(read(ana, 'a.txt')).toBe('novo!!');
      const list = await versionsOf(ana, 'a.txt');
      expect(list).toHaveLength(1);
      expect(list[0]!.size).toBe(5);
    });

    it('substituir numa subpasta guarda a versão com o caminho completo', async () => {
      write(ana, 'docs/a.txt', 'velho');
      await upload(ana, 'a.txt', 'novo', { replace: true, folder: 'docs' });
      expect(read(ana, 'docs/a.txt')).toBe('novo');
      expect(await versionsOf(ana, 'docs/a.txt')).toHaveLength(1);
      expect(await versionsOf(ana, 'a.txt')).toEqual([]);
    });

    it('sem replace fica "nome (1)" e não há versões', async () => {
      write(ana, 'a.txt', 'velho');
      const done = await upload(ana, 'a.txt', 'novo');
      expect(done.item.path).toBe('a (1).txt');
      expect(read(ana, 'a.txt')).toBe('velho');
      expect(await versionsOf(ana, 'a.txt')).toEqual([]);
    });

    it('com replace:false também fica "nome (1)"', async () => {
      write(ana, 'a.txt', 'velho');
      const done = await upload(ana, 'a.txt', 'novo', { replace: false });
      expect(done.item.path).toBe('a (1).txt');
      expect(await versionsOf(ana, 'a.txt')).toEqual([]);
    });

    it('replace sem ficheiro existente só cria o ficheiro', async () => {
      const done = await upload(ana, 'novo.txt', 'ola', { replace: true });
      expect(done.item.path).toBe('novo.txt');
      expect(names(ana)).toEqual(['novo.txt']);
      expect(await versionsOf(ana, 'novo.txt')).toEqual([]);
    });

    it('replace com o nome de uma pasta fica "nome (1)" e a pasta não é tocada', async () => {
      write(ana, 'coisa/dentro.txt', 'x');
      const done = await upload(ana, 'coisa', 'ficheiro', { replace: true });
      expect(done.item.path).toBe('coisa (1)');
      expect(read(ana, 'coisa/dentro.txt')).toBe('x');
    });

    it('replace com um valor que não é booleano é recusado', async () => {
      const res = await req(ana, 'POST', '/uploads', {
        name: 'a.txt',
        size: 1,
        replace: 'talvez',
      });
      expect(res.statusCode).toBe(400);
    });

    it('substituir várias vezes acumula as versões, da mais recente para a mais antiga', async () => {
      write(ana, 'a.txt', 'v1');
      await upload(ana, 'a.txt', 'v22', { replace: true });
      await upload(ana, 'a.txt', 'v333', { replace: true });
      expect((await versionsOf(ana, 'a.txt')).map((v) => v.size)).toEqual([3, 2]);
    });

    it('numa pasta de disco (?external=) fica "nome (1)" mesmo com replace', async () => {
      const admin = await t.createUser('admin', 'admin');
      const outside = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-ver-int-'));
      try {
        const disk = path.join(outside, 'Fotos');
        fs.mkdirSync(disk);
        fs.writeFileSync(path.join(disk, 'a.txt'), 'velho');
        const created = await req(admin, 'POST', '/admin/external', {
          name: 'Fotos',
          path: disk,
          everyone: 'edit',
        });
        const id = created.json().folder.id as number;
        const done = await upload(admin, 'a.txt', 'novo', {
          replace: true,
          query: `?external=${id}`,
        });
        expect(done.item.name).toBe('a (1).txt');
        expect(fs.readFileSync(path.join(disk, 'a.txt'), 'utf8')).toBe('velho');
        expect(fs.readFileSync(path.join(disk, 'a (1).txt'), 'utf8')).toBe('novo');
        const list = await req(admin, 'GET', `/versions?external=${id}&path=a.txt`);
        expect(list.statusCode).toBe(400);
        expect(list.json().error.code).toBe('VERSIONS_UNAVAILABLE');
      } finally {
        fs.rmSync(outside, { recursive: true, force: true });
      }
    });
  });

  describe('GET /versions', () => {
    it('lista as versões com id, tamanho e datas', async () => {
      write(ana, 'a.txt', 'velho');
      await upload(ana, 'a.txt', 'novo', { replace: true });
      const res = await req(ana, 'GET', '/versions?path=a.txt');
      expect(res.statusCode).toBe(200);
      const [v] = res.json().versions;
      expect(v).toMatchObject({ size: 5 });
      expect(typeof v.id).toBe('number');
      expect(Number.isNaN(Date.parse(v.modifiedAt))).toBe(false);
      expect(Number.isNaN(Date.parse(v.createdAt))).toBe(false);
    });

    it('um ficheiro sem versões devolve lista vazia', async () => {
      write(ana, 'a.txt', 'x');
      expect((await req(ana, 'GET', '/versions?path=a.txt')).json()).toEqual({ versions: [] });
    });

    it('sem path é recusado (400)', async () => {
      expect((await req(ana, 'GET', '/versions')).statusCode).toBe(400);
    });

    it('com a raiz como caminho dá NOT_A_FILE', async () => {
      const res = await req(ana, 'GET', '/versions?path=.');
      expect(res.statusCode).toBeGreaterThanOrEqual(400);
      expect(res.json().error.code).toBe('NOT_A_FILE');
    });

    it('um caminho fora do espaço é recusado', async () => {
      const res = await req(ana, 'GET', '/versions?path=../x.txt');
      expect(res.statusCode).toBeGreaterThanOrEqual(400);
      expect(res.statusCode).toBeLessThan(500);
    });

    it('as versões de uma pessoa não aparecem a outra', async () => {
      write(ana, 'a.txt', 'velho');
      await upload(ana, 'a.txt', 'novo', { replace: true });
      expect(await versionsOf(ana, 'a.txt')).toHaveLength(1);
      expect(await versionsOf(rui, 'a.txt')).toEqual([]);
    });
  });

  describe('GET /versions/download', () => {
    let versionId: number;
    beforeEach(async () => {
      write(ana, 'a.txt', '0123456789');
      await upload(ana, 'a.txt', 'atual', { replace: true });
      versionId = (await versionsOf(ana, 'a.txt'))[0]!.id;
    });
    const url = (id = versionId, file = 'a.txt', extra = '') =>
      `/versions/download?path=${file}&id=${id}${extra}`;

    it('devolve o conteúdo da versão como anexo', async () => {
      const res = await req(ana, 'GET', url());
      expect(res.statusCode).toBe(200);
      expect(res.body).toBe('0123456789');
      expect(res.headers['content-disposition']).toContain('attachment');
      expect(res.headers['content-disposition']).toContain('a.txt');
    });

    it('suporta Range (206 com o pedaço pedido)', async () => {
      const res = await req(ana, 'GET', url(), undefined, { range: 'bytes=2-4' });
      expect(res.statusCode).toBe(206);
      expect(res.body).toBe('234');
      expect(res.headers['content-range']).toBe('bytes 2-4/10');
    });

    it('com o id de outra pessoa dá 404 VERSION_NOT_FOUND', async () => {
      const res = await req(rui, 'GET', url());
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('VERSION_NOT_FOUND');
    });

    it('com o id de outro ficheiro dá 404 VERSION_NOT_FOUND', async () => {
      write(ana, 'b.txt', 'b');
      const res = await req(ana, 'GET', url(versionId, 'b.txt'));
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('VERSION_NOT_FOUND');
    });

    it('sem id é recusado (400)', async () => {
      expect((await req(ana, 'GET', '/versions/download?path=a.txt')).statusCode).toBe(400);
    });
  });

  describe('POST /versions/restore', () => {
    it('restaura: o atual passa a versão e a escolhida fica no lugar', async () => {
      write(ana, 'a.txt', 'antigo');
      await upload(ana, 'a.txt', 'atual', { replace: true });
      const [old] = await versionsOf(ana, 'a.txt');
      const res = await req(ana, 'POST', '/versions/restore', { path: 'a.txt', id: old!.id });
      expect(res.statusCode).toBe(204);
      expect(read(ana, 'a.txt')).toBe('antigo');
      const after = await versionsOf(ana, 'a.txt');
      expect(after).toHaveLength(1);
      expect(after[0]!.id).not.toBe(old!.id);
      const dl = await req(ana, 'GET', `/versions/download?path=a.txt&id=${after[0]!.id}`);
      expect(dl.body).toBe('atual');
    });

    it('com um id desconhecido dá 404 e não mexe no ficheiro', async () => {
      write(ana, 'a.txt', 'atual');
      const res = await req(ana, 'POST', '/versions/restore', { path: 'a.txt', id: 99 });
      expect(res.statusCode).toBe(404);
      expect(read(ana, 'a.txt')).toBe('atual');
    });

    it('não se restaura a versão de outra pessoa', async () => {
      write(ana, 'a.txt', 'antigo');
      await upload(ana, 'a.txt', 'atual', { replace: true });
      const [old] = await versionsOf(ana, 'a.txt');
      write(rui, 'a.txt', 'do rui');
      const res = await req(rui, 'POST', '/versions/restore', { path: 'a.txt', id: old!.id });
      expect(res.statusCode).toBe(404);
      expect(read(rui, 'a.txt')).toBe('do rui');
      expect(read(ana, 'a.txt')).toBe('atual');
    });

    it('corpo sem id é recusado (400)', async () => {
      expect((await req(ana, 'POST', '/versions/restore', { path: 'a.txt' })).statusCode).toBe(400);
    });
  });

  describe('pasta partilhada comigo (?share=)', () => {
    let shareView: number;
    let shareEdit: number;
    let versionId: number;

    beforeEach(async () => {
      write(ana, 'Fam/a.txt', 'antigo');
      write(ana, 'Fam2/b.txt', 'b');
      const view = await req(ana, 'POST', '/shares', { path: 'Fam', username: 'rui' });
      shareView = view.json().share.id;
      const edit = await req(ana, 'POST', '/shares', {
        path: 'Fam2',
        username: 'rui',
        canEdit: true,
      });
      shareEdit = edit.json().share.id;
      // Ana replaces the file in the shared folder: the version is hers.
      await upload(ana, 'a.txt', 'atual', { replace: true, folder: 'Fam' });
      versionId = (await versionsOf(ana, 'Fam/a.txt'))[0]!.id;
    });

    it('quem só pode ver lista e descarrega as versões do dono', async () => {
      const list = await versionsOf(rui, 'a.txt', `&share=${shareView}`);
      expect(list.map((v) => v.id)).toEqual([versionId]);
      const dl = await req(
        rui,
        'GET',
        `/versions/download?share=${shareView}&path=a.txt&id=${versionId}`,
      );
      expect(dl.body).toBe('antigo');
    });

    it('quem só pode ver não restaura (403)', async () => {
      const res = await req(rui, 'POST', `/versions/restore?share=${shareView}`, {
        path: 'a.txt',
        id: versionId,
      });
      expect(res.statusCode).toBe(403);
      expect(read(ana, 'Fam/a.txt')).toBe('atual');
    });

    it('quem pode editar restaura no espaço do dono', async () => {
      write(ana, 'Fam2/b.txt', 'b-antigo');
      await upload(ana, 'b.txt', 'b-atual', { replace: true, folder: 'Fam2' });
      const [v] = await versionsOf(ana, 'Fam2/b.txt');
      const res = await req(rui, 'POST', `/versions/restore?share=${shareEdit}`, {
        path: 'b.txt',
        id: v!.id,
      });
      expect(res.statusCode).toBe(204);
      expect(read(ana, 'Fam2/b.txt')).toBe('b-antigo');
    });

    it('quem pode editar e substitui um ficheiro guarda a versão no espaço do dono', async () => {
      await upload(rui, 'b.txt', 'do rui', {
        replace: true,
        query: `?share=${shareEdit}`,
      });
      expect(read(ana, 'Fam2/b.txt')).toBe('do rui');
      expect(await versionsOf(ana, 'Fam2/b.txt')).toHaveLength(1);
    });

    it('uma terceira pessoa sem acesso não vê nada (404)', async () => {
      const res = await req(eva, 'GET', `/versions?share=${shareView}&path=a.txt`);
      expect(res.statusCode).toBe(404);
    });
  });

  describe('sem sessão', () => {
    it.each([
      ['GET', '/versions?path=a.txt'],
      ['GET', '/versions/download?path=a.txt&id=1'],
      ['POST', '/versions/restore'],
    ] as const)('%s %s dá 401', async (method, url) => {
      expect((await req(null, method, url)).statusCode).toBe(401);
    });
  });

  describe('limite de versões configurado', () => {
    it('VERSIONS_KEEP limita as versões guardadas por ficheiro', async () => {
      await t.close();
      t = await createTestApp({ versionsKeep: 2 });
      ana = await t.createUser('ana');
      write(ana, 'a.txt', 'v0');
      for (const c of ['v1', 'v22', 'v333', 'v4444']) {
        await upload(ana, 'a.txt', c, { replace: true });
      }
      expect((await versionsOf(ana, 'a.txt')).map((v) => v.size)).toEqual([4, 3]);
    });
  });

  describe('limpeza periódica', () => {
    it('chama purgeExpired a cada minuto', async () => {
      await t.close();
      vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
      t = await createTestApp();
      const spy = vi.spyOn(t.container.versionsService, 'purgeExpired');
      expect(spy).not.toHaveBeenCalled();
      await vi.advanceTimersByTimeAsync(60_000);
      expect(spy).toHaveBeenCalledTimes(1);
      await vi.advanceTimersByTimeAsync(60_000);
      expect(spy).toHaveBeenCalledTimes(2);
    });
  });
});
