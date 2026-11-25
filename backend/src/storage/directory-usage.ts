import fsp from 'node:fs/promises';
import path from 'node:path';

export interface DirectoryUsage {
  bytes: number;
  files: number;
}

/**
 * Espaço ocupado por uma pasta (soma recursiva do tamanho dos ficheiros).
 * Atalhos (symlinks) não são seguidos, para não contar nada fora do armazenamento
 * nem entrar em ciclos. Uma pasta que não existe conta como vazia.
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
      // O ficheiro pode ter sido apagado entretanto: ignora-se.
      const stat = await fsp.stat(full).catch(() => null);
      if (stat) {
        total.bytes += stat.size;
        total.files += 1;
      }
    }
  }
  return total;
}
