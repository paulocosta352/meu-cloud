import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { Transform } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { AppError } from '../../errors/app-error.ts';
import { mimeTypeFor } from '../../storage/mime-types.ts';
import { directoryUsage } from '../../storage/directory-usage.ts';
import { resolveInside, sanitizeName, toRelative, uniqueName } from '../../storage/safe-path.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { UsageKey, UsageTracker } from '../../storage/usage-tracker.ts';

export interface FileEntry {
  name: string;
  /** Caminho relativo à raiz do espaço, com "/" (ex.: "fotos/praia.jpg"). */
  path: string;
  type: 'file' | 'folder';
  size: number | null;
  /** Pastas: quantos itens tem dentro (para avisar antes de apagar). Ficheiros: null. */
  itemCount: number | null;
  mimeType: string | null;
  modifiedAt: string;
}

export interface FileToServe {
  absolutePath: string;
  name: string;
  size: number;
  mimeType: string;
  modifiedAt: Date;
}

/** Uma parte de um envio multipart (compatível com @fastify/multipart). */
export interface UploadPart {
  filename: string;
  file: NodeJS.ReadableStream & { truncated?: boolean };
}

/** Para onde vai cada pedido: quem é o utilizador e em que espaço está a trabalhar. */
export interface SpaceContext {
  /** Dono do espaço (numa pasta partilhada, o dono da pasta). */
  userId: number;
  space: Space;
  /** Pasta partilhada: caminho da pasta no espaço do dono, que passa a ser a "raiz". */
  root?: string;
  /** Quem faz o pedido, se não for o dono (pasta partilhada). */
  actorId?: number;
  /**
   * Pasta de um disco do servidor juntada à cloud pelo admin: a raiz é esta pasta (absoluta),
   * fora do armazenamento. Não conta para as quotas e apagar lá é definitivo.
   */
  external?: { id: number; base: string };
}

/** Limite de bytes de um envio (quota) e o erro a lançar quando é ultrapassado. */
export interface UploadLimit {
  bytes: number;
  error: () => AppError;
}

const TEMP_SUFFIX = '.part';

/** Uma entrada de um ZIP: ficheiro (com o caminho no disco) ou pasta vazia. */
export interface ZipItem {
  /** Caminho dentro do ZIP, com "/" (pastas acabam em "/"). */
  name: string;
  /** Ficheiro no disco; `null` = pasta (para manter as pastas vazias). */
  absolute: string | null;
}

/** Quantos ficheiros recentes se devolvem, e quantos se olham no máximo. */
export const RECENT_LIMIT = 50;
const RECENT_MAX_SCANNED = 100_000;

/** Máximo de ficheiros num ZIP (evita pedidos que percorrem o disco inteiro). */
export const ZIP_MAX_ITEMS = 50_000;

/** Máximo de resultados de uma pesquisa (evita respostas enormes). */
export const SEARCH_LIMIT = 200;

/** Minúsculas e sem acentos: "Férias" -> "ferias". */
export function normalizeForSearch(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();
}

/** Deixa passar os dados mas falha assim que o total passar de [maxBytes]. */
function byteLimiter(maxBytes: number, onExceeded: () => Error, counter: { bytes: number }) {
  return new Transform({
    transform(chunk: Buffer, _encoding, callback) {
      counter.bytes += chunk.length;
      if (counter.bytes > maxBytes) callback(onExceeded());
      else callback(null, chunk);
    },
  });
}

function isMissing(err: unknown): boolean {
  const code = (err as NodeJS.ErrnoException).code;
  return code === 'ENOENT' || code === 'ENOTDIR';
}

/** Operações sobre ficheiros dentro de um espaço (pessoal ou partilhado). */
export class FilesService {
  private readonly layout: StorageLayout;
  private readonly tracker: UsageTracker | undefined;

  constructor(layout: StorageLayout, tracker?: UsageTracker) {
    this.layout = layout;
    this.tracker = tracker;
  }

  private usageKey(ctx: SpaceContext): UsageKey {
    return ctx.space === 'shared' ? 'shared' : ctx.userId;
  }

  async list(ctx: SpaceContext, relPath: string): Promise<{ path: string; entries: FileEntry[] }> {
    const base = await this.layout.rootOf(ctx);
    const dir = resolveInside(base, relPath);

    let dirents: fs.Dirent[];
    try {
      dirents = await fsp.readdir(dir, { withFileTypes: true });
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'ENOTDIR') throw new AppError('NOT_A_FOLDER');
      if (isMissing(err)) throw new AppError('FILE_NOT_FOUND');
      throw err;
    }

    const entries = await Promise.all(
      dirents
        .filter((d) => !d.name.endsWith(TEMP_SUFFIX)) // envios a decorrer
        .filter((d) => d.isFile() || d.isDirectory())
        .map((d) => this.describe(base, path.join(dir, d.name))),
    );
    const visible = entries.filter((e): e is FileEntry => e !== null);

    // Pastas primeiro, depois por nome (ordem "natural": foto2 antes de foto10).
    visible.sort((a, b) =>
      a.type === b.type
        ? a.name.localeCompare(b.name, 'pt', { numeric: true, sensitivity: 'base' })
        : a.type === 'folder'
          ? -1
          : 1,
    );
    return { path: toRelative(base, dir), entries: visible };
  }

  /**
   * Grava os ficheiros enviados. Cada um é escrito primeiro para um ficheiro temporário
   * ".part" e só é renomeado no fim: nunca ficam ficheiros meio escritos com o nome final.
   */
  async upload(
    ctx: SpaceContext,
    relPath: string,
    parts: AsyncIterable<UploadPart>,
    limit?: UploadLimit,
  ): Promise<FileEntry[]> {
    const base = await this.layout.rootOf(ctx);
    const dir = resolveInside(base, relPath);
    try {
      await fsp.mkdir(dir, { recursive: true });
    } catch (err) {
      const code = (err as NodeJS.ErrnoException).code;
      if (code === 'EEXIST' || code === 'ENOTDIR') throw new AppError('NOT_A_FOLDER');
      throw err;
    }

    const saved: FileEntry[] = [];
    // Bytes já enviados neste pedido (todos os ficheiros), para aplicar a quota ao total.
    const counter = { bytes: 0 };
    for await (const part of parts) {
      const name = sanitizeName(part.filename);
      const temp = path.join(dir, `.${crypto.randomUUID()}${TEMP_SUFFIX}`);
      try {
        if (limit && limit.bytes !== Infinity) {
          // A quota é verificada ENQUANTO os dados chegam: nunca se escreve além do limite.
          await pipeline(
            part.file,
            byteLimiter(limit.bytes, limit.error, counter),
            fs.createWriteStream(temp),
          );
        } else {
          await pipeline(part.file, fs.createWriteStream(temp));
        }
        if (part.file.truncated) throw new AppError('FILE_TOO_LARGE', { details: { name } });
        // O nome final só é escolhido no fim, para reduzir colisões entre envios em paralelo.
        const finalPath = path.join(dir, uniqueName(dir, name));
        await fsp.rename(temp, finalPath);
        const entry = (await this.describe(base, finalPath))!;
        saved.push(entry);
        if (!ctx.external) this.tracker?.add(this.usageKey(ctx), entry.size ?? 0);
      } catch (err) {
        await fsp.rm(temp, { force: true });
        throw err;
      }
    }

    if (saved.length === 0) throw new AppError('NO_FILES_UPLOADED');
    return saved;
  }

  /** Informação de um ficheiro para o enviar ao cliente (download ou visualização). */
  async getFile(ctx: SpaceContext, relPath: string): Promise<FileToServe> {
    const base = await this.layout.rootOf(ctx);
    const absolutePath = resolveInside(base, relPath);
    const stat = await fsp.stat(absolutePath).catch((err: unknown) => {
      if (isMissing(err)) throw new AppError('FILE_NOT_FOUND');
      throw err;
    });
    if (!stat.isFile()) throw new AppError('NOT_A_FILE');

    const name = path.basename(absolutePath);
    return {
      absolutePath,
      name,
      size: stat.size,
      mimeType: mimeTypeFor(name),
      modifiedAt: stat.mtime,
    };
  }

  /**
   * Procura por nome em [relPath] e em todas as subpastas.
   * Cada palavra de [query] tem de aparecer no nome, sem distinguir maiúsculas nem
   * acentos ("ferias 2024" encontra "Férias de verão 2024"). Pára ao fim de [limit].
   */
  async search(
    ctx: SpaceContext,
    relPath: string,
    query: string,
    limit = SEARCH_LIMIT,
  ): Promise<{ entries: FileEntry[]; truncated: boolean }> {
    const base = await this.layout.rootOf(ctx);
    const start = resolveInside(base, relPath);
    const terms = normalizeForSearch(query).split(/\s+/).filter(Boolean);
    if (terms.length === 0) return { entries: [], truncated: false };

    const found: string[] = [];
    let truncated = false;
    // Percorre em largura: os resultados mais perto da pasta atual aparecem primeiro.
    const queue = [start];
    while (queue.length > 0 && !truncated) {
      const dir = queue.shift()!;
      const dirents = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
      for (const d of dirents) {
        if (d.name.endsWith(TEMP_SUFFIX) || !(d.isFile() || d.isDirectory())) continue;
        const full = path.join(dir, d.name);
        if (d.isDirectory()) queue.push(full);
        const name = normalizeForSearch(d.name);
        if (!terms.every((t) => name.includes(t))) continue;
        if (found.length >= limit) {
          truncated = true;
          break;
        }
        found.push(full);
      }
    }
    // Descreve os resultados todos de uma vez (em paralelo), pela mesma ordem.
    const described = await Promise.all(found.map((f) => this.describe(base, f)));
    return { entries: described.filter((e): e is FileEntry => e !== null), truncated };
  }

  /**
   * Muda o nome de um ficheiro ou pasta (fica na mesma pasta).
   * Permite mudar só maiúsculas/minúsculas ("foto.JPG" -> "foto.jpg"), mesmo no Windows.
   */
  async rename(ctx: SpaceContext, relPath: string, rawName: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const source = resolveInside(base, relPath);
    if (source === base) throw new AppError('CANNOT_RENAME_ROOT');
    if (!fs.existsSync(source)) throw new AppError('FILE_NOT_FOUND');

    const name = sanitizeName(rawName);
    const current = path.basename(source);
    if (name === current) return (await this.describe(base, source))!;

    const target = path.join(path.dirname(source), name);
    const onlyCaseChanges = name.toLowerCase() === current.toLowerCase();
    if (!onlyCaseChanges && fs.existsSync(target)) throw new AppError('ALREADY_EXISTS');
    await fsp.rename(source, target);
    return (await this.describe(base, target))!;
  }

  async createFolder(ctx: SpaceContext, parentPath: string, rawName: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const parent = resolveInside(base, parentPath);
    const parentStat = await fsp.stat(parent).catch(() => null);
    if (!parentStat) throw new AppError('FILE_NOT_FOUND');
    if (!parentStat.isDirectory()) throw new AppError('NOT_A_FOLDER');

    const folder = path.join(parent, sanitizeName(rawName));
    try {
      await fsp.mkdir(folder);
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'EEXIST') throw new AppError('ALREADY_EXISTS');
      throw err;
    }
    return (await this.describe(base, folder))!;
  }

  /**
   * Copia ou move [relPaths] (do espaço de [from]) para a pasta [toPath] do espaço [toSpace].
   * Valida tudo antes de mexer em algum. Nomes ocupados no destino ficam "nome (1)".
   * [limit] = quota disponível no destino (só conta o que passa a ocupar espaço novo).
   */
  async transfer(
    op: 'copy' | 'move',
    from: SpaceContext,
    relPaths: string[],
    toSpace: Space,
    toPath: string,
    limit?: UploadLimit,
  ): Promise<FileEntry[]> {
    const srcBase = await this.layout.rootOf(from);
    // Numa pasta partilhada (ou de um disco) só se copia/move lá dentro.
    const destBase =
      from.root !== undefined || from.external
        ? srcBase
        : await this.layout.spaceRoot(toSpace, from.userId);
    const destDir = resolveInside(destBase, toPath);
    const destStat = await fsp.stat(destDir).catch(() => null);
    if (!destStat) throw new AppError('FILE_NOT_FOUND', { details: { path: toPath } });
    if (!destStat.isDirectory()) throw new AppError('NOT_A_FOLDER');

    const sources = relPaths.map((rel) => {
      const src = resolveInside(srcBase, rel);
      if (src === srcBase)
        throw new AppError('INVALID_DESTINATION', {
          key: 'error.cannotMoveRoot',
        });
      if (!fs.existsSync(src)) throw new AppError('FILE_NOT_FOUND', { details: { path: rel } });
      // Uma pasta não pode ir para dentro dela própria.
      if (destDir === src || destDir.startsWith(src + path.sep)) {
        throw new AppError('INVALID_DESTINATION', {
          key: 'error.folderIntoItself',
          details: { path: rel },
        });
      }
      return src;
    });

    // Quota: copiar ocupa espaço novo; mover só se mudar de espaço.
    const changesSpace = from.space !== toSpace;
    if (limit && limit.bytes !== Infinity && (op === 'copy' || changesSpace)) {
      let needed = 0;
      for (const src of sources) needed += (await directoryUsageOrFile(src)).bytes;
      if (needed > limit.bytes) throw limit.error();
    }

    const result: FileEntry[] = [];
    for (const src of sources) {
      // Mover para a pasta onde já está: não faz nada.
      if (op === 'move' && !changesSpace && path.dirname(src) === destDir) {
        result.push((await this.describe(destBase, src))!);
        continue;
      }
      const dest = path.join(destDir, uniqueName(destDir, path.basename(src)));
      if (op === 'copy') {
        await fsp.cp(src, dest, { recursive: true, errorOnExist: true, force: false });
      } else {
        try {
          await fsp.rename(src, dest);
        } catch (err) {
          // Discos diferentes (pode acontecer no futuro com vários discos): copia e apaga.
          if ((err as NodeJS.ErrnoException).code !== 'EXDEV') throw err;
          await fsp.cp(src, dest, { recursive: true, errorOnExist: true, force: false });
          await fsp.rm(src, { recursive: true, force: true });
        }
      }
      result.push((await this.describe(destBase, dest))!);
    }

    this.tracker?.invalidate(this.usageKey(from));
    this.tracker?.invalidate(this.usageKey({ space: toSpace, userId: from.userId }));
    return result;
  }

  /** Apaga um ficheiro ou uma pasta (com tudo o que tiver dentro). */
  /**
   * O que vai num ZIP com [relPaths] (ficheiros e pastas, com tudo o que têm dentro).
   * Devolve também o nome sugerido: o da pasta/ficheiro, se for um só, senão "meu-cloud".
   * Os nomes dentro do ZIP começam no item escolhido (não revelam as pastas acima).
   */
  async zipItems(
    ctx: SpaceContext,
    relPaths: string[],
  ): Promise<{ name: string; items: ZipItem[] }> {
    const base = await this.layout.rootOf(ctx);
    const items: ZipItem[] = [];
    const add = (item: ZipItem) => {
      if (items.length >= ZIP_MAX_ITEMS) {
        throw new AppError('VALIDATION_ERROR', {
          key: 'error.zipTooManyItems',
          params: { max: ZIP_MAX_ITEMS },
        });
      }
      items.push(item);
    };
    const walk = async (absolute: string, name: string): Promise<void> => {
      const stat = await fsp.stat(absolute).catch(() => null);
      if (!stat) throw new AppError('FILE_NOT_FOUND', { details: { path: name } });
      if (stat.isFile()) return add({ name, absolute });
      add({ name: `${name}/`, absolute: null });
      for (const d of await fsp.readdir(absolute, { withFileTypes: true })) {
        if (d.name.endsWith(TEMP_SUFFIX)) continue; // envios a decorrer
        if (d.isFile() || d.isDirectory()) {
          await walk(path.join(absolute, d.name), `${name}/${d.name}`);
        }
      }
    };
    const used = new Set<string>();
    for (const rel of relPaths) {
      const absolute = resolveInside(base, rel);
      if (absolute === base) throw new AppError('INVALID_PATH');
      let top = path.basename(absolute);
      // Dois itens com o mesmo nome (de pastas diferentes): "nome (1)".
      for (let i = 1; used.has(top); i++) top = `${path.basename(absolute)} (${i})`;
      used.add(top);
      await walk(absolute, top);
    }
    const single = relPaths.length === 1 ? path.basename(resolveInside(base, relPaths[0]!)) : null;
    return { name: single ?? 'meu-cloud', items };
  }

  /**
   * Os ficheiros modificados (ou enviados) há menos tempo, em todo o espaço. Percorre o
   * disco (como a pesquisa) e fica com os [limit] mais recentes.
   */
  async recent(ctx: SpaceContext, limit = RECENT_LIMIT): Promise<FileEntry[]> {
    const base = await this.layout.rootOf(ctx);
    const files: { full: string; mtime: number }[] = [];
    const queue = [base];
    while (queue.length > 0 && files.length < RECENT_MAX_SCANNED) {
      const dir = queue.shift()!;
      const dirents = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
      const inDir: string[] = [];
      for (const d of dirents) {
        if (d.name.endsWith(TEMP_SUFFIX)) continue;
        const full = path.join(dir, d.name);
        if (d.isDirectory()) queue.push(full);
        else if (d.isFile()) inDir.push(full);
      }
      // As datas dos ficheiros de uma pasta leem-se em paralelo (não um a um).
      const stats = await Promise.all(inDir.map((f) => fsp.stat(f).catch(() => null)));
      stats.forEach((stat, i) => {
        if (stat) files.push({ full: inDir[i]!, mtime: stat.mtimeMs });
      });
    }
    files.sort((a, b) => b.mtime - a.mtime);
    const entries = await Promise.all(
      files.slice(0, limit).map((f) => this.describe(base, f.full)),
    );
    return entries.filter((e): e is FileEntry => e !== null);
  }

  /** Descreve [relPath] se existir (`null` se não). Para os favoritos. */
  async find(ctx: SpaceContext, relPath: string): Promise<FileEntry | null> {
    const base = await this.layout.rootOf(ctx);
    return this.describe(base, resolveInside(base, relPath));
  }

  async remove(ctx: SpaceContext, relPath: string): Promise<void> {
    const base = await this.layout.rootOf(ctx);
    const target = resolveInside(base, relPath);
    if (target === base) throw new AppError('CANNOT_DELETE_ROOT');
    if (!fs.existsSync(target)) throw new AppError('FILE_NOT_FOUND');
    await fsp.rm(target, { recursive: true, force: true });
    this.tracker?.invalidate(this.usageKey(ctx));
  }

  /** Entrada de um ficheiro que já está dentro do espaço (ex.: envio acabado de concluir). */
  async describeEntry(ctx: SpaceContext, absolute: string): Promise<FileEntry> {
    const base = await this.layout.rootOf(ctx);
    const entry = await this.describe(base, absolute);
    if (!entry) throw new AppError('FILE_NOT_FOUND');
    return entry;
  }

  private async describe(base: string, absolute: string): Promise<FileEntry | null> {
    const stat = await fsp.stat(absolute).catch(() => null);
    if (!stat) return null; // apagado entretanto
    const name = path.basename(absolute);
    const isDir = stat.isDirectory();
    const itemCount = isDir
      ? (await fsp.readdir(absolute).catch(() => [])).filter((n) => !n.endsWith(TEMP_SUFFIX)).length
      : null;
    return {
      name,
      path: toRelative(base, absolute),
      type: isDir ? 'folder' : 'file',
      size: isDir ? null : stat.size,
      itemCount,
      mimeType: isDir ? null : mimeTypeFor(name),
      modifiedAt: stat.mtime.toISOString(),
    };
  }
}

/** Espaço ocupado por um ficheiro ou por uma pasta inteira. */
async function directoryUsageOrFile(target: string): Promise<{ bytes: number }> {
  const stat = await fsp.stat(target);
  return stat.isDirectory() ? directoryUsage(target) : { bytes: stat.size };
}
