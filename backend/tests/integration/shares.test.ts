import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('partilhar pastas com outras pessoas', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;
  let eva: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    eva = await t.createUser('eva');
    for (const [rel, content] of [
      ['Família/foto.jpg', 'foto'],
      ['Família/2024/praia.txt', 'mar'],
      ['privado.txt', 'só meu'],
    ]) {
      const full = path.join(anaDir(), rel!);
      fs.mkdirSync(path.dirname(full), { recursive: true });
      fs.writeFileSync(full, content!);
    }
  });
  afterEach(() => t.close());

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const req = (who: TestUser, method: string, url: string, payload?: object) =>
    t.app.inject({
      method: method as 'GET',
      url: `${API}${url}`,
      headers: who.auth,
      payload,
    });
  const share = async (canEdit = false, username = 'rui', folder = 'Família') =>
    (await req(ana, 'POST', '/shares', { path: folder, username, canEdit })).json().share as {
      id: number;
    };

  it('partilhar: aparece nas minhas partilhas e em "partilhado comigo" de quem recebe', async () => {
    const res = await req(ana, 'POST', '/shares', { path: 'Família', username: 'rui' });
    expect(res.statusCode).toBe(201);
    expect(res.json().share).toMatchObject({
      name: 'Família',
      path: 'Família',
      owner: 'ana',
      user: 'rui',
      canEdit: false,
    });

    expect((await req(ana, 'GET', '/shares')).json().shares).toHaveLength(1);
    const incoming = (await req(rui, 'GET', '/shares/incoming')).json().shares;
    expect(incoming).toEqual([
      expect.objectContaining({ name: 'Família', owner: 'ana', canEdit: false }),
    ]);
    // Quem recebe não vê onde a pasta está no espaço da Ana.
    expect(incoming[0].path).toBeUndefined();
    expect((await req(eva, 'GET', '/shares/incoming')).json().shares).toEqual([]);
  });

  it('partilhar outra vez com a mesma pessoa só muda a permissão', async () => {
    const a = await share(false);
    const b = await share(true);
    expect(b.id).toBe(a.id);
    expect((await req(ana, 'GET', '/shares')).json().shares[0].canEdit).toBe(true);
  });

  it('erros: pessoa inexistente, eu próprio, ficheiro, raiz', async () => {
    const code = async (body: object) =>
      (await req(ana, 'POST', '/shares', body)).json().error.code;
    expect(await code({ path: 'Família', username: 'ninguém' })).toBe('USER_NOT_FOUND');
    expect(await code({ path: 'Família', username: 'ana' })).toBe('CANNOT_SHARE_WITH_SELF');
    expect(await code({ path: 'privado.txt', username: 'rui' })).toBe('NOT_A_FOLDER');
    expect(await code({ path: '/', username: 'rui' })).toBe('INVALID_PATH');
  });

  describe('quem recebe (só ver)', () => {
    let id: number;
    beforeEach(async () => {
      id = (await share(false)).id;
    });

    it('lista, pesquisa, vê e descarrega, com caminhos relativos à pasta', async () => {
      const list = (await req(rui, 'GET', `/files?share=${id}`)).json();
      expect(list.path).toBe('');
      expect(list.entries.map((e: { path: string }) => e.path)).toEqual(['2024', 'foto.jpg']);
      const sub = (await req(rui, 'GET', `/files?share=${id}&path=2024`)).json();
      expect(sub.entries[0].path).toBe('2024/praia.txt');
      expect((await req(rui, 'GET', `/files/download?share=${id}&path=foto.jpg`)).body).toBe(
        'foto',
      );
      const found = (await req(rui, 'GET', `/files/search?share=${id}&q=praia`)).json();
      expect(found.entries.map((e: { path: string }) => e.path)).toEqual(['2024/praia.txt']);
    });

    it('não sai da pasta partilhada com ../', async () => {
      const res = await req(rui, 'GET', `/files/download?share=${id}&path=../privado.txt`);
      expect(res.json().error.code).toBe('INVALID_PATH');
    });

    it('não pode alterar nada', async () => {
      const forbidden = [
        await req(rui, 'POST', `/files/folders?share=${id}`, { path: '', name: 'nova' }),
        await req(rui, 'DELETE', `/files?share=${id}&path=foto.jpg`),
        await req(rui, 'POST', `/files/rename?share=${id}`, { path: 'foto.jpg', name: 'x.jpg' }),
        await req(rui, 'POST', `/uploads?share=${id}`, { path: '', name: 'a.txt', size: 1 }),
      ];
      for (const res of forbidden) {
        expect(res.statusCode).toBe(403);
        expect(res.json().error.message).toBe('Só tens permissão para ver esta pasta');
      }
      expect(fs.existsSync(path.join(anaDir(), 'Família/foto.jpg'))).toBe(true);
    });

    it('outra pessoa não usa a partilha do Rui', async () => {
      const res = await req(eva, 'GET', `/files?share=${id}`);
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('SHARE_NOT_FOUND');
    });

    it('o Rui pode sair da pasta; a Ana deixa de a ver nas partilhas', async () => {
      expect((await req(rui, 'DELETE', `/shares/${id}`)).statusCode).toBe(204);
      expect((await req(ana, 'GET', '/shares')).json().shares).toEqual([]);
      expect((await req(rui, 'GET', `/files?share=${id}`)).statusCode).toBe(404);
    });

    it('a pasta deixou de existir: SHARE_NOT_FOUND', async () => {
      fs.rmSync(path.join(anaDir(), 'Família'), { recursive: true });
      expect((await req(rui, 'GET', `/files?share=${id}`)).json().error.code).toBe(
        'SHARE_NOT_FOUND',
      );
    });
  });

  describe('quem recebe (pode editar)', () => {
    let id: number;
    beforeEach(async () => {
      id = (await share(true)).id;
    });

    it('cria pastas, muda nomes e copia/move lá dentro', async () => {
      expect(
        (await req(rui, 'POST', `/files/folders?share=${id}`, { path: '', name: 'Natal' }))
          .statusCode,
      ).toBe(201);
      expect(fs.existsSync(path.join(anaDir(), 'Família/Natal'))).toBe(true);

      await req(rui, 'POST', `/files/rename?share=${id}`, { path: 'foto.jpg', name: 'f.jpg' });
      expect(fs.existsSync(path.join(anaDir(), 'Família/f.jpg'))).toBe(true);

      const moved = await req(rui, 'POST', `/files/move?share=${id}`, {
        paths: ['f.jpg'],
        to: { space: 'personal', path: 'Natal' },
      });
      expect(moved.statusCode).toBe(200);
      expect(fs.existsSync(path.join(anaDir(), 'Família/Natal/f.jpg'))).toBe(true);
      // Não foi parar ao espaço pessoal do Rui.
      expect(fs.existsSync(path.join(t.container.layout.userDir(rui.user.id), 'Natal'))).toBe(
        false,
      );
    });

    it('envio retomável: o ficheiro fica na pasta da Ana e conta para a quota dela', async () => {
      const created = await req(rui, 'POST', `/uploads?share=${id}`, {
        path: '2024',
        name: 'novo.txt',
        size: 3,
      });
      expect(created.statusCode).toBe(201);
      const upload = created.json();
      const done = await t.app.inject({
        method: 'PATCH',
        url: `${API}/uploads/${upload.id}`,
        headers: {
          ...rui.auth,
          'content-type': 'application/offset+octet-stream',
          'upload-offset': '0',
        },
        payload: Buffer.from('abc'),
      });
      expect(done.statusCode).toBe(200);
      expect(fs.readFileSync(path.join(anaDir(), 'Família/2024/novo.txt'), 'utf8')).toBe('abc');

      // Quota da Ana cheia: o Rui também não consegue enviar para a pasta dela.
      await req(await t.createUser('chefe', 'admin'), 'PUT', `/users/${ana.user.id}/quota`, {
        quotaBytes: 1,
      });
      const full = await req(rui, 'POST', `/uploads?share=${id}`, {
        path: '',
        name: 'b.txt',
        size: 10,
      });
      expect(full.json().error.code).toBe('QUOTA_EXCEEDED');
    });

    it('apagar vai para o Lixo da Ana, que o restaura para o sítio certo', async () => {
      expect((await req(rui, 'DELETE', `/files?share=${id}&path=2024/praia.txt`)).statusCode).toBe(
        204,
      );
      const items = (await req(ana, 'GET', '/trash')).json().items;
      expect(items[0].originalPath).toBe('Família/2024/praia.txt');
      await req(ana, 'POST', '/trash/restore', { ids: [items[0].id] });
      expect(fs.existsSync(path.join(anaDir(), 'Família/2024/praia.txt'))).toBe(true);
    });

    it('não pode apagar a própria pasta partilhada', async () => {
      const res = await req(rui, 'POST', `/files/trash?share=${id}`, { paths: ['.'] });
      expect(res.json().error.code).toBe('CANNOT_DELETE_ROOT');
    });
  });

  describe('o dono gere as partilhas', () => {
    it('muda a permissão; outra pessoa não pode', async () => {
      const { id } = await share(false);
      const ok = await req(ana, 'PUT', `/shares/${id}`, { canEdit: true });
      expect(ok.json().share.canEdit).toBe(true);
      const byEva = await req(eva, 'PUT', `/shares/${id}`, { canEdit: false });
      expect(byEva.json().error.code).toBe('SHARE_NOT_FOUND');
      // Nem o Rui pode dar-se a si próprio mais permissões.
      expect((await req(rui, 'PUT', `/shares/${id}`, { canEdit: true })).statusCode).toBe(404);
    });

    it('deixar de partilhar corta o acesso logo', async () => {
      const { id } = await share(true);
      expect((await req(ana, 'DELETE', `/shares/${id}`)).statusCode).toBe(204);
      expect((await req(rui, 'GET', `/files?share=${id}`)).statusCode).toBe(404);
      expect((await req(eva, 'DELETE', `/shares/${id}`)).statusCode).toBe(404);
    });
  });
});
