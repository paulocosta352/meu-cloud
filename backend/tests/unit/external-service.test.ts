import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { t as translate } from '../../src/i18n/i18n.ts';
import {
  listSubfolders,
  type ExternalFoldersService,
} from '../../src/modules/external/external.service.ts';
import { allowanceFor } from '../../src/modules/storage/quota.service.ts';
import { createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('ExternalFoldersService', () => {
  let t: TestContext;
  let svc: ExternalFoldersService;
  let ana: TestUser;
  let rui: TestUser;
  let outside: string;
  let disk: string;

  beforeEach(async () => {
    t = await createTestApp();
    svc = t.container.externalFoldersService;
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    outside = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-ext-'));
    disk = path.join(outside, 'Fotos');
    fs.mkdirSync(disk);
    fs.writeFileSync(path.join(disk, 'a.txt'), 'olá');
  });
  afterEach(async () => {
    await t.close();
    fs.rmSync(outside, { recursive: true, force: true });
  });

  describe('create', () => {
    it('junta a pasta, com o nome aparado e sem acesso para ninguém', () => {
      const f = svc.create('  Fotos antigas ', disk, 'none');
      expect(f).toMatchObject({
        name: 'Fotos antigas',
        path: path.resolve(disk),
        everyone: 'none',
        available: true,
        access: [],
      });
    });

    it('nome vazio dá INVALID_NAME', () => {
      expect(() => svc.create('   ', disk, 'none')).toThrow(
        expect.objectContaining({ code: 'INVALID_NAME' }),
      );
    });

    it('nome com mais de 255 caracteres dá INVALID_NAME', () => {
      expect(() => svc.create('x'.repeat(256), disk, 'none')).toThrow(
        expect.objectContaining({ code: 'INVALID_NAME' }),
      );
    });

    it('caminho relativo dá STORAGE_PATH_INVALID com a frase de caminho relativo', () => {
      try {
        svc.create('x', 'pasta/relativa', 'none');
        expect.unreachable();
      } catch (err) {
        expect(err).toMatchObject({ code: 'STORAGE_PATH_INVALID' });
        expect((err as Error).message).toBe(translate('pt', 'error.storagePathRelative'));
      }
    });

    it('pasta que não existe dá FILE_NOT_FOUND', () => {
      expect(() => svc.create('x', path.join(outside, 'nao-existe'), 'none')).toThrow(
        expect.objectContaining({ code: 'FILE_NOT_FOUND' }),
      );
    });

    it('um ficheiro (não pasta) dá FILE_NOT_FOUND', () => {
      expect(() => svc.create('x', path.join(disk, 'a.txt'), 'none')).toThrow(
        expect.objectContaining({ code: 'FILE_NOT_FOUND' }),
      );
    });

    it('pasta dentro da cloud é recusada', () => {
      const inside = path.join(t.storageDir, 'qualquer');
      fs.mkdirSync(inside, { recursive: true });
      try {
        svc.create('x', inside, 'none');
        expect.unreachable();
      } catch (err) {
        expect(err).toMatchObject({ code: 'STORAGE_PATH_INVALID' });
        expect((err as Error).message).toBe(translate('pt', 'error.externalInsideCloud'));
      }
    });

    it('a própria raiz da cloud é recusada', () => {
      expect(() => svc.create('x', t.storageDir, 'none')).toThrow(
        expect.objectContaining({ code: 'STORAGE_PATH_INVALID' }),
      );
    });

    it('pasta que contém a cloud é recusada', () => {
      expect(() => svc.create('x', path.dirname(t.storageDir), 'none')).toThrow(
        expect.objectContaining({ code: 'STORAGE_PATH_INVALID' }),
      );
    });

    it('o mesmo caminho duas vezes dá ALREADY_EXISTS', () => {
      svc.create('a', disk, 'none');
      expect(() => svc.create('b', disk, 'view')).toThrow(
        expect.objectContaining({ code: 'ALREADY_EXISTS' }),
      );
    });
  });

  describe('update e remove', () => {
    it('muda o nome e o acesso de todos', () => {
      const f = svc.create('a', disk, 'none');
      const up = svc.update(f.id, { name: ' Novo ', everyone: 'edit' });
      expect(up).toMatchObject({ name: 'Novo', everyone: 'edit' });
    });

    it('mudar só o nome mantém o acesso de todos', () => {
      const f = svc.create('a', disk, 'view');
      expect(svc.update(f.id, { name: 'b' })).toMatchObject({ name: 'b', everyone: 'view' });
    });

    it('nome vazio dá INVALID_NAME e não altera nada', () => {
      const f = svc.create('a', disk, 'none');
      expect(() => svc.update(f.id, { name: '  ' })).toThrow(
        expect.objectContaining({ code: 'INVALID_NAME' }),
      );
      expect(svc.get(f.id).name).toBe('a');
    });

    it('atualizar uma pasta inexistente dá SHARE_NOT_FOUND', () => {
      expect(() => svc.update(99, { name: 'x' })).toThrow(
        expect.objectContaining({ code: 'SHARE_NOT_FOUND' }),
      );
    });

    it('remover não apaga os ficheiros do disco', () => {
      const f = svc.create('a', disk, 'none');
      svc.remove(f.id);
      expect(svc.list()).toEqual([]);
      expect(fs.readFileSync(path.join(disk, 'a.txt'), 'utf8')).toBe('olá');
    });

    it('remover uma pasta inexistente dá SHARE_NOT_FOUND', () => {
      expect(() => svc.remove(99)).toThrow(expect.objectContaining({ code: 'SHARE_NOT_FOUND' }));
    });
  });

  describe('setAccess', () => {
    it('dá acesso, muda-o e retira-o com null', () => {
      const f = svc.create('a', disk, 'none');
      expect(svc.setAccess(f.id, ana.user.id, false).access).toEqual([
        { userId: ana.user.id, username: 'ana', canEdit: false },
      ]);
      expect(svc.setAccess(f.id, ana.user.id, true).access).toEqual([
        { userId: ana.user.id, username: 'ana', canEdit: true },
      ]);
      expect(svc.setAccess(f.id, ana.user.id, null).access).toEqual([]);
    });

    it('utilizador inexistente dá USER_NOT_FOUND', () => {
      const f = svc.create('a', disk, 'none');
      expect(() => svc.setAccess(f.id, 999, true)).toThrow(
        expect.objectContaining({ code: 'USER_NOT_FOUND' }),
      );
    });

    it('pasta inexistente dá SHARE_NOT_FOUND', () => {
      expect(() => svc.setAccess(99, ana.user.id, true)).toThrow(
        expect.objectContaining({ code: 'SHARE_NOT_FOUND' }),
      );
    });
  });

  describe('listForUser', () => {
    it('sem acesso nenhum, a pasta não aparece', () => {
      svc.create('a', disk, 'none');
      expect(svc.listForUser(ana.user.id)).toEqual([]);
    });

    it.each([
      ['view', false],
      ['edit', true],
    ] as const)('"todos" com %s dá a toda a gente (editar=%s)', (everyone, canEdit) => {
      const f = svc.create('a', disk, everyone);
      expect(svc.listForUser(rui.user.id)).toEqual([
        { id: f.id, name: 'a', canEdit, available: true },
      ]);
    });

    it('acesso individual só vale para essa pessoa', () => {
      const f = svc.create('a', disk, 'none');
      svc.setAccess(f.id, ana.user.id, true);
      expect(svc.listForUser(ana.user.id)).toHaveLength(1);
      expect(svc.listForUser(rui.user.id)).toEqual([]);
    });

    it('o maior acesso ganha: individual editar vence todos só ver', () => {
      const f = svc.create('a', disk, 'view');
      svc.setAccess(f.id, ana.user.id, true);
      expect(svc.listForUser(ana.user.id)[0]?.canEdit).toBe(true);
      expect(svc.listForUser(rui.user.id)[0]?.canEdit).toBe(false);
    });

    it('o maior acesso ganha: todos editar vence individual só ver', () => {
      const f = svc.create('a', disk, 'edit');
      svc.setAccess(f.id, ana.user.id, false);
      expect(svc.listForUser(ana.user.id)[0]?.canEdit).toBe(true);
    });

    it('não revela o caminho do servidor', () => {
      svc.create('a', disk, 'view');
      expect(svc.listForUser(ana.user.id)[0]).not.toHaveProperty('path');
    });

    it('available passa a false quando a pasta desaparece', () => {
      const f = svc.create('a', disk, 'view');
      fs.rmSync(disk, { recursive: true });
      expect(svc.get(f.id).available).toBe(false);
      expect(svc.listForUser(ana.user.id)[0]?.available).toBe(false);
    });
  });

  describe('contextFor', () => {
    it('devolve o contexto com a pasta como raiz', () => {
      const f = svc.create('a', disk, 'view');
      expect(svc.contextFor(ana.user.id, f.id, false)).toMatchObject({
        userId: ana.user.id,
        actorId: ana.user.id,
        external: { id: f.id, base: path.resolve(disk) },
      });
    });

    it('sem acesso dá SHARE_NOT_FOUND', () => {
      const f = svc.create('a', disk, 'none');
      expect(() => svc.contextFor(ana.user.id, f.id, false)).toThrow(
        expect.objectContaining({ code: 'SHARE_NOT_FOUND' }),
      );
    });

    it('pasta inexistente dá SHARE_NOT_FOUND', () => {
      expect(() => svc.contextFor(ana.user.id, 99, false)).toThrow(
        expect.objectContaining({ code: 'SHARE_NOT_FOUND' }),
      );
    });

    it('escrever só com acesso de ver dá FORBIDDEN', () => {
      const f = svc.create('a', disk, 'view');
      expect(() => svc.contextFor(ana.user.id, f.id, true)).toThrow(
        expect.objectContaining({ code: 'FORBIDDEN' }),
      );
    });

    it('escrever com acesso de editar é permitido', () => {
      const f = svc.create('a', disk, 'edit');
      expect(svc.contextFor(ana.user.id, f.id, true).external?.id).toBe(f.id);
    });
  });

  it('baseOf devolve o caminho da pasta', () => {
    const f = svc.create('a', disk, 'none');
    expect(svc.baseOf(f.id)).toBe(path.resolve(disk));
  });
});

describe('listSubfolders', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-sub-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('lista só pastas, por ordem de nome, ignorando "." e "$"', async () => {
    for (const d of ['Zeta', 'alfa', '.git', '$RECYCLE.BIN']) fs.mkdirSync(path.join(dir, d));
    fs.writeFileSync(path.join(dir, 'ficheiro.txt'), 'x');
    expect(await listSubfolders(dir)).toEqual([
      { name: 'alfa', path: path.join(dir, 'alfa') },
      { name: 'Zeta', path: path.join(dir, 'Zeta') },
    ]);
  });

  it('caminho relativo dá STORAGE_PATH_INVALID', async () => {
    await expect(listSubfolders('relativo')).rejects.toMatchObject({
      code: 'STORAGE_PATH_INVALID',
    });
  });

  it('pasta inexistente dá FILE_NOT_FOUND', async () => {
    await expect(listSubfolders(path.join(dir, 'nada'))).rejects.toMatchObject({
      code: 'FILE_NOT_FOUND',
    });
  });
});

describe('allowanceFor', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(() => t.close());

  it('numa pasta de disco não há limite, mesmo com quota da cloud', async () => {
    t.container.quotaService.setCloudQuota(10);
    const a = await allowanceFor(t.container.quotaService, {
      space: 'shared',
      userId: 1,
      external: { id: 1, base: '/x' },
    });
    expect(a).toEqual({ bytes: Infinity, limitedBy: null });
  });

  it('fora de pastas de discos aplica a quota da cloud', async () => {
    t.container.quotaService.setCloudQuota(10);
    const a = await allowanceFor(t.container.quotaService, { space: 'shared', userId: 1 });
    expect(a.bytes).toBeLessThanOrEqual(10);
    expect(a.limitedBy).toBe('cloud');
  });
});

describe('StorageLayout.baseOf', () => {
  let t: TestContext;
  let outside: string;
  beforeEach(async () => {
    t = await createTestApp();
    outside = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-base-'));
  });
  afterEach(async () => {
    await t.close();
    fs.rmSync(outside, { recursive: true, force: true });
  });

  it('sem pasta externa devolve a raiz do espaço', async () => {
    expect(await t.container.layout.baseOf({ space: 'shared', userId: 1 })).toBe(
      t.container.layout.sharedDir,
    );
  });

  it('com pasta externa devolve essa pasta', async () => {
    expect(
      await t.container.layout.baseOf({ space: 'shared', userId: 1, external: { base: outside } }),
    ).toBe(outside);
  });

  it('pasta externa que desapareceu dá EXTERNAL_UNAVAILABLE', async () => {
    await expect(
      t.container.layout.baseOf({
        space: 'shared',
        userId: 1,
        external: { base: path.join(outside, 'nada') },
      }),
    ).rejects.toMatchObject({ code: 'EXTERNAL_UNAVAILABLE' });
  });

  it('rootOf usa a pasta externa como raiz', async () => {
    fs.mkdirSync(path.join(outside, 'sub'));
    expect(
      await t.container.layout.rootOf({
        space: 'shared',
        userId: 1,
        root: 'sub',
        external: { base: outside },
      }),
    ).toBe(path.join(outside, 'sub'));
  });
});
