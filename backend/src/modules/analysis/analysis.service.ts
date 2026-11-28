import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Bytes lidos do início de cada ficheiro na 2.ª passagem dos duplicados. */
const HEAD_BYTES = 64 * 1024;
/** Quantos ficheiros em cada lista (maiores, mais antigos). */
const TOP = 50;

export type FileKind = 'image' | 'video' | 'audio' | 'document' | 'archive' | 'other';

const KINDS: Record<string, FileKind> = {};
const add = (kind: FileKind, exts: string) => {
  for (const e of exts.split(' ')) KINDS[e] = kind;
};
add('image', 'jpg jpeg png gif webp heic heif bmp tif tiff raw cr2 nef arw dng svg');
add('video', 'mp4 mov m4v mkv avi webm wmv 3gp mts m2ts');
add('audio', 'mp3 m4a aac flac wav ogg opus wma');
add('document', 'pdf doc docx xls xlsx ppt pptx odt ods odp txt md rtf csv epub');
add('archive', 'zip rar 7z tar gz tgz bz2 xz iso dmg');

export function kindOf(name: string): FileKind {
  return KINDS[path.extname(name).slice(1).toLowerCase()] ?? 'other';
}

export interface AnalyzedFile {
  path: string;
  size: number;
  modifiedAt: string;
}

export interface DuplicateGroup {
  size: number;
  /** Espaço que se ganha a ficar só com um (tamanho × (cópias − 1)). */
  wastedBytes: number;
  /** Do mais antigo para o mais recente: o primeiro é o "original" mais provável. */
  files: AnalyzedFile[];
}

export interface AnalysisResult {
  totalBytes: number;
  totalFiles: number;
  byKind: Record<FileKind, { bytes: number; files: number }>;
  largest: AnalyzedFile[];
  oldest: AnalyzedFile[];
  duplicates: DuplicateGroup[];
  /** Total dos duplicados que se podiam apagar. */
  duplicateBytes: number;
  finishedAt: string;
}

export interface AnalysisStatus {
  state: 'idle' | 'scanning' | 'hashing' | 'done' | 'failed';
  scannedFiles: number;
  /** Duplicados: quantos bytes já foram comparados de quantos é preciso. */
  hashedBytes: number;
  bytesToHash: number;
  error: string | null;
  result: AnalysisResult | null;
}

interface Job {
  status: AnalysisStatus;
  /** Tamanho de cada pasta (caminho relativo → bytes e ficheiros), para ir entrando nelas. */
  folders: Map<string, { bytes: number; files: number }>;
}

const emptyKinds = (): AnalysisResult['byKind'] => ({
  image: { bytes: 0, files: 0 },
  video: { bytes: 0, files: 0 },
  audio: { bytes: 0, files: 0 },
  document: { bytes: 0, files: 0 },
  archive: { bytes: 0, files: 0 },
  other: { bytes: 0, files: 0 },
});

/**
 * Análise de espaço de um espaço (pessoal, partilhado, pasta partilhada ou pasta de disco):
 * o que ocupa mais, por tipo, os maiores e os mais antigos, e os ficheiros duplicados.
 *
 * Duplicados em três passagens, para não ler tudo: só ficheiros com o MESMO tamanho podem
 * ser iguais; desses, compara-se o início (64 KB); só os que coincidem são lidos por inteiro
 * (SHA-256). Corre em segundo plano; a app vai perguntando como vai.
 */
export class AnalysisService {
  private readonly layout: StorageLayout;
  private readonly jobs = new Map<string, Job>();

  constructor(layout: StorageLayout) {
    this.layout = layout;
  }

  /** Cada espaço tem a sua análise (o pessoal de cada pessoa, cada pasta partilhada...). */
  static keyOf(ctx: SpaceContext): string {
    if (ctx.external) return `external:${ctx.external.id}`;
    if (ctx.root !== undefined) return `share:${ctx.userId}:${ctx.root}`;
    return ctx.space === 'shared' ? 'shared' : `personal:${ctx.userId}`;
  }

  status(ctx: SpaceContext): AnalysisStatus {
    return this.jobs.get(AnalysisService.keyOf(ctx))?.status ?? idle();
  }

  /** Começa (ou recomeça) a análise. Se já estiver a correr, devolve o estado atual. */
  async start(ctx: SpaceContext): Promise<AnalysisStatus> {
    const key = AnalysisService.keyOf(ctx);
    const current = this.jobs.get(key);
    if (current && (current.status.state === 'scanning' || current.status.state === 'hashing')) {
      return current.status;
    }
    const base = await this.layout.rootOf(ctx);
    const job: Job = { status: { ...idle(), state: 'scanning' }, folders: new Map() };
    this.jobs.set(key, job);
    void this.run(job, base);
    return job.status;
  }

  /** Subpastas diretas de [relPath] com o tamanho de cada (da última análise). */
  folders(ctx: SpaceContext, relPath: string): { path: string; bytes: number; files: number }[] {
    const job = this.jobs.get(AnalysisService.keyOf(ctx));
    if (!job) return [];
    const prefix = relPath ? `${relPath}/` : '';
    const out: { path: string; bytes: number; files: number }[] = [];
    for (const [folder, usage] of job.folders) {
      if (!folder || !folder.startsWith(prefix)) continue;
      if (folder.slice(prefix.length).includes('/')) continue;
      out.push({ path: folder, ...usage });
    }
    return out.sort((a, b) => b.bytes - a.bytes);
  }

  private async run(job: Job, base: string): Promise<void> {
    const status = job.status;
    try {
      const files: AnalyzedFile[] = [];
      const byKind = emptyKinds();
      await this.walk(base, base, async (rel, stat) => {
        files.push({ path: rel, size: stat.size, modifiedAt: stat.mtime.toISOString() });
        const kind = byKind[kindOf(rel)];
        kind.bytes += stat.size;
        kind.files++;
        // Soma o ficheiro a todas as pastas acima dele (incluindo a raiz, "").
        let dir = path.posix.dirname(rel);
        for (;;) {
          const key = dir === '.' ? '' : dir;
          const usage = job.folders.get(key) ?? { bytes: 0, files: 0 };
          usage.bytes += stat.size;
          usage.files++;
          job.folders.set(key, usage);
          if (key === '') break;
          dir = path.posix.dirname(dir);
        }
        status.scannedFiles++;
      });

      status.state = 'hashing';
      const duplicates = await this.findDuplicates(base, files, status);
      const totalBytes = files.reduce((s, f) => s + f.size, 0);
      status.result = {
        totalBytes,
        totalFiles: files.length,
        byKind,
        largest: [...files].sort((a, b) => b.size - a.size).slice(0, TOP),
        oldest: [...files].sort((a, b) => a.modifiedAt.localeCompare(b.modifiedAt)).slice(0, TOP),
        duplicates,
        duplicateBytes: duplicates.reduce((s, g) => s + g.wastedBytes, 0),
        finishedAt: new Date().toISOString(),
      };
      status.state = 'done';
    } catch (err) {
      status.state = 'failed';
      status.error = err instanceof Error ? err.message : String(err);
    }
  }

  private async walk(
    base: string,
    dir: string,
    onFile: (rel: string, stat: fs.Stats) => Promise<void>,
  ): Promise<void> {
    const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
    for (const entry of entries) {
      const full = path.join(dir, entry.name);
      // Envios a meio e atalhos (podiam apontar para fora) ficam de fora.
      if (entry.isSymbolicLink() || entry.name.endsWith('.part')) continue;
      if (entry.isDirectory()) {
        await this.walk(base, full, onFile);
      } else if (entry.isFile()) {
        const stat = await fsp.stat(full).catch(() => null);
        if (stat) await onFile(path.relative(base, full).split(path.sep).join('/'), stat);
      }
    }
  }

  private async findDuplicates(
    base: string,
    files: AnalyzedFile[],
    status: AnalysisStatus,
  ): Promise<DuplicateGroup[]> {
    // 1) Mesmo tamanho (ficheiros vazios não contam: são "iguais" mas não ocupam nada).
    const bySize = groupBy(
      files.filter((f) => f.size > 0),
      (f) => String(f.size),
    );
    const sameSize = [...bySize.values()].filter((g) => g.length > 1);
    status.bytesToHash = sameSize.reduce(
      (s, g) => s + g.reduce((t, f) => t + Math.min(f.size, HEAD_BYTES), 0),
      0,
    );

    const groups: DuplicateGroup[] = [];
    for (const candidates of sameSize) {
      // 2) Mesmo início.
      const byHead = new Map<string, AnalyzedFile[]>();
      for (const f of candidates) {
        const head = await hashFile(path.join(base, f.path), HEAD_BYTES).catch(() => null);
        status.hashedBytes += Math.min(f.size, HEAD_BYTES);
        if (!head) continue;
        byHead.set(head, [...(byHead.get(head) ?? []), f]);
      }
      for (const sameHead of byHead.values()) {
        if (sameHead.length < 2) continue;
        // 3) Mesmo conteúdo todo (ficheiros pequenos já foram lidos por inteiro no passo 2).
        const byFull =
          sameHead[0]!.size <= HEAD_BYTES
            ? new Map([['all', sameHead]])
            : await this.groupByFullHash(base, sameHead, status);
        for (const same of byFull.values()) {
          if (same.length < 2) continue;
          const sorted = [...same].sort((a, b) => a.modifiedAt.localeCompare(b.modifiedAt));
          groups.push({
            size: same[0]!.size,
            wastedBytes: same[0]!.size * (same.length - 1),
            files: sorted,
          });
        }
      }
    }
    return groups.sort((a, b) => b.wastedBytes - a.wastedBytes);
  }

  private async groupByFullHash(
    base: string,
    files: AnalyzedFile[],
    status: AnalysisStatus,
  ): Promise<Map<string, AnalyzedFile[]>> {
    status.bytesToHash += files.reduce((s, f) => s + f.size, 0);
    const out = new Map<string, AnalyzedFile[]>();
    for (const f of files) {
      const hash = await hashFile(path.join(base, f.path)).catch(() => null);
      status.hashedBytes += f.size;
      if (hash) out.set(hash, [...(out.get(hash) ?? []), f]);
    }
    return out;
  }
}

function idle(): AnalysisStatus {
  return {
    state: 'idle',
    scannedFiles: 0,
    hashedBytes: 0,
    bytesToHash: 0,
    error: null,
    result: null,
  };
}

function groupBy<T>(items: T[], key: (item: T) => string): Map<string, T[]> {
  const out = new Map<string, T[]>();
  for (const item of items) {
    const k = key(item);
    const list = out.get(k);
    if (list) list.push(item);
    else out.set(k, [item]);
  }
  return out;
}

/** SHA-256 do ficheiro (ou só dos primeiros [limit] bytes), sem o carregar para a memória. */
export function hashFile(file: string, limit?: number): Promise<string> {
  return new Promise((resolve, reject) => {
    const hash = crypto.createHash('sha256');
    const stream = fs.createReadStream(file, limit ? { start: 0, end: limit - 1 } : {});
    stream.on('data', (chunk) => hash.update(chunk));
    stream.on('error', reject);
    stream.on('end', () => resolve(hash.digest('hex')));
  });
}
