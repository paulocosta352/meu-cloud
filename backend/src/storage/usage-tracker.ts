import fsp from 'node:fs/promises';
import path from 'node:path';
import { directoryUsage, type DirectoryUsage } from './directory-usage.ts';
import type { StorageLayout } from './storage-layout.ts';

/** De quem é o espaço: um utilizador (id) ou o espaço partilhado. */
export type UsageKey = number | 'shared';

interface CachedUsage {
  usage: DirectoryUsage;
  at: number;
}

/** Por defeito, recalcula ao fim de 10 minutos (apanha ficheiros copiados diretamente para o disco). */
export const USAGE_CACHE_TTL_MS = 10 * 60 * 1000;

/**
 * Espaço ocupado por cada utilizador e pelo espaço partilhado, com cache.
 *
 * PORQUÊ? Calcular o espaço obriga a percorrer todas as pastas — com muitos ficheiros
 * demora segundos. As quotas precisam deste valor em CADA upload, por isso guarda-se em
 * memória e atualiza-se nas operações da própria app (upload soma, apagar invalida).
 */
export class UsageTracker {
  private readonly cache = new Map<UsageKey, CachedUsage>();
  private readonly layout: StorageLayout;
  private readonly ttlMs: number;
  private readonly now: () => number;

  constructor(layout: StorageLayout, ttlMs = USAGE_CACHE_TTL_MS, now: () => number = Date.now) {
    this.layout = layout;
    this.ttlMs = ttlMs;
    this.now = now;
  }

  /** Espaço ocupado por [key] (da cache, se ainda for recente). */
  async usage(key: UsageKey): Promise<DirectoryUsage> {
    const cached = this.cache.get(key);
    if (cached && this.now() - cached.at < this.ttlMs) return { ...cached.usage };
    const usage = await directoryUsage(this.dirFor(key));
    if (key !== 'shared') {
      // O Cofre também é espaço da pessoa: conta para a mesma quota que os ficheiros.
      const vault = await directoryUsage(path.join(this.layout.root, 'vaults', String(key)));
      usage.bytes += vault.bytes;
      usage.files += vault.files;
    }
    this.cache.set(key, { usage, at: this.now() });
    return { ...usage };
  }

  /**
   * Totais da cloud. Os espaços pessoais incluem pastas de utilizadores já removidos
   * (os ficheiros continuam no disco e ocupam espaço).
   */
  async totals(): Promise<{
    personal: DirectoryUsage;
    shared: DirectoryUsage;
    cloud: DirectoryUsage;
  }> {
    const personal: DirectoryUsage = { bytes: 0, files: 0 };
    for (const id of await this.personalIds()) {
      const u = await this.usage(id);
      personal.bytes += u.bytes;
      personal.files += u.files;
    }
    const shared = await this.usage('shared');
    return {
      personal,
      shared,
      cloud: { bytes: personal.bytes + shared.bytes, files: personal.files + shared.files },
    };
  }

  /** Um ficheiro novo foi guardado: soma-o (se o valor estiver em cache). */
  add(key: UsageKey, bytes: number): void {
    const cached = this.cache.get(key);
    if (!cached) return; // será calculado de raiz quando for preciso
    cached.usage.bytes += bytes;
    cached.usage.files += 1;
  }

  /** Algo foi apagado: o próximo pedido volta a calcular. Sem [key], esquece tudo. */
  invalidate(key?: UsageKey): void {
    if (key === undefined) this.cache.clear();
    else this.cache.delete(key);
  }

  private dirFor(key: UsageKey): string {
    return key === 'shared' ? this.layout.sharedDir : this.layout.userDir(key);
  }

  /** Ids das pastas em users/ (só nomes numéricos). */
  private async personalIds(): Promise<number[]> {
    const entries = await fsp
      .readdir(this.layout.usersDir, { withFileTypes: true })
      .catch(() => []);
    return entries
      .filter((e) => e.isDirectory() && /^\d+$/.test(e.name))
      .map((e) => Number(path.basename(e.name)));
  }
}
