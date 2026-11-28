import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { generateSetupCode, SetupService } from '../../src/modules/setup/setup.service.ts';
import { MARKER_FILENAME } from '../../src/storage/storage-layout.ts';
import {
  createSetupEnv,
  seedExistingCloud,
  SETUP_CODE,
  type SetupEnv,
} from '../helpers/setup-env.ts';

describe('generateSetupCode', () => {
  it('tem o formato XXXX-XXXX sem caracteres ambíguos (0, O, 1, I, L)', () => {
    for (let i = 0; i < 200; i++) {
      expect(generateSetupCode()).toMatch(/^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$/);
    }
  });

  it('gera códigos diferentes', () => {
    const codes = new Set(Array.from({ length: 20 }, generateSetupCode));
    expect(codes.size).toBeGreaterThan(1);
  });
});

describe('SetupService', () => {
  let env: SetupEnv;
  beforeEach(() => {
    env = createSetupEnv();
  });
  afterEach(() => env.close());

  describe('checkCode', () => {
    it('aceita o código certo', () => {
      expect(() => env.setup.checkCode(SETUP_CODE)).not.toThrow();
    });

    it('aceita minúsculas e sem traço', () => {
      expect(() => env.setup.checkCode('abcd2345')).not.toThrow();
      expect(() => env.setup.checkCode(' abcd 2345 ')).not.toThrow();
    });

    it.each(['ZZZZ-9999', 'ABCD-234', 'ABCD-23456', '', undefined])('recusa %j', (code) => {
      expect(() => env.setup.checkCode(code)).toThrowError(
        expect.objectContaining({ code: 'SETUP_CODE_INVALID' }),
      );
    });

    it('gera um código próprio quando não é indicado', () => {
      const s = new SetupService({
        env: env.env,
        settings: env.settings,
        saved: {},
        createContainer: () => {
          throw new Error('não devia ser chamado');
        },
      });
      expect(s.code).toMatch(/^[A-Z2-9]{4}-[A-Z2-9]{4}$/);
    });
  });

  describe('estado inicial', () => {
    it('precisa de armazenamento e de administrador', () => {
      expect(env.setup.needsStorage).toBe(true);
      expect(env.setup.needsAdmin).toBe(true);
      expect(env.setup.done).toBe(false);
    });
  });

  describe('chooseStorage', () => {
    it('recusa caminhos relativos', async () => {
      await expect(env.setup.chooseStorage('pasta/relativa')).rejects.toMatchObject({
        code: 'STORAGE_PATH_INVALID',
      });
      expect(env.setup.needsStorage).toBe(true);
    });

    it('recusa uma pasta com outros ficheiros e não lhe mexe', async () => {
      const dir = env.newDir('ocupada');
      fs.mkdirSync(dir);
      fs.writeFileSync(path.join(dir, 'fotos.jpg'), 'x');
      await expect(env.setup.chooseStorage(dir)).rejects.toMatchObject({
        code: 'STORAGE_PATH_INVALID',
      });
      expect(fs.readdirSync(dir)).toEqual(['fotos.jpg']);
      expect(env.settings.read().storageDir).toBeUndefined();
    });

    it('pasta nova: cria o marcador, grava settings.json e abre o armazenamento', async () => {
      const dir = env.newDir('nova');
      const result = await env.setup.chooseStorage(dir);
      expect(result).toEqual({ path: path.resolve(dir), existing: false });
      expect(fs.existsSync(path.join(dir, MARKER_FILENAME))).toBe(true);
      expect(env.settings.read().storageDir).toBe(path.resolve(dir));
      expect(env.setup.needsStorage).toBe(false);
      expect(env.setup.needsAdmin).toBe(true);
      expect(env.setup.container).toBeDefined();
    });

    it('pasta existente mas vazia é aceite', async () => {
      const dir = env.newDir('vazia');
      fs.mkdirSync(dir);
      await expect(env.setup.chooseStorage(dir)).resolves.toMatchObject({ existing: false });
    });

    it('pasta com marcador: existing true e reutiliza as contas', async () => {
      const dir = env.newDir('antiga');
      await seedExistingCloud(dir);
      const result = await env.setup.chooseStorage(dir);
      expect(result.existing).toBe(true);
      expect(env.setup.needsAdmin).toBe(false);
      expect(env.setup.done).toBe(true);
    });

    it('segunda vez devolve SETUP_DONE', async () => {
      await env.setup.chooseStorage(env.newDir('a'));
      await expect(env.setup.chooseStorage(env.newDir('b'))).rejects.toMatchObject({
        code: 'SETUP_DONE',
      });
    });

    it('a escolha ganha a um STORAGE_DIR do ambiente', async () => {
      const other = env.newDir('do-env');
      env.env.STORAGE_DIR = other;
      const dir = env.newDir('escolhida');
      await env.setup.chooseStorage(dir);
      expect(env.setup.container?.config.storageDir).toBe(path.resolve(dir));
    });

    it('a pasta escolhida no assistente não fica marcada como vinda do ambiente', async () => {
      env.env.STORAGE_DIR = env.newDir('do-env');
      await env.setup.chooseStorage(env.newDir('escolhida'));
      expect(env.setup.container?.config.storageFromEnv).toBe(false);
    });
  });

  describe('createAdmin', () => {
    it('sem armazenamento escolhido devolve SETUP_DONE', async () => {
      await expect(env.setup.createAdmin('ana', 'password-de-teste')).rejects.toMatchObject({
        code: 'SETUP_DONE',
      });
    });

    it('cria um administrador sem email', async () => {
      await env.setup.chooseStorage(env.newDir());
      const user = await env.setup.createAdmin('ana', 'password-de-teste');
      expect(user.role).toBe('admin');
      expect(user.username).toBe('ana');
      expect(env.setup.done).toBe(true);
    });

    it('cria um administrador com email', async () => {
      await env.setup.chooseStorage(env.newDir());
      const user = await env.setup.createAdmin('ana', 'password-de-teste', 'ana@exemplo.pt');
      expect(user.email).toBe('ana@exemplo.pt');
    });

    it('email só com espaços é ignorado', async () => {
      await env.setup.chooseStorage(env.newDir());
      const user = await env.setup.createAdmin('ana', 'password-de-teste', '   ');
      expect(user.email ?? null).toBeNull();
    });

    it('segunda vez devolve SETUP_DONE', async () => {
      await env.setup.chooseStorage(env.newDir());
      await env.setup.createAdmin('ana', 'password-de-teste');
      await expect(env.setup.createAdmin('rui', 'password-de-teste')).rejects.toMatchObject({
        code: 'SETUP_DONE',
      });
    });
  });
});
