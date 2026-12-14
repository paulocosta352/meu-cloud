import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { MAX_CHUNK, MIN_CHUNK } from '../../src/modules/backup/backup.chunker.ts';
import { BackupRepo, backupFile, restoreFile } from '../../src/modules/backup/backup.engine.ts';
import type { BackupTarget } from '../../src/modules/backup/backup.targets.ts';

const KDF = { N: 1024, r: 8, p: 1 };
const PASSWORD = 'password-do-backup';
/** Tamanho dos blocos fixos dos backups antigos. */
const OLD_BLOCK = 4 * 1024 * 1024;

class MemoryTarget implements BackupTarget {
  readonly objects = new Map<string, Buffer>();
  async put(name: string, data: Buffer) {
    this.objects.set(name, Buffer.from(data));
  }
  async get(name: string) {
    return this.objects.get(name) ?? null;
  }
  async list(prefix: string) {
    return [...this.objects.keys()].filter((n) => n.startsWith(prefix)).sort();
  }
  async remove(name: string) {
    this.objects.delete(name);
  }
  async close() {}
}

/** Bytes pseudoaleatórios mas sempre iguais. */
function noise(size: number, seed: number): Buffer {
  const out = Buffer.alloc(size);
  let block = 0;
  for (let off = 0; off < size; off += 32) {
    crypto.createHash('sha256').update(`${seed}:${block++}`).digest().copy(out, off);
  }
  return out;
}

describe(
  'backup: blocos fixos (antigo) e FastCDC (novo) no mesmo repositório',
  { timeout: 60_000 },
  () => {
    let dir: string;
    let target: MemoryTarget;
    let repo: BackupRepo;

    beforeEach(async () => {
      dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-cdc-'));
      target = new MemoryTarget();
      repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
      await repo.loadKnown();
    });
    afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

    /** Reproduz o que os backups antigos faziam: blocos fixos de 4 MB. */
    async function backupFixed(content: Buffer): Promise<string[]> {
      const ids: string[] = [];
      for (let off = 0; off < content.length; off += OLD_BLOCK) {
        ids.push((await repo.putChunk(content.subarray(off, off + OLD_BLOCK))).id);
      }
      return ids;
    }

    async function backupNew(content: Buffer): Promise<string[]> {
      const from = path.join(dir, `origem-${crypto.randomUUID()}.bin`);
      fs.writeFileSync(from, content);
      return backupFile(repo, from, () => undefined);
    }

    async function restore(ids: string[], size: number): Promise<Buffer> {
      const to = path.join(dir, `restaurado-${crypto.randomUUID()}.bin`);
      await restoreFile(repo, { p: 'x', s: size, m: 1_700_000_000_000, c: ids }, to);
      return fs.readFileSync(to);
    }

    it('um backup antigo de blocos fixos restaura com o motor novo', async () => {
      const content = noise(10 * 1024 * 1024, 1);
      const ids = await backupFixed(content);
      expect(ids).toHaveLength(3);
      expect((await restore(ids, content.length)).equals(content)).toBe(true);
    });

    it('um backup novo (FastCDC) restaura com blocos dentro dos limites', async () => {
      const content = noise(20 * 1024 * 1024, 2);
      const ids = await backupNew(content);
      expect(ids.length).toBeGreaterThan(1);
      const sizes = await Promise.all(ids.map(async (id) => (await repo.readChunk(id)).length));
      for (const [i, size] of sizes.entries()) {
        expect(size).toBeLessThanOrEqual(MAX_CHUNK);
        if (i < sizes.length - 1) expect(size).toBeGreaterThanOrEqual(MIN_CHUNK);
      }
      expect((await restore(ids, content.length)).equals(content)).toBe(true);
    });

    it('os dois coexistem no mesmo repositório e ambos restauram bem', async () => {
      const oldContent = noise(9 * 1024 * 1024, 3);
      const newContent = noise(15 * 1024 * 1024, 4);
      const oldIds = await backupFixed(oldContent);
      const newIds = await backupNew(newContent);
      // Reabre o repositório (como numa execução seguinte) e restaura os dois.
      repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
      expect((await restore(oldIds, oldContent.length)).equals(oldContent)).toBe(true);
      expect((await restore(newIds, newContent.length)).equals(newContent)).toBe(true);
    });

    it('o mesmo ficheiro depois do backup antigo restaura igual com os blocos novos', async () => {
      const content = noise(10 * 1024 * 1024, 5);
      const oldIds = await backupFixed(content);
      const newIds = await backupNew(content);
      expect((await restore(oldIds, content.length)).equals(content)).toBe(true);
      expect((await restore(newIds, content.length)).equals(content)).toBe(true);
    });

    it('um ficheiro pequeno dá o mesmo bloco nos dois métodos (sem duplicar no destino)', async () => {
      const content = Buffer.from('ficheiro pequeno');
      const oldIds = await backupFixed(content);
      const before = target.objects.size;
      const newIds = await backupNew(content);
      expect(newIds).toEqual(oldIds);
      expect(target.objects.size).toBe(before);
    });
  },
);
