import { describe, expect, it } from 'vitest';
import { parseRange } from '../../src/storage/http-range.ts';

describe('parseRange', () => {
  const size = 1000;

  it('sem cabeçalho -> ficheiro inteiro', () => {
    expect(parseRange(undefined, size)).toBeNull();
  });

  it('intervalo completo', () => {
    expect(parseRange('bytes=0-99', size)).toEqual({ start: 0, end: 99 });
  });

  it('intervalo aberto ("a partir de")', () => {
    expect(parseRange('bytes=900-', size)).toEqual({ start: 900, end: 999 });
  });

  it('sufixo ("os últimos N bytes")', () => {
    expect(parseRange('bytes=-100', size)).toEqual({ start: 900, end: 999 });
    expect(parseRange('bytes=-5000', size)).toEqual({ start: 0, end: 999 });
  });

  it('corta o fim ao tamanho do ficheiro', () => {
    expect(parseRange('bytes=500-5000', size)).toEqual({ start: 500, end: 999 });
  });

  it('início para lá do fim -> 416', () => {
    expect(parseRange('bytes=1000-', size)).toBe('unsatisfiable');
    expect(parseRange('bytes=-0', size)).toBe('unsatisfiable');
    expect(parseRange('bytes=0-', 0)).toBe('unsatisfiable');
  });

  it.each(['bytes=', 'bytes=-', 'items=0-1', 'bytes=0-1,5-6', 'bytes=50-10', 'lixo'])(
    'ignora o formato não suportado "%s"',
    (header) => {
      expect(parseRange(header, size)).toBeNull();
    },
  );
});
