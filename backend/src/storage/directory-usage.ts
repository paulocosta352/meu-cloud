import fsp from 'node:fs/promises';
import path from 'node:path';

export interface DirectoryUsage {
  bytes: number;
  files: number;
}

/**
 * Space used by a folder (recursive sum of file sizes).
 * Symlinks aren't followed, so nothing outside the storage is counted
 * and no cycles occur. A folder that doesn't exist counts as empty.
 */
export async function directoryUsage(dir: string): Promise<DirectoryUsage> {
  const total: DirectoryUsage = { bytes: 0, files: 0 };
  let entries;
  try {
    entries = await fsp.readdir(dir, { withFileTypes: true });
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code === 'ENOENT') return total;
    throw err;
  }
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      const sub = await directoryUsage(full);
      total.bytes += sub.bytes;
      total.files += sub.files;
    } else if (entry.isFile()) {
      // The file may have been deleted in the meantime: ignore it.
      const stat = await fsp.stat(full).catch(() => null);
      if (stat) {
        total.bytes += stat.size;
        total.files += 1;
      }
    }
  }
  return total;
}
