import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';
import type { VersionsService } from '../../src/modules/versions/versions.service.ts';
import { createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const DAY = 86_400_000;

describe('VersionsService', () => {
  let t: TestContext;
  let svc: VersionsService;
  let ana: TestUser;
  let rui: TestUser;

  const ctxOf = (u: TestUser, space: 'personal' | 'shared' = 'personal'): SpaceContext => ({
    userId: u.user.id,
    space,
  });
  const dirOf = (u: TestUser) => t.container.layout.userDir(u.user.id);
  const write = (u: TestUser, rel: string, content: string) => {
    const full = path.join(dirOf(u), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    return full;
  };
  const read = (u: TestUser, rel: string) => fs.readFileSync(path.join(dirOf(u), rel), 'utf8');
  const versionsDir = () => path.join(t.container.layout.systemDir, 'versions');
  const stored = () => (fs.existsSync(versionsDir()) ? fs.readdirSync(versionsDir()) : []);
  /** Saves the current content of [rel] as a version and writes the new one. */
  const replaceWith = async (u: TestUser, rel: string, content: string, now?: Date) => {
    const saved = await svc.saveCurrent(ctxOf(u), path.join(dirOf(u), rel), now);
    write(u, rel, content);
    return saved;
  };

  beforeEach(async () => {
    t = await createTestApp({ versionsKeep: 3, versionsDays: 10 });
    svc = t.container.versionsService;
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  describe('saveCurrent', () => {
    it('move o ficheiro para system/versions e regista a versão', async () => {
      const abs = write(ana, 'a.txt', 'primeira');
      expect(await svc.saveCurrent(ctxOf(ana), abs)).toBe(true);
      expect(fs.existsSync(abs)).toBe(false);
      expect(stored()).toHaveLength(1);
      expect(fs.readFileSync(path.join(versionsDir(), stored()[0]!), 'utf8')).toBe('primeira');
      const list = await svc.list(ctxOf(ana), 'a.txt');
      expect(list).toHaveLength(1);
      expect(list[0]).toMatchObject({ size: 8 });
    });

    it('sem ficheiro devolve false e não regista nada', async () => {
      const abs = path.join(dirOf(ana), 'nao-existe.txt');
      expect(await svc.saveCurrent(ctxOf(ana), abs)).toBe(false);
      expect(stored()).toEqual([]);
    });

    it('uma pasta não é guardada como versão', async () => {
      const dir = path.join(dirOf(ana), 'pasta');
      fs.mkdirSync(dir, { recursive: true });
      expect(await svc.saveCurrent(ctxOf(ana), dir)).toBe(false);
      expect(fs.existsSync(dir)).toBe(true);
      expect(stored()).toEqual([]);
    });

    it('numa pasta de disco (external) devolve false e deixa o ficheiro', async () => {
      const disk = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-ver-'));
      try {
        const file = path.join(disk, 'a.txt');
        fs.writeFileSync(file, 'x');
        const ctx: SpaceContext = { ...ctxOf(ana), external: { id: 1, base: disk } };
        expect(await svc.saveCurrent(ctx, file)).toBe(false);
        expect(fs.existsSync(file)).toBe(true);
        expect(stored()).toEqual([]);
      } finally {
        fs.rmSync(disk, { recursive: true, force: true });
      }
    });
  });

  describe('list', () => {
    it('devolve da mais recente para a mais antiga', async () => {
      write(ana, 'a.txt', 'v1');
      await replaceWith(ana, 'a.txt', 'v22', new Date('2026-01-01T10:00:00Z'));
      await replaceWith(ana, 'a.txt', 'v333', new Date('2026-01-02T10:00:00Z'));
      const list = await svc.list(ctxOf(ana), 'a.txt');
      expect(list.map((v) => v.size)).toEqual([3, 2]);
      expect(list.map((v) => v.createdAt)).toEqual([
        '2026-01-02T10:00:00.000Z',
        '2026-01-01T10:00:00.000Z',
      ]);
    });

    it('é vazia para um ficheiro sem versões', async () => {
      write(ana, 'a.txt', 'x');
      expect(await svc.list(ctxOf(ana), 'a.txt')).toEqual([]);
    });

    it('está isolada por dono, espaço e caminho', async () => {
      write(ana, 'a.txt', 'ana');
      await replaceWith(ana, 'a.txt', 'novo');
      write(ana, 'sub/a.txt', 'sub');
      await replaceWith(ana, 'sub/a.txt', 'novo');
      write(rui, 'a.txt', 'rui');
      await replaceWith(rui, 'a.txt', 'novo');
      const sharedFile = path.join(t.container.layout.sharedDir, 'a.txt');
      fs.writeFileSync(sharedFile, 'partilhado');
      await svc.saveCurrent(ctxOf(ana, 'shared'), sharedFile);

      expect(await svc.list(ctxOf(ana), 'a.txt')).toHaveLength(1);
      expect(await svc.list(ctxOf(ana), 'sub/a.txt')).toHaveLength(1);
      expect(await svc.list(ctxOf(rui), 'a.txt')).toHaveLength(1);
      expect(await svc.list(ctxOf(ana, 'shared'), 'a.txt')).toHaveLength(1);
      expect(await svc.list(ctxOf(ana), 'outro.txt')).toEqual([]);
    });

    it('numa pasta de disco dá VERSIONS_UNAVAILABLE', async () => {
      const ctx: SpaceContext = { ...ctxOf(ana), external: { id: 1, base: os.tmpdir() } };
      await expect(svc.list(ctx, 'a.txt')).rejects.toMatchObject({ code: 'VERSIONS_UNAVAILABLE' });
    });

    it('na raiz dá NOT_A_FILE', async () => {
      await expect(svc.list(ctxOf(ana), '')).rejects.toMatchObject({ code: 'NOT_A_FILE' });
    });
  });

  describe('limite de versões (keep)', () => {
    it('apaga as mais antigas e os respetivos ficheiros', async () => {
      write(ana, 'a.txt', 'v0');
      for (let i = 1; i <= 5; i++) {
        await replaceWith(ana, 'a.txt', `v${i}`, new Date(Date.UTC(2026, 0, i)));
      }
      const list = await svc.list(ctxOf(ana), 'a.txt');
      expect(list).toHaveLength(3);
      // The 3 most recent are kept: v4, v3, v2 (current is v5).
      const contents = [];
      for (const v of list) {
        const f = await svc.file(ctxOf(ana), 'a.txt', v.id);
        contents.push(fs.readFileSync(f.absolutePath, 'utf8'));
      }
      expect(contents).toEqual(['v4', 'v3', 'v2']);
      expect(stored()).toHaveLength(3);
    });

    it('o limite aplica-se por ficheiro', async () => {
      write(ana, 'a.txt', 'x');
      write(ana, 'b.txt', 'x');
      for (let i = 0; i < 4; i++) {
        await replaceWith(ana, 'a.txt', `a${i}`);
        await replaceWith(ana, 'b.txt', `b${i}`);
      }
      expect(await svc.list(ctxOf(ana), 'a.txt')).toHaveLength(3);
      expect(await svc.list(ctxOf(ana), 'b.txt')).toHaveLength(3);
    });

    it('com keep=0 não fica nenhuma versão (nem ficheiro)', async () => {
      await t.close();
      t = await createTestApp({ versionsKeep: 0 });
      svc = t.container.versionsService;
      ana = await t.createUser('ana');
      write(ana, 'a.txt', 'v1');
      expect(await replaceWith(ana, 'a.txt', 'v2')).toBe(true);
      expect(await svc.list(ctxOf(ana), 'a.txt')).toEqual([]);
      expect(stored()).toEqual([]);
      expect(read(ana, 'a.txt')).toBe('v2');
    });
  });

  describe('purgeExpired', () => {
    it('apaga só as versões com mais dias do que o prazo', async () => {
      const now = new Date('2026-06-30T12:00:00Z');
      write(ana, 'a.txt', 'v0');
      await replaceWith(ana, 'a.txt', 'v1', new Date(now.getTime() - 11 * DAY)); // expired
      await replaceWith(ana, 'a.txt', 'v2', new Date(now.getTime() - 9 * DAY)); // recent
      const removed = await svc.purgeExpired(now);
      expect(removed).toBe(1);
      const list = await svc.list(ctxOf(ana), 'a.txt');
      expect(list).toHaveLength(1);
      expect(stored()).toHaveLength(1);
    });

    it('não apaga nada quando todas estão dentro do prazo', async () => {
      write(ana, 'a.txt', 'v0');
      await replaceWith(ana, 'a.txt', 'v1', new Date());
      expect(await svc.purgeExpired()).toBe(0);
      expect(stored()).toHaveLength(1);
    });

    it('apaga de todos os donos', async () => {
      const old = new Date(Date.now() - 20 * DAY);
      write(ana, 'a.txt', '1');
      write(rui, 'b.txt', '1');
      await replaceWith(ana, 'a.txt', '2', old);
      await replaceWith(rui, 'b.txt', '2', old);
      expect(await svc.purgeExpired()).toBe(2);
      expect(stored()).toEqual([]);
    });
  });

  describe('file', () => {
    it('devolve o conteúdo e o nome da versão pedida', async () => {
      write(ana, 'docs/nota.txt', 'antigo');
      await replaceWith(ana, 'docs/nota.txt', 'novo');
      const [v] = await svc.list(ctxOf(ana), 'docs/nota.txt');
      const file = await svc.file(ctxOf(ana), 'docs/nota.txt', v!.id);
      expect(fs.readFileSync(file.absolutePath, 'utf8')).toBe('antigo');
      expect(file).toMatchObject({ name: 'nota.txt', size: 6 });
    });

    it('com o id de outro ficheiro dá VERSION_NOT_FOUND', async () => {
      write(ana, 'a.txt', '1');
      write(ana, 'b.txt', '1');
      await replaceWith(ana, 'a.txt', '2');
      const [v] = await svc.list(ctxOf(ana), 'a.txt');
      await expect(svc.file(ctxOf(ana), 'b.txt', v!.id)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
    });

    it('com o id de outra pessoa dá VERSION_NOT_FOUND', async () => {
      write(ana, 'a.txt', '1');
      await replaceWith(ana, 'a.txt', '2');
      const [v] = await svc.list(ctxOf(ana), 'a.txt');
      await expect(svc.file(ctxOf(rui), 'a.txt', v!.id)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
    });

    it('com um id inexistente dá VERSION_NOT_FOUND', async () => {
      write(ana, 'a.txt', '1');
      await expect(svc.file(ctxOf(ana), 'a.txt', 999)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
    });

    it('se o ficheiro da versão desapareceu do disco dá VERSION_NOT_FOUND', async () => {
      write(ana, 'a.txt', '1');
      await replaceWith(ana, 'a.txt', '2');
      const [v] = await svc.list(ctxOf(ana), 'a.txt');
      fs.rmSync(path.join(versionsDir(), String(v!.id)));
      await expect(svc.file(ctxOf(ana), 'a.txt', v!.id)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
    });
  });

  describe('restore', () => {
    it('o atual passa a versão, a escolhida fica no lugar e a sua linha desaparece', async () => {
      write(ana, 'a.txt', 'antigo');
      await replaceWith(ana, 'a.txt', 'atual');
      const [old] = await svc.list(ctxOf(ana), 'a.txt');

      await svc.restore(ctxOf(ana), 'a.txt', old!.id);

      expect(read(ana, 'a.txt')).toBe('antigo');
      const list = await svc.list(ctxOf(ana), 'a.txt');
      expect(list).toHaveLength(1);
      expect(list.some((v) => v.id === old!.id)).toBe(false);
      const f = await svc.file(ctxOf(ana), 'a.txt', list[0]!.id);
      expect(fs.readFileSync(f.absolutePath, 'utf8')).toBe('atual');
      expect(stored()).toHaveLength(1);
    });

    it('se o ficheiro entretanto foi apagado, recria-o', async () => {
      write(ana, 'pasta/a.txt', 'antigo');
      await replaceWith(ana, 'pasta/a.txt', 'atual');
      const [old] = await svc.list(ctxOf(ana), 'pasta/a.txt');
      fs.rmSync(path.join(dirOf(ana), 'pasta'), { recursive: true });

      await svc.restore(ctxOf(ana), 'pasta/a.txt', old!.id);

      expect(read(ana, 'pasta/a.txt')).toBe('antigo');
      expect(await svc.list(ctxOf(ana), 'pasta/a.txt')).toEqual([]);
    });

    it('com um id inexistente dá VERSION_NOT_FOUND e não mexe no ficheiro', async () => {
      write(ana, 'a.txt', 'atual');
      await expect(svc.restore(ctxOf(ana), 'a.txt', 42)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
      expect(read(ana, 'a.txt')).toBe('atual');
    });

    it('se o ficheiro da versão desapareceu dá VERSION_NOT_FOUND e mantém o atual', async () => {
      write(ana, 'a.txt', 'antigo');
      await replaceWith(ana, 'a.txt', 'atual');
      const [v] = await svc.list(ctxOf(ana), 'a.txt');
      fs.rmSync(path.join(versionsDir(), String(v!.id)));
      await expect(svc.restore(ctxOf(ana), 'a.txt', v!.id)).rejects.toMatchObject({
        code: 'VERSION_NOT_FOUND',
      });
      expect(read(ana, 'a.txt')).toBe('atual');
    });

    it('numa pasta de disco dá VERSIONS_UNAVAILABLE', async () => {
      const ctx: SpaceContext = { ...ctxOf(ana), external: { id: 1, base: os.tmpdir() } };
      await expect(svc.restore(ctx, 'a.txt', 1)).rejects.toMatchObject({
        code: 'VERSIONS_UNAVAILABLE',
      });
    });

    it('na raiz dá NOT_A_FILE', async () => {
      await expect(svc.restore(ctxOf(ana), '', 1)).rejects.toMatchObject({ code: 'NOT_A_FILE' });
    });
  });
});
