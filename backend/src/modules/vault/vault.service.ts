import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { QuotaService } from '../storage/quota.service.ts';

/** Nome de um bloco do cofre (a app escolhe-os ao acaso; nunca o nome do ficheiro). */
const BLOB_ID = /^[a-zA-Z0-9_-]{1,64}$/;

/** Os dados do cofre que o servidor guarda (encriptados pela app; ele não os consegue ler). */
export interface VaultMeta {
  /** JSON opaco criado pela app: sal, voltas do PBKDF2, chave protegida pela password... */
  meta: unknown;
  updatedAt: string;
}

/**
 * Cofre encriptado: a app encripta TUDO antes de enviar (conteúdo e nomes dos ficheiros) com
 * uma chave que só existe na app, protegida pela password do cofre. O servidor guarda blocos
 * baralhados e um JSON opaco; não vê a password nem a chave e não consegue ler nada.
 *
 * Os blocos ficam em `vaults/<id do utilizador>/`, fora dos espaços: não aparecem na lista,
 * na pesquisa, nas fotos nem na análise de espaço.
 */
/**
 * Tamanho máximo de um bloco do cofre: a app encripta e envia aos bocados, por isso o limite
 * não é a memória. 4 GB de dados + nonce e etiqueta de cada bocado de 1 MB + o cabeçalho.
 */
export const VAULT_MAX_BLOB_BYTES = 4 * 1024 ** 3 + 4096 * 28 + 64 * 1024;

export class VaultService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly maxBlobBytes: number;
  private readonly quotas?: QuotaService;

  constructor(db: Database, layout: StorageLayout, maxBlobBytes: number, quotas?: QuotaService) {
    this.db = db;
    this.layout = layout;
    this.maxBlobBytes = maxBlobBytes;
    this.quotas = quotas;
  }

  /**
   * Quanto este bloco pode ter: o máximo de um bloco, mas também o que resta da quota da
   * conta (e da cloud). O cofre conta para a quota: senão uma conta limitada podia encher
   * o disco do servidor por aqui. Substituir um bloco liberta o tamanho do antigo.
   */
  private async limitFor(userId: number, target: string): Promise<number> {
    if (!this.quotas) return this.maxBlobBytes;
    // A quota já conta o Cofre (UsageTracker soma ficheiros + Cofre).
    const allowance = await this.quotas.allowance('personal', userId);
    if (allowance.bytes === Infinity) return this.maxBlobBytes;
    const replaced = (await fsp.stat(target).catch(() => null))?.size ?? 0;
    return Math.min(this.maxBlobBytes, Math.max(0, allowance.bytes + replaced));
  }

  private dirOf(userId: number): string {
    return path.join(this.layout.root, 'vaults', String(userId));
  }

  private fileOf(userId: number, id: string): string {
    if (!BLOB_ID.test(id)) throw new AppError('INVALID_NAME');
    return path.join(this.dirOf(userId), id);
  }

  getMeta(userId: number): VaultMeta | null {
    const row = this.db
      .prepare('SELECT meta, updated_at FROM vaults WHERE user_id = ?')
      .get(userId) as { meta: string; updated_at: string } | undefined;
    return row ? { meta: JSON.parse(row.meta), updatedAt: row.updated_at } : null;
  }

  /** Cria ou substitui os dados do cofre (ex.: ao mudar a password do cofre). */
  setMeta(userId: number, meta: unknown, now = new Date()): VaultMeta {
    const text = JSON.stringify(meta);
    this.db
      .prepare(
        `INSERT INTO vaults (user_id, meta, updated_at) VALUES (?, ?, ?)
         ON CONFLICT (user_id) DO UPDATE SET meta = excluded.meta, updated_at = excluded.updated_at`,
      )
      .run(userId, text, now.toISOString());
    return { meta, updatedAt: now.toISOString() };
  }

  /** Apaga o cofre todo (ex.: esqueceu a password: sem ela não há como recuperar nada). */
  async destroy(userId: number): Promise<void> {
    this.db.prepare('DELETE FROM vaults WHERE user_id = ?').run(userId);
    await fsp.rm(this.dirOf(userId), { recursive: true, force: true });
    this.quotas?.usageChanged(userId);
  }

  async listBlobs(userId: number): Promise<{ id: string; size: number }[]> {
    const dir = this.dirOf(userId);
    const names = await fsp.readdir(dir).catch(() => [] as string[]);
    const out: { id: string; size: number }[] = [];
    for (const name of names) {
      if (!BLOB_ID.test(name)) continue;
      const stat = await fsp.stat(path.join(dir, name)).catch(() => null);
      if (stat?.isFile()) out.push({ id: name, size: stat.size });
    }
    return out;
  }

  /**
   * Envios de blocos da mesma pessoa, um de cada vez: cada um vê a quota já com o
   * anterior somado (em paralelo, todos viam a mesma folga e passavam o limite juntos).
   */
  private readonly uploads = new Map<number, Promise<unknown>>();

  /** Guarda um bloco (substitui se já existir). Escrita atómica: temporário + rename. */
  putBlob(userId: number, id: string, body: Readable): Promise<{ id: string; size: number }> {
    const previous = this.uploads.get(userId) ?? Promise.resolve();
    const run = previous.catch(() => undefined).then(() => this.writeBlob(userId, id, body));
    this.uploads.set(userId, run);
    void run
      .finally(() => {
        if (this.uploads.get(userId) === run) this.uploads.delete(userId);
      })
      .catch(() => undefined);
    return run;
  }

  private async writeBlob(
    userId: number,
    id: string,
    body: Readable,
  ): Promise<{ id: string; size: number }> {
    if (!this.getMeta(userId)) throw new AppError('VAULT_NOT_FOUND');
    const target = this.fileOf(userId, id);
    await fsp.mkdir(path.dirname(target), { recursive: true });
    const temp = `${target}.${process.pid}.tmp`;
    let size = 0;
    const max = await this.limitFor(userId, target);
    const overQuota = max < this.maxBlobBytes;
    try {
      await pipeline(
        body,
        async function* (source: AsyncIterable<Buffer>) {
          for await (const chunk of source) {
            size += chunk.length;
            if (size > max) {
              throw overQuota
                ? new AppError('QUOTA_EXCEEDED')
                : new AppError('FILE_TOO_LARGE', { details: { maxBytes: max } });
            }
            yield chunk;
          }
        },
        fs.createWriteStream(temp),
      );
      await fsp.rename(temp, target);
    } catch (err) {
      await fsp.rm(temp, { force: true });
      throw err;
    }
    this.quotas?.usageChanged(userId);
    return { id, size };
  }

  async blobPath(
    userId: number,
    id: string,
  ): Promise<{ path: string; size: number; modifiedAt: Date }> {
    const file = this.fileOf(userId, id);
    const stat = await fsp.stat(file).catch(() => null);
    if (!stat?.isFile()) throw new AppError('FILE_NOT_FOUND', { details: { id } });
    return { path: file, size: stat.size, modifiedAt: stat.mtime };
  }

  async deleteBlob(userId: number, id: string): Promise<void> {
    await fsp.rm(this.fileOf(userId, id), { force: true });
    this.quotas?.usageChanged(userId);
  }
}
