import { execFile } from 'node:child_process';
import { createRequire } from 'node:module';
import type SharpType from 'sharp';

export type Sharp = typeof SharpType;

/**
 * Loads `sharp` (thumbnails) only if it works on THIS CPU.
 *
 * The image engine sharp ships prebuilt for Linux x64 requires SSE4.2. On an old
 * CPU (e.g. AMD E2-1800, 2011) loading it raises "Illegal instruction" — a signal that kills the
 * whole process and that no try/catch can catch. So it's tried first in a separate
 * process: if that one dies, meu-cloud still starts, just without thumbnails.
 *
 * Done once per process (the result is cached).
 */
let cached: Promise<Sharp | null> | null = null;

export function loadSharp(probe: () => Promise<boolean> = probeSharp): Promise<Sharp | null> {
  cached ??= (async () => {
    if (!(await probe())) {
      console.warn(
        'meu-cloud: o processador não suporta a biblioteca de imagens (sharp); as miniaturas ficam desligadas.',
      );
      return null;
    }
    try {
      return (await import('sharp')).default;
    } catch {
      return null;
    }
  })();
  return cached;
}

/** Tests only: forgets the cached result. */
export function resetSharpForTests(): void {
  cached = null;
}

/** Loads sharp and renders a 1×1 image in a separate process. true = it works. */
export function probeSharp(): Promise<boolean> {
  let entry: string;
  try {
    // Path of the CommonJS build (import.meta.resolve would give the .mjs, which require can't read).
    entry = createRequire(import.meta.url).resolve('sharp');
  } catch {
    return Promise.resolve(false);
  }
  const script =
    `const s = require(${JSON.stringify(entry)});` +
    `s({ create: { width: 1, height: 1, channels: 3, background: '#000' } })` +
    `.png().toBuffer().then(() => process.exit(0), () => process.exit(1));`;
  return new Promise((resolve) => {
    // A slow PC may take a few seconds just to load the library.
    execFile(process.execPath, ['-e', script], { timeout: 30_000, windowsHide: true }, (err) =>
      resolve(err === null),
    );
  });
}
