import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { directoryUsage } from '../../src/storage/directory-usage.ts';

describe('directoryUsage', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-usage-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('pasta vazia: 0 bytes, 0 ficheiros', async () => {
    expect(await directoryUsage(dir)).toEqual({ bytes: 0, files: 0 });
  });

  it('pasta inexistente conta como vazia', async () => {
    expect(await directoryUsage(path.join(dir, 'nao-existe'))).toEqual({ bytes: 0, files: 0 });
  });

  it('soma ficheiros em subpastas', async () => {
    fs.writeFileSync(path.join(dir, 'a.txt'), '12345');
    fs.mkdirSync(path.join(dir, 'sub', 'mais'), { recursive: true });
    fs.writeFileSync(path.join(dir, 'sub', 'b.txt'), '123');
    fs.writeFileSync(path.join(dir, 'sub', 'mais', 'c.txt'), '12');
    expect(await directoryUsage(dir)).toEqual({ bytes: 10, files: 3 });
  });
});
