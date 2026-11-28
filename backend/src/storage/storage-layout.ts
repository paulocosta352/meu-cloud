import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../errors/app-error.ts';

/** Os dois tipos de espaço que existem. */
import { resolveInside } from './safe-path.ts';

export const SPACES = ['personal', 'shared'] as const;
export type Space = (typeof SPACES)[number];

export const MARKER_FILENAME = '.meu-cloud-storage';

/**
 * Sabe como o armazenamento está organizado no disco:
 *
 *   <storageDir>/
 *     .meu-cloud-storage   ficheiro-marcador (prova que o disco certo está montado)
 *     system/              base de dados
 *     users/<id>/          espaço pessoal de cada utilizador
 *     shared/              espaço partilhado por todos
 *
 * PORQUÊ o marcador? Em Linux, se o disco do DAS se desligar, a pasta de montagem
 * (ex.: /mnt/cloud) continua a existir mas VAZIA, no disco do sistema. Sem esta
 * verificação, o servidor aceitaria uploads para lá — ficheiros fora da redundância
 * e que "desapareciam" quando o disco voltasse.
 */
export class StorageLayout {
  readonly root: string;
  readonly usersDir: string;
  readonly sharedDir: string;
  readonly systemDir: string;
  /** Lixo: cada item apagado fica em trash/<id>/<nome original>. */
  readonly trashDir: string;
  readonly markerFile: string;
  private readonly requireMarker: boolean;

  constructor(root: string, requireMarker: boolean) {
    this.root = path.resolve(root);
    this.usersDir = path.join(this.root, 'users');
    this.sharedDir = path.join(this.root, 'shared');
    this.systemDir = path.join(this.root, 'system');
    this.trashDir = path.join(this.root, 'trash');
    this.markerFile = path.join(this.root, MARKER_FILENAME);
    this.requireMarker = requireMarker;
  }

  /** Prepara um armazenamento novo (cria as pastas e o marcador). Usado pelo CLI. */
  initialize(): void {
    for (const dir of [this.usersDir, this.sharedDir, this.systemDir, this.trashDir]) {
      fs.mkdirSync(dir, { recursive: true });
    }
    if (!fs.existsSync(this.markerFile)) {
      fs.writeFileSync(
        this.markerFile,
        `Meu Cloud storage root. Não apagar.\ncreated=${new Date().toISOString()}\n`,
      );
    }
  }

  isAvailable(): boolean {
    return this.requireMarker ? fs.existsSync(this.markerFile) : fs.existsSync(this.root);
  }

  /** Lança STORAGE_UNAVAILABLE se o disco não estiver disponível. */
  assertAvailable(): void {
    if (!this.isAvailable()) throw new AppError('STORAGE_UNAVAILABLE');
  }

  /** Pasta pessoal de um utilizador (identificado pelo id, que nunca é reutilizado). */
  userDir(userId: number): string {
    return path.join(this.usersDir, String(userId));
  }

  /** Pasta-base de um espaço para um utilizador; cria-a se ainda não existir. */
  /**
   * Raiz de um contexto: a do espaço, ou uma pasta dentro dele quando o pedido vem de uma
   * pasta partilhada com outra pessoa (`root` = caminho da pasta no espaço do dono).
   */
  async rootOf(ctx: {
    space: Space;
    userId: number;
    root?: string;
    external?: { base: string };
  }): Promise<string> {
    const base = await this.baseOf(ctx);
    if (ctx.root === undefined) return base;
    const dir = resolveInside(base, ctx.root);
    const stat = await fsp.stat(dir).catch(() => null);
    // A pasta partilhada foi apagada ou mudou de nome.
    if (!stat?.isDirectory()) throw new AppError('SHARE_NOT_FOUND');
    return dir;
  }

  /**
   * Base onde os caminhos de um pedido são relativos: a pasta do disco (pastas juntadas pelo
   * admin) ou a raiz do espaço.
   */
  async baseOf(ctx: {
    space: Space;
    userId: number;
    external?: { base: string };
  }): Promise<string> {
    if (!ctx.external) return this.spaceRoot(ctx.space, ctx.userId);
    const stat = await fsp.stat(ctx.external.base).catch(() => null);
    // O disco dessa pasta foi desligado (ou a pasta mudou de sítio).
    if (!stat?.isDirectory()) throw new AppError('EXTERNAL_UNAVAILABLE');
    return ctx.external.base;
  }

  async spaceRoot(space: Space, userId: number): Promise<string> {
    this.assertAvailable();
    const dir = space === 'shared' ? this.sharedDir : this.userDir(userId);
    await fsp.mkdir(dir, { recursive: true });
    return dir;
  }

  /** Espaço total/livre do disco onde está o armazenamento. */
  async diskUsage(): Promise<{ totalBytes: number; freeBytes: number }> {
    const stats = await fsp.statfs(this.root);
    return { totalBytes: stats.blocks * stats.bsize, freeBytes: stats.bavail * stats.bsize };
  }
}
