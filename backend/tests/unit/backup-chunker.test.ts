import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import {
  AVG_CHUNK,
  chunksOf,
  cutPoint,
  gearTable,
  MAX_CHUNK,
  MIN_CHUNK,
} from '../../src/modules/backup/backup.chunker.ts';

const gear = gearTable(Buffer.alloc(32, 7));

/** Pseudo-random but deterministic bytes (the test doesn't change between runs). */
function noise(size: number, seed: number): Buffer {
  const out = Buffer.alloc(size);
  let block = 0;
  for (let off = 0; off < size; off += 32) {
    crypto.createHash('sha256').update(`${seed}:${block++}`).digest().copy(out, off);
  }
  return out;
}

let dir: string;
beforeAll(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'chunker-'));
});
afterAll(() => fs.rmSync(dir, { recursive: true, force: true }));

async function chunk(data: Buffer): Promise<Buffer[]> {
  const file = path.join(dir, `f-${crypto.randomUUID()}`);
  await fsp.writeFile(file, data);
  const handle = await fsp.open(file, 'r');
  try {
    const out: Buffer[] = [];
    for await (const c of chunksOf(handle, gear)) out.push(c);
    return out;
  } finally {
    await handle.close();
  }
}

const hash = (b: Buffer) => crypto.createHash('sha256').update(b).digest('hex');

describe('gearTable', () => {
  it('é a mesma para a mesma chave e outra para outra chave', () => {
    expect(gearTable(Buffer.alloc(32, 7))).toEqual(gear);
    expect(gearTable(Buffer.alloc(32, 8))).not.toEqual(gear);
  });
});

describe('cutPoint', { timeout: 60_000 }, () => {
  it('nunca corta antes do mínimo nem depois do máximo', () => {
    const data = noise(MAX_CHUNK + 10, 1);
    const cut = cutPoint(gear, data, 0, data.length);
    expect(cut).toBeGreaterThan(MIN_CHUNK);
    expect(cut).toBeLessThanOrEqual(MAX_CHUNK);
  });

  it('o resto do ficheiro, se for pequeno, é um bloco só', () => {
    expect(cutPoint(gear, Buffer.alloc(10), 0, 10)).toBe(10);
  });
});

// Files of tens of MB: with CI coverage (which instruments the byte-by-byte loop) they easily
// exceed the default 5 s.
describe('chunksOf', { timeout: 120_000 }, () => {
  it('ficheiro vazio não tem blocos', async () => {
    expect(await chunk(Buffer.alloc(0))).toHaveLength(0);
  });

  it('juntar os blocos devolve o ficheiro, e os tamanhos ficam entre o mínimo e o máximo', async () => {
    const data = noise(40 * 1024 * 1024, 2);
    const chunks = await chunk(data);
    expect(Buffer.concat(chunks).equals(data)).toBe(true);
    for (const c of chunks.slice(0, -1)) {
      expect(c.length).toBeGreaterThan(MIN_CHUNK);
      expect(c.length).toBeLessThanOrEqual(MAX_CHUNK);
    }
    // Average close to ~4 MB (with slack: there are few chunks).
    const avg = data.length / chunks.length;
    expect(avg).toBeGreaterThan(AVG_CHUNK / 2);
    expect(avg).toBeLessThan(AVG_CHUNK * 2);
  });

  it('inserir bytes no início só muda os primeiros blocos (o resto volta a ser igual)', async () => {
    const data = noise(40 * 1024 * 1024, 3);
    const before = (await chunk(data)).map(hash);
    const after = (await chunk(Buffer.concat([Buffer.from('cabeçalho novo'), data]))).map(hash);
    const same = after.filter((h) => before.includes(h)).length;
    // With fixed-size chunks it would be 0: everything would shift.
    expect(same).toBeGreaterThanOrEqual(before.length - 2);
  });

  it('a mesma chave dá sempre os mesmos cortes', async () => {
    const data = noise(20 * 1024 * 1024, 4);
    expect((await chunk(data)).map(hash)).toEqual((await chunk(data)).map(hash));
  });
});
