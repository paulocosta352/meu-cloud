import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';

// @ts-expect-error — módulo .mjs sem tipos
import { precompressWeb } from '../../../packaging/precompress.mjs';

describe('precompressWeb (packaging/precompress.mjs)', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-web-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  const big = Buffer.from('conteudo repetido da app web\n'.repeat(200));
  const put = (rel: string, data: Buffer | string) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, data);
    return full;
  };

  it('cria .gz e .br ao lado de um asset grande, e descomprimem para o original', () => {
    const file = put('main.dart.js', big);
    precompressWeb(dir);
    expect(zlib.gunzipSync(fs.readFileSync(`${file}.gz`)).equals(big)).toBe(true);
    expect(zlib.brotliDecompressSync(fs.readFileSync(`${file}.br`)).equals(big)).toBe(true);
    expect(fs.statSync(`${file}.br`).size).toBeLessThan(big.length);
  });

  it('não altera o ficheiro original', () => {
    const file = put('index.html', big);
    precompressWeb(dir);
    expect(fs.readFileSync(file).equals(big)).toBe(true);
  });

  it('percorre subpastas', () => {
    const file = put('canvaskit/canvaskit.wasm', big);
    precompressWeb(dir);
    expect(fs.existsSync(`${file}.gz`)).toBe(true);
    expect(fs.existsSync(`${file}.br`)).toBe(true);
  });

  it('ignora ficheiros com menos de 1 KB', () => {
    const file = put('pequeno.js', 'x'.repeat(1023));
    precompressWeb(dir);
    expect(fs.existsSync(`${file}.gz`)).toBe(false);
    expect(fs.existsSync(`${file}.br`)).toBe(false);
  });

  it('comprime ficheiros com exatamente 1 KB', () => {
    const file = put('limite.js', 'x'.repeat(1024));
    precompressWeb(dir);
    expect(fs.existsSync(`${file}.gz`)).toBe(true);
  });

  it('ignora tipos que já vêm comprimidos (png, ico)', () => {
    const png = put('icons/icon.png', big);
    const ico = put('favicon.ico', big);
    precompressWeb(dir);
    for (const f of [png, ico]) {
      expect(fs.existsSync(`${f}.gz`)).toBe(false);
      expect(fs.existsSync(`${f}.br`)).toBe(false);
    }
  });

  it('numa pasta vazia não faz nada', () => {
    precompressWeb(dir);
    expect(fs.readdirSync(dir)).toEqual([]);
  });
});
