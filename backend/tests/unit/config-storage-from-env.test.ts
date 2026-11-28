import { describe, expect, it } from 'vitest';
import { loadConfig } from '../../src/config/config.ts';

const secret = 'y'.repeat(40);

describe('loadConfig: storageFromEnv', () => {
  it('é true quando STORAGE_DIR vem do ambiente', () => {
    const c = loadConfig({ STORAGE_DIR: '/env/cloud', JWT_SECRET: secret });
    expect(c.storageFromEnv).toBe(true);
  });

  it('é false quando a pasta vem só do settings.json', () => {
    const c = loadConfig({ JWT_SECRET: secret }, { storageDir: '/dados' });
    expect(c.storageFromEnv).toBe(false);
    expect(c.storageDir).toContain('dados');
  });

  it('é false quando STORAGE_DIR só tem espaços', () => {
    const c = loadConfig({ STORAGE_DIR: '   ' }, { storageDir: '/dados', jwtSecret: secret });
    expect(c.storageFromEnv).toBe(false);
  });
});
