import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Readable } from 'node:stream';
import { AppError } from '../../errors/app-error.ts';
import { resolveInside, sanitizeName, toRelative, uniqueName } from '../../storage/safe-path.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { UsageTracker } from '../../storage/usage-tracker.ts';
import type { FileEntry, FilesService, SpaceContext } from '../files/files.service.ts';
import type { QuotaService } from '../storage/quota.service.ts';
import { allowanceFor, quotaExceeded } from '../storage/quota.service.ts';
import type { VersionsService } from '../versions/versions.service.ts';
import type { PendingUpload, UploadsRepository } from './uploads.repository.ts';

/**
 * Caminho da pasta de destino, seguro e com nomes válidos.
 *
 * Primeiro bloqueia fugas ("../"). Depois, cada parte do caminho que AINDA NÃO EXISTE tem o
 * nome limpo como os ficheiros (ex.: uma pasta do Mac "Fotos: 2024" fica "Fotos_ 2024"); as
 * que já existem ficam como estão, para os ficheiros irem para a pasta certa.
 */
export function cleanFolderPath(base: string, folder: string): string {
  const relative = toRelative(base, resolveInside(base, folder));
  let current = base;
  for (const part of relative.split('/').filter(Boolean)) {
    const existing = path.join(current, part);
    current = fs.existsSync(existing) ? existing : path.join(current, sanitizeName(part));
  }
  return toRelative(base, current);
}

/** Cria a pasta (e as de cima). Se uma delas for um ficheiro: NOT_A_FOLDER. */
async function ensureFolder(dir: string): Promise<void> {
  try {
    await fsp.mkdir(dir, { recursive: true });
  } catch (err) {
    const code = (err as NodeJS.ErrnoException).code;
    if (code === 'EEXIST' || code === 'ENOTDIR' || code === 'ENOENT') {
      throw new AppError('NOT_A_FOLDER', { key: 'error.destinationIsFile' });
    }
    throw err;
  }
}

/** Tamanho dos pedaços sugerido à app (cada PATCH pode trazer até este tamanho). */
export const UPLOAD_CHUNK_BYTES = 8 * 1024 * 1024;

/** Envios sem atividade há mais do que isto são apagados (a app desistiu). */
export const UPLOAD_EXPIRY_MS = 24 * 60 * 60 * 1000;

export interface UploadStatus {
  id: string;
  name: string;
  folder: string;
  size: number;
  /** Bytes já recebidos: é daqui que a app continua. */
  offset: number;
  chunkSize: number;
}

/**
 * Envios RETOMÁVEIS (o mesmo princípio do protocolo tus):
 *
 *   1. create  -> a app indica nome, pasta e tamanho; o servidor verifica quota e
 *                 tamanho logo aqui e devolve um id.
 *   2. append  -> a app envia pedaços, dizendo em que byte começam (offset). O servidor
 *                 só aceita se bater certo com o que já tem; escreve no fim do .part.
 *   3. status  -> depois de uma falha de rede, a app pergunta quanto chegou e continua.
 *   4. quando chega o último byte, o .part passa para a pasta de destino (rename atómico).
 *
 * A verdade sobre "quanto chegou" é o tamanho do ficheiro temporário no disco, não um
 * contador na base de dados: se a ligação cair a meio de um pedaço, o que foi escrito
 * conta, e a app retoma exatamente a partir daí.
 */
export class UploadsService {
  private readonly layout: StorageLayout;
  private readonly repo: UploadsRepository;
  private readonly files: FilesService;
  private readonly quotas: QuotaService;
  private readonly tracker: UsageTracker | undefined;
  private readonly maxFileBytes: number;
  private readonly externalBase: ((id: number) => string) | undefined;
  private readonly versions: VersionsService | undefined;
  /** Ids com um pedaço a ser escrito neste momento (evita dois PATCH em simultâneo). */
  private readonly busy = new Set<string>();

  constructor(deps: {
    layout: StorageLayout;
    repo: UploadsRepository;
    files: FilesService;
    quotas: QuotaService;
    tracker?: UsageTracker;
    maxFileBytes: number;
    /** Onde está a pasta de um disco (para terminar um envio para lá). */
    externalBase?: (id: number) => string;
    /** Guarda o ficheiro substituído como versão ("Substituir"). */
    versions?: VersionsService;
  }) {
    this.versions = deps.versions;
    this.externalBase = deps.externalBase;
    this.layout = deps.layout;
    this.repo = deps.repo;
    this.files = deps.files;
    this.quotas = deps.quotas;
    this.tracker = deps.tracker;
    this.maxFileBytes = deps.maxFileBytes;
  }

  get uploadsDir(): string {
    return path.join(this.layout.systemDir, 'uploads');
  }

  async create(
    ctx: SpaceContext,
    folder: string,
    rawName: string,
    size: number,
    now = new Date(),
    replace = false,
  ): Promise<UploadStatus> {
    const name = sanitizeName(rawName);
    if (size > this.maxFileBytes) {
      throw new AppError('FILE_TOO_LARGE', { details: { name, maxBytes: this.maxFileBytes } });
    }
    // A pasta fica guardada relativa à raiz do ESPAÇO (numa pasta partilhada, a raiz do
    // pedido é a própria pasta).
    const root = await this.layout.rootOf(ctx);
    const base = await this.layout.baseOf(ctx);
    const cleanFolder = toRelative(base, resolveInside(root, cleanFolderPath(root, folder)));

    const allowance = await allowanceFor(this.quotas, ctx);
    if (size > allowance.bytes) throw quotaExceeded(allowance.limitedBy);

    // A pasta de destino (e as subpastas de um "enviar pasta") é criada já: um conflito
    // (ex.: já existe um FICHEIRO com o nome de uma das pastas) é detetado antes de enviar.
    await ensureFolder(resolveInside(base, cleanFolder));

    const upload: PendingUpload = {
      id: crypto.randomUUID(),
      userId: ctx.actorId ?? ctx.userId,
      ownerId: ctx.userId,
      space: ctx.space,
      externalId: ctx.external?.id ?? null,
      // Nas pastas de discos não há versões: aí fica sempre "nome (1)".
      replace: replace && !ctx.external,
      folder: cleanFolder,
      name,
      size,
      createdAt: now.toISOString(),
      updatedAt: now.toISOString(),
    };
    await fsp.mkdir(this.uploadsDir, { recursive: true });
    await fsp.writeFile(this.tempFile(upload.id), '');
    this.repo.insert(upload);
    return this.toStatus(upload, 0);
  }

  async status(userId: number, id: string): Promise<UploadStatus> {
    const upload = this.get(userId, id);
    return this.toStatus(upload, await this.offsetOf(upload));
  }

  /**
   * Acrescenta os bytes de [data] a partir de [offset]. Devolve o novo estado e, se o
   * ficheiro ficou completo, a entrada final na pasta de destino.
   */
  async append(
    userId: number,
    id: string,
    offset: number,
    data: Readable,
    now = new Date(),
  ): Promise<{ status: UploadStatus; item: FileEntry | null }> {
    const upload = this.get(userId, id);
    if (this.busy.has(id)) {
      throw new AppError('UPLOAD_CONFLICT', { key: 'error.uploadBusy' });
    }
    this.busy.add(id);
    try {
      const current = await this.offsetOf(upload);
      if (offset !== current) {
        throw new AppError('UPLOAD_CONFLICT', {
          key: 'error.uploadOffsetMismatch',
          details: { offset: current },
        });
      }
      // Escreve pedaço a pedaço, esperando que cada um chegue ao disco antes de ler o
      // seguinte: se a ligação cair, tudo o que já foi recebido fica escrito e conta.
      let room = upload.size - current;
      const file = await fsp.open(this.tempFile(id), 'a');
      try {
        for await (const chunk of data as AsyncIterable<Buffer>) {
          if (chunk.length > room) {
            // Mais dados do que o tamanho anunciado: guarda só o que cabe e recusa o resto.
            if (room > 0) await file.write(chunk.subarray(0, room));
            data.destroy();
            throw new AppError('FILE_TOO_LARGE', {
              key: 'error.uploadTooMuchData',
            });
          }
          await file.write(chunk);
          room -= chunk.length;
        }
      } finally {
        await file.close();
        this.repo.touch(id, now.toISOString());
      }

      const newOffset = await this.offsetOf(upload);
      if (newOffset < upload.size) {
        return { status: this.toStatus(upload, newOffset), item: null };
      }
      const item = await this.finish(upload);
      return { status: this.toStatus(upload, newOffset), item };
    } finally {
      this.busy.delete(id);
    }
  }

  async cancel(userId: number, id: string): Promise<void> {
    const upload = this.get(userId, id);
    await fsp.rm(this.tempFile(upload.id), { force: true });
    this.repo.delete(upload.id);
  }

  /** Apaga envios abandonados (sem atividade há 24 h) e .part sem registo. */
  async purgeStale(now = new Date()): Promise<number> {
    const stale = this.repo.staleBefore(new Date(now.getTime() - UPLOAD_EXPIRY_MS).toISOString());
    for (const upload of stale) {
      await fsp.rm(this.tempFile(upload.id), { force: true });
      this.repo.delete(upload.id);
    }
    const known = this.repo.allIds();
    const files = await fsp.readdir(this.uploadsDir).catch(() => [] as string[]);
    for (const file of files) {
      const id = file.replace(/\.part$/, '');
      if (file.endsWith('.part') && !known.has(id) && !this.busy.has(id)) {
        await fsp.rm(path.join(this.uploadsDir, file), { force: true });
      }
    }
    return stale.length;
  }

  /** Último byte chegou: move para a pasta de destino com um nome livre. */
  private async finish(upload: PendingUpload): Promise<FileEntry> {
    const external =
      upload.externalId != null && this.externalBase
        ? { id: upload.externalId, base: this.externalBase(upload.externalId) }
        : undefined;
    const ctx: SpaceContext = { userId: upload.ownerId, space: upload.space, external };
    const base = await this.layout.baseOf(ctx);
    const dir = resolveInside(base, upload.folder);
    await fsp.mkdir(dir, { recursive: true });
    // "Substituir": o ficheiro com o mesmo nome passa a versão anterior e o novo fica no lugar.
    const target = path.join(dir, upload.name);
    const replaced =
      upload.replace && this.versions ? await this.versions.saveCurrent(ctx, target) : false;
    const finalPath = replaced ? target : path.join(dir, uniqueName(dir, upload.name));
    await moveFile(this.tempFile(upload.id), finalPath);
    this.repo.delete(upload.id);
    if (!external) {
      this.tracker?.add(upload.space === 'shared' ? 'shared' : upload.ownerId, upload.size);
    }
    return this.files.describeEntry(ctx, finalPath);
  }

  /** Envio do próprio utilizador (o de outra pessoa = "não encontrado"). */
  private get(userId: number, id: string): PendingUpload {
    const upload = this.repo.findById(id);
    if (!upload || upload.userId !== userId) throw new AppError('UPLOAD_NOT_FOUND');
    return upload;
  }

  private async offsetOf(upload: PendingUpload): Promise<number> {
    const stat = await fsp.stat(this.tempFile(upload.id)).catch(() => null);
    if (!stat) throw new AppError('UPLOAD_NOT_FOUND');
    return stat.size;
  }

  private tempFile(id: string): string {
    return path.join(this.uploadsDir, `${id}.part`);
  }

  private toStatus(upload: PendingUpload, offset: number): UploadStatus {
    return {
      id: upload.id,
      name: upload.name,
      folder: upload.folder,
      size: upload.size,
      offset,
      chunkSize: UPLOAD_CHUNK_BYTES,
    };
  }
}

/**
 * Muda o ficheiro de sítio. Para outro disco (pastas de discos juntadas pelo admin) o
 * `rename` não funciona (EXDEV): copia e apaga o original.
 */
async function moveFile(from: string, to: string): Promise<void> {
  try {
    await fsp.rename(from, to);
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code !== 'EXDEV') throw err;
    await fsp.copyFile(from, to);
    await fsp.rm(from, { force: true });
  }
}
