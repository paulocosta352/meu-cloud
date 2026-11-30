import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { loadSharp, probeSharp, resetSharpForTests } from '../../src/modules/files/sharp-loader.ts';
import { ThumbnailService } from '../../src/modules/files/thumbnail.service.ts';

afterEach(() => {
  resetSharpForTests();
  vi.restoreAllMocks();
});

describe('sharp-loader', () => {
  it('neste processador o sharp funciona (o teste à parte passa)', async () => {
    expect(await probeSharp()).toBe(true);
  }, 60_000);

  it('processador sem suporte: devolve null, avisa uma vez e não volta a testar', async () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const probe = vi.fn(async () => false);
    expect(await loadSharp(probe)).toBeNull();
    expect(await loadSharp(probe)).toBeNull();
    expect(probe).toHaveBeenCalledTimes(1);
    expect(warn).toHaveBeenCalledTimes(1);
  });
});

describe('ThumbnailService sem sharp', () => {
  it('uma foto dá PREVIEW_UNAVAILABLE em vez de rebentar o servidor', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'thumb-'));
    const service = new ThumbnailService(dir, undefined, async () => null);
    await expect(
      service.thumbnail(
        {
          absolutePath: path.join(dir, 'a.jpg'),
          mimeType: 'image/jpeg',
          size: 10,
          modifiedAt: new Date(),
        } as never,
        128,
      ),
    ).rejects.toMatchObject({ code: 'PREVIEW_UNAVAILABLE' });
    fs.rmSync(dir, { recursive: true, force: true });
  });
});
