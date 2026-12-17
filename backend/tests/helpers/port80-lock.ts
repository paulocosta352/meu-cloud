import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const LOCK = path.join(os.tmpdir(), 'meu-cloud-tests-port80.lock');

/**
 * Access tests may open port 80 (the public domain port). Test files
 * run in parallel, so whoever uses it first acquires this lock (a file created
 * exclusively) and releases it at the end. Returns the release function.
 */
export async function acquirePort80Lock(timeoutMs = 120_000): Promise<() => void> {
  const started = Date.now();
  for (;;) {
    try {
      const fd = fs.openSync(LOCK, 'wx');
      fs.closeSync(fd);
      return () => fs.rmSync(LOCK, { force: true });
    } catch {
      // Stale lock (previous test was interrupted): remove it.
      try {
        if (Date.now() - fs.statSync(LOCK).mtimeMs > 60_000) fs.rmSync(LOCK, { force: true });
      } catch {
        // gone in the meantime: try again
      }
      if (Date.now() - started > timeoutMs) throw new Error('trinco da porta 80 ocupado');
      await new Promise((r) => setTimeout(r, 50));
    }
  }
}
