import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { TRASH_RETENTION_MS } from '../../src/modules/trash/trash.service.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('Lixo', () => {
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
  const write = (dir: string, rel: string, content = 'x') => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
  };
  const req = (who: TestUser, method: 'GET' | 'POST' | 'DELETE', url: string, payload?: object) =>
    t.app.inject({ method, url: `${API}${url}`, headers: who.auth, payload });
  const trashList = async (who: TestUser, space = 'personal') =>
    (await req(who, 'GET', `/trash?space=${space}`)).json().items;

  describe('apagar move para o Lixo', () => {
    it('DELETE /files move o ficheiro para o Lixo (sai do espaço, aparece no Lixo)', async () => {
      write(anaDir(), 'a.txt', '12345');
      const res = await req(ana, 'DELETE', '/files?path=a.txt');
      expect(res.statusCode).toBe(204);
      expect(fs.existsSync(path.join(anaDir(), 'a.txt'))).toBe(false);

      const items = await trashList(ana);
      expect(items).toHaveLength(1);
      expect(items[0]).toMatchObject({
        name: 'a.txt',
        originalPath: 'a.txt',
        type: 'file',
        size: 5,
        files: 1,
      });
      const ttl = Date.parse(items[0].expiresAt) - Date.parse(items[0].deletedAt);
      expect(ttl).toBe(TRASH_RETENTION_MS);
    });

    it('a lista diz o prazo do Lixo, em horas', async () => {
      expect((await req(ana, 'GET', '/trash')).json().retentionHours).toBe(2);
    });

    it('TRASH_RETENTION_HOURS muda o prazo', async () => {
      const t30 = await createTestApp({ trashRetentionHours: 720 });
      try {
        const eva = await t30.createUser('eva');
        const dir = t30.container.layout.userDir(eva.user.id);
        write(dir, 'a.txt');
        const del = await t30.app.inject({
          method: 'DELETE',
          url: `${API}/files?path=a.txt`,
          headers: eva.auth,
        });
        expect(del.statusCode).toBeLessThan(300);
        const res = (
          await t30.app.inject({ method: 'GET', url: `${API}/trash`, headers: eva.auth })
        ).json();
        expect(res.retentionHours).toBe(720);
        const [item] = res.items;
        expect(Date.parse(item.expiresAt) - Date.parse(item.deletedAt)).toBe(720 * 3_600_000);
      } finally {
        await t30.close();
      }
    });

    it('pasta com conteúdo: guarda tamanho e número de ficheiros', async () => {
      write(anaDir(), 'fotos/1.jpg', '123');
      write(anaDir(), 'fotos/sub/2.jpg', '45');
      await req(ana, 'DELETE', '/files?path=fotos');
      expect((await trashList(ana))[0]).toMatchObject({
        name: 'fotos',
        type: 'folder',
        size: 5,
        files: 2,
      });
    });

    it('POST /files/trash apaga vários de uma vez', async () => {
      write(anaDir(), 'a.txt');
      write(anaDir(), 'b.txt');
      write(anaDir(), 'p/c.txt');
      const res = await req(ana, 'POST', '/files/trash', { paths: ['a.txt', 'b.txt', 'p'] });
      expect(res.statusCode).toBe(200);
      expect(res.json().trashed).toHaveLength(3);
      expect(fs.readdirSync(anaDir())).toEqual([]);
    });

    it('pasta e algo dentro dela na mesma seleção: move só a pasta', async () => {
      write(anaDir(), 'p/c.txt');
      const res = await req(ana, 'POST', '/files/trash', { paths: ['p/c.txt', 'p'] });
      expect(res.json().trashed.map((i: { name: string }) => i.name)).toEqual(['p']);
    });

    it('se um dos caminhos não existir, não move nenhum', async () => {
      write(anaDir(), 'a.txt');
      const res = await req(ana, 'POST', '/files/trash', { paths: ['a.txt', 'nao-existe'] });
      expect(res.statusCode).toBe(404);
      expect(fs.existsSync(path.join(anaDir(), 'a.txt'))).toBe(true);
      expect(await trashList(ana)).toEqual([]);
    });

    it('não deixa apagar a raiz', async () => {
      const res = await req(ana, 'POST', '/files/trash', { paths: [''] });
      expect(res.statusCode).toBe(400);
    });

    it('apagar liberta a quota (o Lixo não conta)', async () => {
      write(anaDir(), 'a.txt', '1234567890');
      await req(ana, 'DELETE', '/files?path=a.txt');
      const storage = (await req(ana, 'GET', '/storage')).json();
      expect(storage.me.bytes).toBe(0);
    });
  });

  describe('listagem de pastas mostra quantos itens têm', () => {
    it('itemCount nas pastas, null nos ficheiros', async () => {
      write(anaDir(), 'cheia/1.txt');
      write(anaDir(), 'cheia/2.txt');
      fs.mkdirSync(path.join(anaDir(), 'vazia'));
      write(anaDir(), 'f.txt');
      const entries = (await req(ana, 'GET', '/files')).json().entries;
      const byName = Object.fromEntries(
        entries.map((e: { name: string; itemCount: number | null }) => [e.name, e.itemCount]),
      );
      expect(byName).toEqual({ cheia: 2, vazia: 0, 'f.txt': null });
    });
  });

  describe('restaurar', () => {
    it('volta ao sítio original, recriando pastas que faltem', async () => {
      write(anaDir(), 'docs/2024/a.txt', 'abc');
      await req(ana, 'DELETE', '/files?path=docs/2024/a.txt');
      await req(ana, 'DELETE', '/files?path=docs');
      const [item] = (await trashList(ana)).filter((i: { name: string }) => i.name === 'a.txt');

      const res = await req(ana, 'POST', '/trash/restore', { ids: [item.id] });
      expect(res.json().restored).toEqual([{ id: item.id, path: 'docs/2024/a.txt' }]);
      expect(fs.readFileSync(path.join(anaDir(), 'docs/2024/a.txt'), 'utf8')).toBe('abc');
      expect((await trashList(ana)).map((i: { name: string }) => i.name)).toEqual(['docs']);
    });

    it('se o nome já estiver ocupado, restaura como "nome (1)"', async () => {
      write(anaDir(), 'a.txt', 'velho');
      await req(ana, 'DELETE', '/files?path=a.txt');
      write(anaDir(), 'a.txt', 'novo');
      const [item] = await trashList(ana);
      const res = await req(ana, 'POST', '/trash/restore', { ids: [item.id] });
      expect(res.json().restored[0].path).toBe('a (1).txt');
      expect(fs.readFileSync(path.join(anaDir(), 'a (1).txt'), 'utf8')).toBe('velho');
    });
  });

  describe('apagar de vez e esvaziar', () => {
    it('POST /trash/delete remove do disco e do Lixo', async () => {
      write(anaDir(), 'a.txt');
      await req(ana, 'DELETE', '/files?path=a.txt');
      const [item] = await trashList(ana);
      const res = await req(ana, 'POST', '/trash/delete', { ids: [item.id] });
      expect(res.statusCode).toBe(204);
      expect(await trashList(ana)).toEqual([]);
      expect(fs.existsSync(path.join(t.container.layout.trashDir, String(item.id)))).toBe(false);
    });

    it('DELETE /trash esvazia só o Lixo desse espaço', async () => {
      write(anaDir(), 'a.txt');
      write(t.container.layout.sharedDir, 's.txt');
      await req(ana, 'DELETE', '/files?path=a.txt');
      await req(ana, 'DELETE', '/files?space=shared&path=s.txt');
      const res = await req(ana, 'DELETE', '/trash?space=personal');
      expect(res.json()).toEqual({ deleted: 1 });
      expect(await trashList(ana, 'shared')).toHaveLength(1);
    });
  });

  describe('permissões', () => {
    it('o Lixo pessoal só é visto pelo dono', async () => {
      write(anaDir(), 'a.txt');
      await req(ana, 'DELETE', '/files?path=a.txt');
      expect(await trashList(rui)).toEqual([]);
      const [item] = await trashList(ana);
      for (const url of ['/trash/restore', '/trash/delete']) {
        const res = await req(rui, 'POST', url, { ids: [item.id] });
        expect(res.statusCode).toBe(404);
        expect(res.json().error.code).toBe('TRASH_ITEM_NOT_FOUND');
      }
    });

    it('o Lixo partilhado é visto e restaurado por todos', async () => {
      write(t.container.layout.sharedDir, 's.txt');
      await req(ana, 'DELETE', '/files?space=shared&path=s.txt');
      const [item] = await trashList(rui, 'shared');
      expect(item.name).toBe('s.txt');
      const res = await req(rui, 'POST', '/trash/restore?space=shared', { ids: [item.id] });
      expect(res.statusCode).toBe(200);
      expect(fs.existsSync(path.join(t.container.layout.sharedDir, 's.txt'))).toBe(true);
    });

    it('um item do partilhado não é encontrado pelo Lixo pessoal', async () => {
      write(t.container.layout.sharedDir, 's.txt');
      await req(ana, 'DELETE', '/files?space=shared&path=s.txt');
      const [item] = await trashList(ana, 'shared');
      const res = await req(ana, 'POST', '/trash/restore', { ids: [item.id] });
      expect(res.statusCode).toBe(404);
    });

    it('exige sessão', async () => {
      const res = await t.app.inject({ url: `${API}/trash` });
      expect(res.statusCode).toBe(401);
    });
  });

  describe('eliminação automática ao fim de 2 h', () => {
    it('purgeExpired apaga só o que passou do prazo', async () => {
      const { trashService } = t.container;
      write(anaDir(), 'velho.txt');
      write(anaDir(), 'novo.txt');
      const ctx = { userId: ana.user.id, space: 'personal' as const };
      const start = new Date('2026-01-01T10:00:00Z');
      await trashService.moveToTrash(ctx, ['velho.txt'], start);
      await trashService.moveToTrash(ctx, ['novo.txt'], new Date('2026-01-01T11:00:00Z'));

      // 2 h after the first: only the "old" one has expired.
      const removed = await trashService.purgeExpired(new Date('2026-01-01T12:00:00Z'));
      expect(removed).toBe(1);
      expect(trashService.list(ctx).map((i) => i.name)).toEqual(['novo.txt']);
    });

    it('limpa pastas do Lixo sem registo (ex.: de contas removidas)', async () => {
      const orphan = path.join(t.container.layout.trashDir, '999');
      write(orphan, 'x.txt');
      await t.container.trashService.purgeExpired();
      expect(fs.existsSync(orphan)).toBe(false);
    });
  });
});
