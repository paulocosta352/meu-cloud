import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  ConfigError,
  configDirOf,
  loadConfig,
  serverBasics,
  StorageNotConfiguredError,
} from '../../src/config/config.ts';

const secret = 'x'.repeat(32);

describe('loadConfig com definições guardadas', () => {
  it('usa storageDir e jwtSecret das definições quando não há env', () => {
    const config = loadConfig({}, { storageDir: '/dados/cloud', jwtSecret: secret });
    expect(config.storageDir).toBe(path.resolve('/dados/cloud'));
    expect(config.jwtSecret).toBe(secret);
  });

  it('as variáveis de ambiente ganham às definições guardadas', () => {
    const config = loadConfig(
      { STORAGE_DIR: '/env/cloud', JWT_SECRET: 'y'.repeat(40) },
      { storageDir: '/dados/cloud', jwtSecret: secret },
    );
    expect(config.storageDir).toBe(path.resolve('/env/cloud'));
    expect(config.jwtSecret).toBe('y'.repeat(40));
  });

  it('STORAGE_DIR só com espaços cai para o valor guardado', () => {
    const config = loadConfig({ STORAGE_DIR: '  ' }, { storageDir: '/dados', jwtSecret: secret });
    expect(config.storageDir).toBe(path.resolve('/dados'));
  });

  it('falta de armazenamento lança StorageNotConfiguredError (que é um ConfigError)', () => {
    const fn = () => loadConfig({ JWT_SECRET: secret }, {});
    expect(fn).toThrow(StorageNotConfiguredError);
    expect(fn).toThrow(ConfigError);
    expect(fn).toThrow(/STORAGE_DIR/);
  });

  it('falta de segredo lança ConfigError simples, não StorageNotConfiguredError', () => {
    let error: unknown;
    try {
      loadConfig({}, { storageDir: '/dados' });
    } catch (err) {
      error = err;
    }
    expect(error).toBeInstanceOf(ConfigError);
    expect(error).not.toBeInstanceOf(StorageNotConfiguredError);
  });

  it('segredo guardado demasiado curto é recusado', () => {
    expect(() => loadConfig({}, { storageDir: '/dados', jwtSecret: 'curto' })).toThrow(
      /32 caracteres/,
    );
  });

  it('configDir vem de CONFIG_DIR', () => {
    const config = loadConfig({ CONFIG_DIR: './cfg' }, { storageDir: '/d', jwtSecret: secret });
    expect(config.configDir).toBe(path.resolve('./cfg'));
  });
});

describe('configDirOf', () => {
  it('por defeito é ./config', () => {
    expect(configDirOf({})).toBe(path.resolve('config'));
  });

  it('usa CONFIG_DIR, ignorando espaços', () => {
    expect(configDirOf({ CONFIG_DIR: ' ./minhas ' })).toBe(path.resolve('./minhas'));
  });

  it('CONFIG_DIR vazio usa o defeito', () => {
    expect(configDirOf({ CONFIG_DIR: '  ' })).toBe(path.resolve('config'));
  });
});

describe('serverBasics', () => {
  it('devolve os valores por defeito', () => {
    expect(serverBasics({})).toEqual({
      port: 3000,
      host: '0.0.0.0',
      webDir: path.resolve('../frontend/build/web'),
      logLevel: 'info',
    });
  });

  it('lê PORT, HOST, WEB_DIR e LOG_LEVEL', () => {
    expect(
      serverBasics({ PORT: '8080', HOST: '127.0.0.1', WEB_DIR: './site', LOG_LEVEL: 'debug' }),
    ).toEqual({
      port: 8080,
      host: '127.0.0.1',
      webDir: path.resolve('./site'),
      logLevel: 'debug',
    });
  });

  it('PORT inválida lança ConfigError', () => {
    expect(() => serverBasics({ PORT: 'abc' })).toThrow(ConfigError);
  });
});
