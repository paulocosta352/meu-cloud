import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { AppError } from '../../src/errors/app-error.ts';
import {
  resolveInside,
  sanitizeName,
  toRelative,
  uniqueName,
} from '../../src/storage/safe-path.ts';

function expectAppError(fn: () => unknown, code: string): void {
  try {
    fn();
  } catch (err) {
    expect(err).toBeInstanceOf(AppError);
    expect((err as AppError).code).toBe(code);
    return;
  }
  throw new Error(`Era esperado o erro ${code}`);
}

describe('resolveInside', () => {
  const base = path.resolve('/srv/storage/users/1');

  it('resolve caminhos relativos dentro da base', () => {
    expect(resolveInside(base, 'fotos/2024')).toBe(path.join(base, 'fotos', '2024'));
    expect(resolveInside(base, '')).toBe(base);
    expect(resolveInside(base, 'a/../b')).toBe(path.join(base, 'b'));
  });

  it('trata caminhos absolutos como relativos à base', () => {
    expect(resolveInside(base, '/fotos')).toBe(path.join(base, 'fotos'));
  });

  it.each(['..', '../2', '../../etc/passwd', 'fotos/../../2', '..\\2'])(
    'bloqueia a tentativa de fuga "%s"',
    (attempt) => {
      // Em Linux "\" é um caractere normal, por isso "..\\2" fica legitimamente lá dentro.
      if (attempt.includes('\\') && path.sep === '/') return;
      expectAppError(() => resolveInside(base, attempt), 'INVALID_PATH');
    },
  );

  it('bloqueia bytes nulos', () => {
    expectAppError(() => resolveInside(base, 'a\0b'), 'INVALID_PATH');
  });
});

describe('toRelative', () => {
  it('devolve o caminho com "/" em qualquer sistema', () => {
    const base = path.resolve('/srv/x');
    expect(toRelative(base, path.join(base, 'a', 'b.txt'))).toBe('a/b.txt');
  });
});

describe('sanitizeName', () => {
  it('mantém nomes normais, incluindo acentos e espaços', () => {
    expect(sanitizeName('Férias de verão 2024.jpg')).toBe('Férias de verão 2024.jpg');
  });

  it('remove pastas do nome', () => {
    expect(sanitizeName('C:\\Users\\x\\foto.jpg')).toBe('foto.jpg');
    expect(sanitizeName('../../foto.jpg')).toBe('foto.jpg');
  });

  it('troca caracteres proibidos por "_"', () => {
    expect(sanitizeName('a<b>c:d"e|f?g*h.txt')).toBe('a_b_c_d_e_f_g_h.txt');
  });

  it('remove pontos e espaços no fim (inválidos no Windows)', () => {
    expect(sanitizeName('nome. . ')).toBe('nome');
  });

  it.each(['', '   ', '.', '..', 'CON', 'nul.txt', 'com1'])('rejeita "%s"', (name) => {
    expectAppError(() => sanitizeName(name), 'INVALID_NAME');
  });

  it('rejeita nomes com mais de 255 bytes', () => {
    expectAppError(() => sanitizeName('a'.repeat(256)), 'INVALID_NAME');
  });
});

describe('uniqueName', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'unique-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('devolve o próprio nome se estiver livre', () => {
    expect(uniqueName(dir, 'foto.jpg')).toBe('foto.jpg');
  });

  it('acrescenta (1), (2)... se já existir', () => {
    fs.writeFileSync(path.join(dir, 'foto.jpg'), '');
    expect(uniqueName(dir, 'foto.jpg')).toBe('foto (1).jpg');
    fs.writeFileSync(path.join(dir, 'foto (1).jpg'), '');
    expect(uniqueName(dir, 'foto.jpg')).toBe('foto (2).jpg');
  });
});

describe('resolveInside (atalhos / symlinks)', () => {
  let root: string;
  let outside: string;
  beforeEach(() => {
    root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'inside-root-')));
    outside = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'inside-out-')));
  });
  afterEach(() => {
    fs.rmSync(root, { recursive: true, force: true });
    fs.rmSync(outside, { recursive: true, force: true });
  });

  // 'junction' só conta em Windows (não pede privilégios); nos outros sistemas é ignorado.
  const link = (target: string, at: string): void => fs.symlinkSync(target, at, 'junction');

  it('rejeita um atalho para uma pasta fora da raiz', () => {
    link(outside, path.join(root, 'fuga'));
    expectAppError(() => resolveInside(root, 'fuga'), 'INVALID_PATH');
  });

  it('rejeita criar um ficheiro novo por baixo de um atalho que sai da raiz', () => {
    link(outside, path.join(root, 'fuga'));
    expectAppError(() => resolveInside(root, 'fuga/novo.txt'), 'INVALID_PATH');
  });

  it('rejeita um atalho partido (destino ainda não existe), que escreveria fora', () => {
    link(path.join(outside, 'ainda-nao-existe'), path.join(root, 'partido'));
    expectAppError(() => resolveInside(root, 'partido'), 'INVALID_PATH');
    expectAppError(() => resolveInside(root, 'partido/novo.txt'), 'INVALID_PATH');
    expect(fs.existsSync(path.join(outside, 'ainda-nao-existe'))).toBe(false);
  });

  it('aceita um atalho que aponta para outra pasta dentro da raiz', () => {
    fs.mkdirSync(path.join(root, 'real'));
    link(path.join(root, 'real'), path.join(root, 'atalho'));
    expect(resolveInside(root, 'atalho')).toBe(path.join(root, 'atalho'));
  });

  it('aceita um caminho que ainda não existe dentro da raiz', () => {
    expect(resolveInside(root, 'a/b/novo.txt')).toBe(path.join(root, 'a', 'b', 'novo.txt'));
  });
});
