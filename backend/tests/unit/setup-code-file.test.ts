import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { writeSetupCode } from '../../src/modules/setup/setup-code-file.ts';

const isWindows = process.platform === 'win32';

describe('writeSetupCode', () => {
  let tmp: string;

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-setupcode-'));
  });

  afterEach(() => {
    fs.rmSync(tmp, { recursive: true, force: true });
  });

  it('cria setup-code.txt e devolve o caminho', () => {
    const file = writeSetupCode(tmp, 'ABCD-1234', 3000);
    expect(file).toBe(path.join(tmp, 'setup-code.txt'));
    expect(fs.existsSync(file)).toBe(true);
  });

  it('1.ª linha é o código e 2.ª o endereço com a porta', () => {
    const file = writeSetupCode(tmp, 'ABCD-1234', 8080);
    expect(fs.readFileSync(file, 'utf8')).toBe('ABCD-1234\nhttp://localhost:8080\n');
  });

  it('cria a pasta (e as pastas pai) se não existir', () => {
    const dir = path.join(tmp, 'a', 'b', 'config');
    const file = writeSetupCode(dir, 'X', 3000);
    expect(fs.existsSync(file)).toBe(true);
  });

  it('substitui o conteúdo de um ficheiro já existente', () => {
    writeSetupCode(tmp, 'ANTIGO', 3000);
    const file = writeSetupCode(tmp, 'NOVO', 3001);
    expect(fs.readFileSync(file, 'utf8')).toBe('NOVO\nhttp://localhost:3001\n');
  });

  it.skipIf(isWindows)('o ficheiro só é legível pelo dono (0600)', () => {
    const file = writeSetupCode(tmp, 'ABCD', 3000);
    expect(fs.statSync(file).mode & 0o777).toBe(0o600);
  });

  it.skipIf(isWindows)(
    'restringe as permissões de um ficheiro já existente e aberto demais',
    () => {
      const file = path.join(tmp, 'setup-code.txt');
      fs.writeFileSync(file, 'velho', { mode: 0o644 });
      fs.chmodSync(file, 0o644);
      writeSetupCode(tmp, 'ABCD', 3000);
      expect(fs.statSync(file).mode & 0o777).toBe(0o600);
    },
  );

  it('falha se o destino da pasta for um ficheiro', () => {
    const notDir = path.join(tmp, 'ficheiro');
    fs.writeFileSync(notDir, 'x');
    expect(() => writeSetupCode(notDir, 'ABCD', 3000)).toThrow();
  });
});
