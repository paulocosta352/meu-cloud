import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { SettingsFile } from '../../src/config/settings-file.ts';

let dir: string;
beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-settings-'));
});
afterEach(() => {
  fs.rmSync(dir, { recursive: true, force: true });
});

describe('SettingsFile', () => {
  it('read devolve {} quando o ficheiro não existe', () => {
    expect(new SettingsFile(path.join(dir, 'nao-existe')).read()).toEqual({});
  });

  it('read devolve {} quando o JSON é inválido', () => {
    fs.writeFileSync(path.join(dir, 'settings.json'), '{isto não é json');
    expect(new SettingsFile(dir).read()).toEqual({});
  });

  it('read devolve {} quando o JSON é null', () => {
    fs.writeFileSync(path.join(dir, 'settings.json'), 'null');
    expect(new SettingsFile(dir).read()).toEqual({});
  });

  it('save cria a pasta e grava as definições', () => {
    const settings = new SettingsFile(path.join(dir, 'a', 'b'));
    settings.save({ storageDir: '/dados' });
    expect(settings.read()).toEqual({ storageDir: '/dados' });
  });

  it('save junta com o que já lá estava', () => {
    const settings = new SettingsFile(dir);
    settings.save({ storageDir: '/dados' });
    const result = settings.save({ jwtSecret: 'x'.repeat(40) });
    expect(result).toEqual({ storageDir: '/dados', jwtSecret: 'x'.repeat(40) });
    expect(settings.read()).toEqual(result);
  });

  it('save substitui um valor existente', () => {
    const settings = new SettingsFile(dir);
    settings.save({ storageDir: '/a' });
    settings.save({ storageDir: '/b' });
    expect(settings.read().storageDir).toBe('/b');
  });

  it('save é atómico: não deixa o ficheiro temporário para trás', () => {
    new SettingsFile(dir).save({ storageDir: '/dados' });
    expect(fs.readdirSync(dir)).toEqual(['settings.json']);
  });

  describe('ensureJwtSecret', () => {
    it('gera um segredo com pelo menos 32 caracteres e guarda-o', () => {
      const settings = new SettingsFile(dir);
      const secret = settings.ensureJwtSecret();
      expect(secret.length).toBeGreaterThanOrEqual(32);
      expect(settings.read().jwtSecret).toBe(secret);
    });

    it('reutiliza o segredo guardado', () => {
      const first = new SettingsFile(dir).ensureJwtSecret();
      expect(new SettingsFile(dir).ensureJwtSecret()).toBe(first);
    });

    it('substitui um segredo guardado demasiado curto', () => {
      const settings = new SettingsFile(dir);
      settings.save({ jwtSecret: 'curto' });
      const secret = settings.ensureJwtSecret();
      expect(secret).not.toBe('curto');
      expect(secret.length).toBeGreaterThanOrEqual(32);
    });

    it('mantém as outras definições ao gerar o segredo', () => {
      const settings = new SettingsFile(dir);
      settings.save({ storageDir: '/dados' });
      settings.ensureJwtSecret();
      expect(settings.read().storageDir).toBe('/dados');
    });
  });
});
