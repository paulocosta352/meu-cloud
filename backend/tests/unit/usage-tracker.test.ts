import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { StorageLayout } from '../../src/storage/storage-layout.ts';
import { UsageTracker } from '../../src/storage/usage-tracker.ts';

describe('UsageTracker', () => {
  let root: string;
  let layout: StorageLayout;
  let now: number;
  let tracker: UsageTracker;

  const write = (dir: string, name: string, bytes: number) => {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, name), Buffer.alloc(bytes));
  };

  beforeEach(() => {
    root = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-tracker-'));
    layout = new StorageLayout(root, false);
    layout.initialize();
    now = 0;
    tracker = new UsageTracker(layout, 1000, () => now);
  });
  afterEach(() => fs.rmSync(root, { recursive: true, force: true }));

  it('calcula o uso de um utilizador e do partilhado', async () => {
    write(layout.userDir(1), 'a', 10);
    write(layout.sharedDir, 's', 5);
    expect(await tracker.usage(1)).toEqual({ bytes: 10, files: 1 });
    expect(await tracker.usage('shared')).toEqual({ bytes: 5, files: 1 });
  });

  it('usa a cache enquanto for recente e recalcula depois do TTL', async () => {
    write(layout.userDir(1), 'a', 10);
    await tracker.usage(1);
    write(layout.userDir(1), 'b', 20);
    now = 999;
    expect((await tracker.usage(1)).bytes).toBe(10);
    now = 1000;
    expect((await tracker.usage(1)).bytes).toBe(30);
  });

  it('add soma ao valor em cache; sem cache não faz nada', async () => {
    tracker.add(1, 50); // sem cache: ignorado
    write(layout.userDir(1), 'a', 10);
    await tracker.usage(1);
    tracker.add(1, 5);
    expect(await tracker.usage(1)).toEqual({ bytes: 15, files: 2 });
  });

  it('o valor devolvido é uma cópia (alterá-lo não muda a cache)', async () => {
    const u = await tracker.usage(1);
    u.bytes = 999;
    expect((await tracker.usage(1)).bytes).toBe(0);
  });

  it('invalidate de uma chave ou de tudo', async () => {
    await tracker.usage(1);
    await tracker.usage('shared');
    write(layout.userDir(1), 'a', 10);
    write(layout.sharedDir, 's', 5);

    tracker.invalidate(1);
    expect((await tracker.usage(1)).bytes).toBe(10);
    expect((await tracker.usage('shared')).bytes).toBe(0);

    tracker.invalidate();
    expect((await tracker.usage('shared')).bytes).toBe(5);
  });

  it('totals soma todas as pastas de users/ (mesmo sem conta) e ignora nomes não numéricos', async () => {
    write(layout.userDir(1), 'a', 10);
    write(layout.userDir(7), 'b', 20);
    write(path.join(layout.usersDir, 'lixo'), 'c', 1000);
    write(layout.sharedDir, 's', 5);
    expect(await tracker.totals()).toEqual({
      personal: { bytes: 30, files: 2 },
      shared: { bytes: 5, files: 1 },
      cloud: { bytes: 35, files: 3 },
    });
  });
});
