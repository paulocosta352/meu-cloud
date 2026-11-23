import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { ConfigError, loadConfig } from '../../src/config/config.ts';

const minimal = {
  STORAGE_DIR: './storage',
  JWT_SECRET: 'x'.repeat(32),
};

describe('loadConfig', () => {
  it('aplica valores por defeito', () => {
    const config = loadConfig(minimal);
    expect(config.port).toBe(3000);
    expect(config.host).toBe('0.0.0.0');
    expect(config.storageDir).toBe(path.resolve('./storage'));
    expect(config.databaseFile).toBe(path.resolve('./storage/system/meu-cloud.db'));
    expect(config.maxFileSizeBytes).toBe(10240 * 1024 * 1024);
    expect(config.requireStorageMarker).toBe(true);
    expect(config.bcryptRounds).toBe(12);
    expect(config.logFile).toBeUndefined();
  });

  it('lê os valores definidos', () => {
    const config = loadConfig({
      ...minimal,
      PORT: '8080',
      MAX_FILE_SIZE_MB: '2',
      REQUIRE_STORAGE_MARKER: 'false',
      DATABASE_FILE: './outra.db',
    });
    expect(config.port).toBe(8080);
    expect(config.maxFileSizeBytes).toBe(2 * 1024 * 1024);
    expect(config.requireStorageMarker).toBe(false);
    expect(config.databaseFile).toBe(path.resolve('./outra.db'));
  });

  it.each([
    [{ JWT_SECRET: 'x'.repeat(32) }, /STORAGE_DIR/],
    [{ STORAGE_DIR: './s' }, /JWT_SECRET/],
    [{ ...minimal, JWT_SECRET: 'curto' }, /32 caracteres/],
    [{ ...minimal, PORT: 'abc' }, /PORT/],
    [{ ...minimal, REQUIRE_STORAGE_MARKER: 'talvez' }, /REQUIRE_STORAGE_MARKER/],
    [{ ...minimal, LOG_LEVEL: 'verbose' }, /LOG_LEVEL/],
  ])('rejeita configuração inválida (%#)', (env, message) => {
    expect(() => loadConfig(env)).toThrow(ConfigError);
    expect(() => loadConfig(env)).toThrow(message);
  });
});
