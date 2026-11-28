import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { FileRequestsService } from '../../src/modules/requests/requests.service.ts';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';
import { createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const DAY = 86_400_000;
const SECRET = 'segredo-de-teste-com-pelo-menos-32-caracteres';

describe('FileRequestsService', () => {
  let t: TestContext;
  let svc: FileRequestsService;
  let ana: TestUser;
  let rui: TestUser;
  let clock: Date;

  const ctxOf = (u: TestUser, space: 'personal' | 'shared' = 'personal'): SpaceContext => ({
    userId: u.user.id,
    space,
  });
  const mkdir = (u: TestUser, rel: string) =>
    fs.mkdirSync(path.join(t.container.layout.userDir(u.user.id), rel), { recursive: true });
  const options = (extra: object = {}) => ({ title: 'Fotos', expiresInDays: 7, ...extra });
  const notFound = expect.objectContaining({ code: 'REQUEST_NOT_FOUND' });

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    clock = new Date('2030-01-01T10:00:00.000Z');
    svc = new FileRequestsService({
      db: t.container.db,
      layout: t.container.layout,
      hasher: t.container.hasher,
      secret: SECRET,
      now: () => clock,
    });
    mkdir(ana, 'Casamento');
    mkdir(rui, 'Outra');
  });
  afterEach(() => t.close());

  describe('create', () => {
    it('cria o pedido para uma pasta existente e devolve o token <id>.<assinatura>', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      expect(r).toMatchObject({
        path: 'Casamento',
        title: 'Fotos',
        space: 'personal',
        hasPassword: false,
        createdAt: clock.toISOString(),
      });
      expect(r.token).toMatch(new RegExp(`^${r.id}\\.[\\w-]{32}$`));
    });

    it('pasta inexistente: FILE_NOT_FOUND', async () => {
      await expect(svc.create(ctxOf(ana), 'Nada', options())).rejects.toMatchObject({
        code: 'FILE_NOT_FOUND',
      });
    });

    it('a pasta de outra pessoa não conta como minha: FILE_NOT_FOUND', async () => {
      await expect(svc.create(ctxOf(ana), 'Outra', options())).rejects.toMatchObject({
        code: 'FILE_NOT_FOUND',
      });
    });

    it('ficheiro em vez de pasta: NOT_A_FOLDER', async () => {
      fs.writeFileSync(path.join(t.container.layout.userDir(ana.user.id), 'a.txt'), 'x');
      await expect(svc.create(ctxOf(ana), 'a.txt', options())).rejects.toMatchObject({
        code: 'NOT_A_FOLDER',
      });
    });

    it('título vazio ou só com espaços: INVALID_NAME', async () => {
      await expect(
        svc.create(ctxOf(ana), 'Casamento', options({ title: '   ' })),
      ).rejects.toMatchObject({ code: 'INVALID_NAME' });
      await expect(
        svc.create(ctxOf(ana), 'Casamento', options({ title: '' })),
      ).rejects.toMatchObject({ code: 'INVALID_NAME' });
    });

    it('o título é guardado sem espaços nas pontas', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ title: '  Fotos do dia  ' }));
      expect(r.title).toBe('Fotos do dia');
    });

    it.each([1, 7, 30])('validade de %i dia(s) define expiresAt', async (days) => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: days }));
      expect(r.expiresAt).toBe(new Date(clock.getTime() + days * DAY).toISOString());
    });

    it('validade null: nunca expira', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: null }));
      expect(r.expiresAt).toBeNull();
    });

    it('a password fica guardada como hash, nunca em claro', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ password: 'gato123' }));
      expect(r.hasPassword).toBe(true);
      const row = t.container.db.prepare('SELECT password_hash FROM file_requests').get() as {
        password_hash: string;
      };
      expect(row.password_hash).not.toContain('gato123');
      expect(await t.container.hasher.verify('gato123', row.password_hash)).toBe(true);
    });

    it('password vazia ou só com espaços: pedido sem password', async () => {
      const a = await svc.create(ctxOf(ana), 'Casamento', options({ password: '' }));
      const b = await svc.create(ctxOf(ana), 'Casamento', options({ password: '  ' }));
      expect(a.hasPassword).toBe(false);
      expect(b.hasPassword).toBe(false);
    });

    it('a raiz do espaço (caminho vazio) também é uma pasta válida', async () => {
      const r = await svc.create(ctxOf(ana), '', options());
      expect(r.path).toBe('');
    });

    it('caminho a sair do espaço é recusado', async () => {
      await expect(svc.create(ctxOf(ana), '../shared', options())).rejects.toMatchObject({
        code: 'INVALID_PATH',
      });
    });
  });

  describe('listMine', () => {
    it('devolve só os meus pedidos, do mais recente para o mais antigo', async () => {
      const a = await svc.create(ctxOf(ana), 'Casamento', options({ title: 'A' }));
      clock = new Date(clock.getTime() + 1000);
      const b = await svc.create(ctxOf(ana), 'Casamento', options({ title: 'B' }));
      await svc.create(ctxOf(rui), 'Outra', options({ title: 'do rui' }));
      expect(svc.listMine(ana.user.id).map((r) => r.id)).toEqual([b.id, a.id]);
      expect(svc.listMine(rui.user.id).map((r) => r.title)).toEqual(['do rui']);
    });

    it('sem pedidos devolve lista vazia', () => {
      expect(svc.listMine(ana.user.id)).toEqual([]);
    });
  });

  describe('revoke', () => {
    it('apaga o pedido e o token deixa de funcionar', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      svc.revoke(ana.user.id, r.id);
      expect(svc.listMine(ana.user.id)).toEqual([]);
      expect(() => svc.resolve(r.token)).toThrowError(notFound);
    });

    it('pedido de outra pessoa: REQUEST_NOT_FOUND e o pedido mantém-se', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      expect(() => svc.revoke(rui.user.id, r.id)).toThrowError(notFound);
      expect(svc.listMine(ana.user.id)).toHaveLength(1);
    });

    it('id inexistente: REQUEST_NOT_FOUND', () => {
      expect(() => svc.revoke(ana.user.id, 999)).toThrowError(notFound);
    });

    it('os ficheiros já recebidos ficam na pasta', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      const file = path.join(t.container.layout.userDir(ana.user.id), 'Casamento', 'foto.jpg');
      fs.writeFileSync(file, 'x');
      svc.revoke(ana.user.id, r.id);
      expect(fs.existsSync(file)).toBe(true);
    });
  });

  describe('resolve', () => {
    it('token certo devolve o pedido', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      expect(svc.resolve(r.token)).toMatchObject({
        id: r.id,
        ownerId: ana.user.id,
        path: 'Casamento',
      });
    });

    it.each([
      ['assinatura errada', (id: number) => `${id}.${'A'.repeat(32)}`],
      ['assinatura de tamanho diferente', (id: number) => `${id}.curta`],
      ['id inexistente', () => `999.${'A'.repeat(32)}`],
      ['sem ponto', (id: number) => `${id}`],
      ['assinatura vazia', (id: number) => `${id}.`],
      ['id não numérico', () => 'abc.def'],
      ['id negativo', () => `-1.${'A'.repeat(32)}`],
      ['vazio', () => ''],
    ])('%s: REQUEST_NOT_FOUND', async (_nome, make) => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      expect(() => svc.resolve(make(r.id))).toThrowError(notFound);
    });

    it('a assinatura de um pedido não serve para outro', async () => {
      const a = await svc.create(ctxOf(ana), 'Casamento', options());
      clock = new Date(clock.getTime() + 1000);
      const b = await svc.create(ctxOf(ana), 'Casamento', options());
      expect(() => svc.resolve(`${b.id}.${a.token.split('.')[1]}`)).toThrowError(notFound);
    });

    it('token assinado com outro segredo é recusado', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      const other = new FileRequestsService({
        db: t.container.db,
        layout: t.container.layout,
        hasher: t.container.hasher,
        secret: 'outro-segredo-com-pelo-menos-32-caracteres',
        now: () => clock,
      });
      expect(() => other.resolve(r.token)).toThrowError(notFound);
    });

    it('antes de expirar funciona; no instante de expirar já não', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: 1 }));
      clock = new Date(clock.getTime() + DAY - 1);
      expect(svc.resolve(r.token).id).toBe(r.id);
      clock = new Date(clock.getTime() + 1);
      expect(() => svc.resolve(r.token)).toThrowError(notFound);
    });

    it('sem validade nunca expira', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: null }));
      clock = new Date(clock.getTime() + 3650 * DAY);
      expect(svc.resolve(r.token).id).toBe(r.id);
    });
  });

  describe('checkPassword', () => {
    it('pedido sem password aceita qualquer coisa', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options());
      await expect(svc.checkPassword(svc.resolve(r.token), 'qualquer')).resolves.toBeUndefined();
    });

    it('password certa passa', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ password: 'gato123' }));
      await expect(svc.checkPassword(svc.resolve(r.token), 'gato123')).resolves.toBeUndefined();
    });

    it('password errada: LINK_PASSWORD_WRONG', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ password: 'gato123' }));
      await expect(svc.checkPassword(svc.resolve(r.token), 'cão')).rejects.toMatchObject({
        code: 'LINK_PASSWORD_WRONG',
      });
    });

    it('password vazia contra pedido com password: LINK_PASSWORD_WRONG', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ password: 'gato123' }));
      await expect(svc.checkPassword(svc.resolve(r.token), '')).rejects.toMatchObject({
        code: 'LINK_PASSWORD_WRONG',
      });
    });
  });

  describe('info', () => {
    it('mostra título, dono, validade e needsPassword', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ title: 'Fotos' }));
      expect(svc.info(svc.resolve(r.token), true)).toEqual({
        title: 'Fotos',
        owner: 'ana',
        needsPassword: true,
        expiresAt: r.expiresAt,
      });
    });

    it('nunca inclui o caminho, o espaço nem o hash da password', async () => {
      const r = await svc.create(ctxOf(ana), 'Casamento', options({ password: 'gato123' }));
      const info = svc.info(svc.resolve(r.token), false);
      const text = JSON.stringify(info);
      expect(Object.keys(info).sort()).toEqual(['expiresAt', 'needsPassword', 'owner', 'title']);
      expect(text).not.toContain('Casamento');
      expect(text).not.toContain('$2');
    });
  });

  describe('target', () => {
    let req: ReturnType<FileRequestsService['resolve']>;
    beforeEach(async () => {
      req = svc.resolve((await svc.create(ctxOf(ana), 'Casamento', options())).token);
    });

    it('sem from: a pasta do pedido, no espaço do dono', () => {
      expect(svc.target(req)).toEqual({
        ctx: { userId: ana.user.id, space: 'personal' },
        folder: 'Casamento',
      });
    });

    it('from vazio ou só com espaços: a pasta do pedido', () => {
      expect(svc.target(req, '').folder).toBe('Casamento');
      expect(svc.target(req, '   ').folder).toBe('Casamento');
    });

    it('com from: subpasta com esse nome', () => {
      expect(svc.target(req, 'Tia Maria').folder).toBe('Casamento/Tia Maria');
    });

    it('from com "/" fica só com a última parte (não sai da pasta)', () => {
      expect(svc.target(req, '../../x').folder).toBe('Casamento/x');
      expect(svc.target(req, 'a/b').folder).toBe('Casamento/b');
    });

    it('from igual a ".." ou terminado em ".." é recusado (INVALID_NAME)', () => {
      const invalid = expect.objectContaining({ code: 'INVALID_NAME' });
      expect(() => svc.target(req, '..')).toThrowError(invalid);
      expect(() => svc.target(req, 'x/..')).toThrowError(invalid);
      expect(() => svc.target(req, 'x/')).toThrowError(invalid);
    });

    it('caracteres proibidos no from são substituídos', () => {
      expect(svc.target(req, 'a:b*c').folder).toBe('Casamento/a_b_c');
    });

    it('pedido na raiz: com from a subpasta fica na raiz, sem from é a raiz', async () => {
      const root = svc.resolve((await svc.create(ctxOf(ana), '', options())).token);
      expect(svc.target(root, 'Rui').folder).toBe('Rui');
      expect(svc.target(root).folder).toBe('');
    });
  });

  describe('purgeExpired', () => {
    it('apaga só os expirados e devolve quantos', async () => {
      await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: 1 }));
      await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: 30 }));
      await svc.create(ctxOf(ana), 'Casamento', options({ expiresInDays: null }));
      clock = new Date(clock.getTime() + 2 * DAY);
      expect(svc.purgeExpired()).toBe(1);
      expect(svc.listMine(ana.user.id)).toHaveLength(2);
      expect(svc.purgeExpired()).toBe(0);
    });
  });
});
