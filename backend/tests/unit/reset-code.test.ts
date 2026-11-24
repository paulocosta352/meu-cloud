import { describe, expect, it } from 'vitest';
import { generateResetCode, hashResetCode, sameHash } from '../../src/lib/reset-code.ts';

describe('generateResetCode', () => {
  it('gera sempre 6 dígitos (com zeros à esquerda)', () => {
    for (let i = 0; i < 200; i++) {
      expect(generateResetCode()).toMatch(/^\d{6}$/);
    }
  });

  it('gera códigos diferentes entre chamadas', () => {
    const codes = new Set(Array.from({ length: 50 }, () => generateResetCode()));
    expect(codes.size).toBeGreaterThan(1);
  });
});

describe('hashResetCode', () => {
  it('devolve um hash hexadecimal que não contém o código', () => {
    const hash = hashResetCode('123456');
    expect(hash).toMatch(/^[0-9a-f]{64}$/);
    expect(hash).not.toContain('123456');
  });

  it('ignora espaços e hífens escritos pelo utilizador', () => {
    expect(hashResetCode(' 123-456 ')).toBe(hashResetCode('123456'));
  });

  it('códigos diferentes dão hashes diferentes', () => {
    expect(hashResetCode('123456')).not.toBe(hashResetCode('123457'));
  });
});

describe('sameHash', () => {
  it('é verdadeiro para hashes iguais', () => {
    expect(sameHash(hashResetCode('000001'), hashResetCode('000001'))).toBe(true);
  });

  it('é falso para hashes diferentes do mesmo tamanho', () => {
    expect(sameHash(hashResetCode('000001'), hashResetCode('000002'))).toBe(false);
  });

  it('é falso (sem lançar erro) para tamanhos diferentes', () => {
    expect(sameHash('abc', 'abcd')).toBe(false);
  });
});
