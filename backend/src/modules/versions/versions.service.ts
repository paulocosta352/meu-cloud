import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import { mimeTypeFor } from '../../storage/mime-types.ts';
import { resolveInside, toRelative } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { FileToServe, SpaceContext } from '../files/files.service.ts';

/** Uma versão anterior de um ficheiro. */
export interface FileVersion {
  id: number;
  size: number;
  /** Data de modificação do ficheiro nessa versão. */
  modifiedAt: string;
  /** Quando foi substituído (e passou a versão). */
  createdAt: string;
}

interface Row {
  id: number;
  space: Space;
  owner_id: number | null;
  path: string;
  size: number;
  modified_at: string;
  created_at: string;
}

const toVersion = (r: Row): FileVersion => ({
  id: r.id,
  size: r.size,
  modifiedAt: r.modified_at,
  createdAt: r.created_at,
});

export interface VersionsOptions {
  /** Quantas versões guardar por ficheiro (as mais recentes). */
  keep: number;
  /** Quantos dias guardar cada versão. */
  days: number;
}

/**
 * Versões de ficheiros: quando um ficheiro é SUBSTITUÍDO (enviar com "Substituir", ou
 * restaurar uma versão), o anterior não se perde: vai para `system/versions/<id>` e pode ser
 * visto, descarregado e restaurado. Guarda as últimas [keep] de cada ficheiro durante [days]
 * dias. As versões não contam para as quotas.
 *
 * Ficam associadas ao caminho no espaço do dono: mudar o nome ou mover o ficheiro deixa as
 * versões antigas para trás (são apagadas pelo prazo). Nas pastas de discos não há versões.
 */
export class VersionsService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly options: VersionsOptions;

  constructor(db: Database, layout: StorageLayout, options: VersionsOptions) {
    this.db = db;
    this.layout = layout;
    this.options = options;
  }

  private get dir(): string {
    return path.join(this.layout.systemDir, 'versions');
  }

  private fileOf(id: number): string {
    return path.join(this.dir, String(id));
  }

  /** Dono e caminho (relativo ao espaço) de um ficheiro do contexto. */
  private async locate(ctx: SpaceContext, relPath: string) {
    if (ctx.external) throw new AppError('VERSIONS_UNAVAILABLE');
    const root = await this.layout.rootOf(ctx);
    const base = await this.layout.baseOf(ctx);
    const absolute = resolveInside(root, relPath);
    if (absolute === root) throw new AppError('NOT_A_FILE');
    return {
      absolute,
      space: ctx.space,
      ownerId: ctx.space === 'personal' ? ctx.userId : null,
      rel: toRelative(base, absolute),
    };
  }

  /**
   * Guarda o ficheiro que está em [absolute] como versão (move-o para fora do caminho).
   * Chamado antes de o substituir. Devolve `false` se não havia ficheiro.
   */
  async saveCurrent(ctx: SpaceContext, absolute: string, now = new Date()): Promise<boolean> {
    if (ctx.external) return false;
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat?.isFile()) return false;
    const base = await this.layout.baseOf(ctx);
    const info = this.db
      .prepare(
        `INSERT INTO file_versions (space, owner_id, path, size, modified_at, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      )
      .run(
        ctx.space,
        ctx.space === 'personal' ? ctx.userId : null,
        toRelative(base, absolute),
        stat.size,
        stat.mtime.toISOString(),
        now.toISOString(),
      );
    const id = Number(info.lastInsertRowid);
    await fsp.mkdir(this.dir, { recursive: true });
    await fsp.rename(absolute, this.fileOf(id));
    await this.prune(
      ctx.space,
      ctx.space === 'personal' ? ctx.userId : null,
      toRelative(base, absolute),
    );
    return true;
  }

  /** As versões de um ficheiro, da mais recente para a mais antiga. */
  async list(ctx: SpaceContext, relPath: string): Promise<FileVersion[]> {
    const { space, ownerId, rel } = await this.locate(ctx, relPath);
    return this.rows(space, ownerId, rel).map(toVersion);
  }

  /** O ficheiro de uma versão, para descarregar. */
  async file(ctx: SpaceContext, relPath: string, id: number): Promise<FileToServe> {
    const { space, ownerId, rel } = await this.locate(ctx, relPath);
    const row = this.find(space, ownerId, rel, id);
    const absolute = this.fileOf(row.id);
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat) throw new AppError('VERSION_NOT_FOUND');
    const name = path.posix.basename(rel);
    return {
      absolutePath: absolute,
      name,
      size: stat.size,
      mimeType: mimeTypeFor(name),
      modifiedAt: stat.mtime,
    };
  }

  /** Volta à versão [id]: o ficheiro atual passa a versão e a escolhida fica no lugar. */
  async restore(ctx: SpaceContext, relPath: string, id: number): Promise<void> {
    const { absolute, space, ownerId, rel } = await this.locate(ctx, relPath);
    const row = this.find(space, ownerId, rel, id);
    const stored = this.fileOf(row.id);
    if (!fs.existsSync(stored)) throw new AppError('VERSION_NOT_FOUND');
    await this.saveCurrent(ctx, absolute);
    await fsp.mkdir(path.dirname(absolute), { recursive: true });
    await fsp.rename(stored, absolute);
    this.db.prepare('DELETE FROM file_versions WHERE id = ?').run(row.id);
  }

  /** Apaga as versões com mais de [days] dias (corre de tempos a tempos). */
  async purgeExpired(now = new Date()): Promise<number> {
    const limit = new Date(now.getTime() - this.options.days * 86_400_000).toISOString();
    const old = this.db
      .prepare('SELECT * FROM file_versions WHERE created_at < ?')
      .all(limit) as unknown as Row[];
    for (const r of old) await this.remove(r.id);
    return old.length;
  }

  private rows(space: Space, ownerId: number | null, rel: string): Row[] {
    return this.db
      .prepare(
        `SELECT * FROM file_versions
          WHERE space = ? AND owner_id IS ? AND path = ?
          ORDER BY created_at DESC, id DESC`,
      )
      .all(space, ownerId, rel) as unknown as Row[];
  }

  private find(space: Space, ownerId: number | null, rel: string, id: number): Row {
    const row = this.rows(space, ownerId, rel).find((r) => r.id === id);
    if (!row) throw new AppError('VERSION_NOT_FOUND');
    return row;
  }

  /** Fica só com as [keep] mais recentes deste ficheiro. */
  private async prune(space: Space, ownerId: number | null, rel: string): Promise<void> {
    for (const r of this.rows(space, ownerId, rel).slice(this.options.keep)) {
      await this.remove(r.id);
    }
  }

  private async remove(id: number): Promise<void> {
    await fsp.rm(this.fileOf(id), { force: true });
    this.db.prepare('DELETE FROM file_versions WHERE id = ?').run(id);
  }
}
