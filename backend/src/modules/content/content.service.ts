import type JSZip from 'jszip';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { transaction, type Database } from '../../database/database.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';
import { isOcrImage, MAX_OCR_BYTES, type Ocr } from './ocr.ts';

/** Ficheiros gravados por transação ao indexar. */
const WRITE_BATCH = 100;

/** Ficheiros maiores do que isto não são lidos (o texto útil de um documento é pequeno). */
const MAX_FILE_BYTES = 50 * 1024 * 1024;
/** Texto guardado por ficheiro (o resto não entra no índice). */
const MAX_TEXT_CHARS = 2_000_000;
/**
 * Máximo que se descomprime de um documento ZIP (docx, xlsx, pptx, odt...). Um ficheiro
 * pequeno pode descomprimir para dezenas de GB (uma "bomba zip") e deitar o servidor abaixo.
 */
export const MAX_UNZIPPED_BYTES = 64 * 1024 * 1024;

type Zip = JSZip;
type ZipEntry = JSZip.JSZipObject;

interface ZipStream {
  on(event: 'data', cb: (chunk: Uint8Array) => void): ZipStream;
  on(event: 'error', cb: (err: unknown) => void): ZipStream;
  on(event: 'end', cb: () => void): ZipStream;
  pause(): ZipStream;
  resume(): ZipStream;
}

class ZipTooBigError extends Error {}

async function loadZip(buffer: Buffer): Promise<Zip> {
  const { default: JSZip } = await import('jszip');
  return JSZip.loadAsync(buffer);
}

/**
 * Descomprime uma entrada aos bocados, a contar os bytes REAIS (o tamanho declarado no
 * ZIP pode mentir). Passado o orçamento, para e lança ZipTooBigError.
 * Com `keep: false` só conta (não guarda nada em memória).
 */
function readZipEntry(entry: ZipEntry, budget: { left: number }, keep: boolean): Promise<string> {
  return new Promise((resolve, reject) => {
    const chunks: Uint8Array[] = [];
    // internalStream existe no JSZip 3 mas não está nos tipos.
    const stream = (
      entry as ZipEntry & { internalStream(type: 'uint8array'): ZipStream }
    ).internalStream('uint8array');
    stream
      .on('data', (chunk: Uint8Array) => {
        budget.left -= chunk.length;
        if (budget.left < 0) {
          stream.pause();
          reject(new ZipTooBigError(entry.name));
          return;
        }
        if (keep) chunks.push(chunk);
      })
      .on('error', reject)
      .on('end', () => resolve(keep ? Buffer.concat(chunks).toString('utf8') : ''))
      .resume();
  });
}

const TEXT_EXTS = new Set(['txt', 'md', 'markdown', 'csv', 'log', 'json', 'xml', 'html', 'htm']);
/** Documentos que são um ZIP com XML: o texto está em ficheiros XML conhecidos lá dentro. */
const ZIP_XML: Record<string, RegExp> = {
  // Excel: textos partilhados e textos escritos na própria célula.
  xlsx: /^xl\/(sharedStrings\.xml|worksheets\/sheet\d+\.xml)$/,
  // PowerPoint: diapositivos e notas.
  pptx: /^ppt\/(slides\/slide\d+\.xml|notesSlides\/notesSlide\d+\.xml)$/,
  // LibreOffice / OpenDocument (texto, folha de cálculo, apresentação).
  odt: /^content\.xml$/,
  ods: /^content\.xml$/,
  odp: /^content\.xml$/,
};
const SUPPORTED = new Set([...TEXT_EXTS, 'pdf', 'docx', ...Object.keys(ZIP_XML)]);

/** Tira as etiquetas de um XML e desfaz as entidades (&amp; → &). */
export function xmlText(xml: string): string {
  return xml
    .replace(/<(\/(a:p|w:p|text:p|text:h|si|row)|a:br|text:line-break)[^>]*>/g, '\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#(\d+);/g, (_, n: string) => String.fromCodePoint(Number(n)))
    .replace(/&amp;/g, '&')
    .replace(/[ \t]+/g, ' ')
    .replace(/\n\s*/g, '\n')
    .trim();
}

/** Tem texto que se possa procurar? */
export function isSearchable(name: string): boolean {
  return SUPPORTED.has(path.extname(name).slice(1).toLowerCase());
}

/**
 * O texto de um documento (PDF, Word, Excel, PowerPoint, LibreOffice ou texto simples).
 * Sem texto, devolve ''.
 */
export async function extractText(file: string): Promise<string> {
  const ext = path.extname(file).slice(1).toLowerCase();
  try {
    if (TEXT_EXTS.has(ext)) {
      const text = await fsp.readFile(file, 'utf8');
      return ext === 'html' || ext === 'htm' ? text.replace(/<[^>]*>/g, ' ') : text;
    }
    if (ext === 'pdf') {
      const { extractText: pdfText, getDocumentProxy } = await import('unpdf');
      const pdf = await getDocumentProxy(new Uint8Array(await fsp.readFile(file)));
      const { text } = await pdfText(pdf, { mergePages: true });
      return text;
    }
    if (ext === 'docx') {
      // O mammoth descomprime tudo sem limite: confirma-se primeiro que não é uma "bomba".
      const buffer = await fsp.readFile(file);
      const zip = await loadZip(buffer);
      const budget = { left: MAX_UNZIPPED_BYTES };
      for (const entry of Object.values(zip.files)) {
        if (!entry.dir) await readZipEntry(entry, budget, false);
      }
      const mammoth = await import('mammoth');
      const { value } = await mammoth.extractRawText({ buffer });
      return value;
    }
    const wanted = ZIP_XML[ext];
    if (wanted) {
      const zip = await loadZip(await fsp.readFile(file));
      // Por ordem natural (slide2 antes de slide10).
      const names = Object.keys(zip.files)
        .filter((n) => wanted.test(n))
        .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
      const budget = { left: MAX_UNZIPPED_BYTES };
      const parts: string[] = [];
      for (const n of names) parts.push(xmlText(await readZipEntry(zip.files[n]!, budget, true)));
      return parts.join('\n');
    }
  } catch {
    // Ficheiro estragado ou protegido: fica sem texto (aparece só pelo nome).
  }
  return '';
}

export interface ContentHit {
  path: string;
  name: string;
  /** Excerto com as palavras encontradas entre « e ». */
  snippet: string;
}

export interface ContentStatus {
  state: 'idle' | 'scanning' | 'done' | 'failed';
  scannedFiles: number;
  indexed: number;
  error: string | null;
}

/** Palavras da pesquisa → expressão FTS5 segura (cada palavra entre aspas, e prefixo). */
export function toFtsQuery(q: string): string | null {
  const words = q
    .split(/\s+/)
    .map((w) => w.replace(/["*^():]/g, '').trim())
    .filter((w) => w.length > 0)
    .slice(0, 10);
  if (words.length === 0) return null;
  return words.map((w) => `"${w}"*`).join(' ');
}

/**
 * Pesquisa dentro dos ficheiros: o texto de PDFs, documentos Word e ficheiros de texto (e das
 * imagens, por OCR, se o tesseract estiver instalado) vai
 * para um índice FTS5 do SQLite (acentos ignorados: "ferias" encontra "férias"). Atualiza-se
 * por diferença, como as fotos: só se volta a ler o que mudou (tamanho ou data).
 */
export class ContentSearchService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly jobs = new Map<string, ContentStatus>();
  /** OCR das imagens (opcional: só se o tesseract estiver instalado). */
  private readonly ocr: Ocr | null;

  constructor(db: Database, layout: StorageLayout, ocr: Ocr | null = null) {
    this.db = db;
    this.layout = layout;
    this.ocr = ocr;
  }

  private static owner(ctx: { space: Space; userId: number }): number {
    return ctx.space === 'shared' ? 0 : ctx.userId;
  }

  private static key(ctx: { space: Space; userId: number }): string {
    return `${ctx.space}:${ContentSearchService.owner(ctx)}`;
  }

  status(ctx: SpaceContext): ContentStatus {
    return (
      this.jobs.get(ContentSearchService.key(ctx)) ?? {
        state: 'idle',
        scannedFiles: 0,
        indexed: this.count(ctx),
        error: null,
      }
    );
  }

  /** Atualiza o índice em segundo plano (se já estiver a correr, devolve o estado atual). */
  async scan(ctx: SpaceContext): Promise<ContentStatus> {
    const key = ContentSearchService.key(ctx);
    const current = this.jobs.get(key);
    if (current?.state === 'scanning') return current;
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const status: ContentStatus = {
      state: 'scanning',
      scannedFiles: 0,
      indexed: this.count(ctx),
      error: null,
    };
    this.jobs.set(key, status);
    void this.run(ctx, base, status);
    return status;
  }

  /**
   * Ficheiros cujo texto tem todas as palavras de [q] (a última pode estar a meio: "relat"
   * encontra "relatório"). Dentro de [folder] e subpastas; os melhores primeiro.
   */
  search(ctx: SpaceContext, q: string, folder = '', limit = 50): ContentHit[] {
    const fts = toFtsQuery(q);
    if (!fts) return [];
    const prefix = folder ? `${folder}/%` : '%';
    const rows = this.db
      .prepare(
        `SELECT path, snippet(content_fts, 3, '«', '»', '…', 12) AS snippet
           FROM content_fts
          WHERE content_fts MATCH ? AND space = ? AND owner_id = ? AND path LIKE ?
          ORDER BY rank LIMIT ?`,
      )
      .all(fts, ctx.space, ContentSearchService.owner(ctx), prefix, limit) as {
      path: string;
      snippet: string;
    }[];
    return rows.map((r) => ({
      path: r.path,
      name: path.posix.basename(r.path),
      snippet: r.snippet.replace(/\s+/g, ' ').trim(),
    }));
  }

  private count(ctx: { space: Space; userId: number }): number {
    return (
      this.db
        .prepare('SELECT COUNT(*) AS n FROM content_files WHERE space = ? AND owner_id = ?')
        .get(ctx.space, ContentSearchService.owner(ctx)) as { n: number }
    ).n;
  }

  private async run(ctx: SpaceContext, base: string, status: ContentStatus): Promise<void> {
    const owner = ContentSearchService.owner(ctx);
    try {
      // Imagens só com o tesseract instalado. Se for instalado (ou desinstalado) depois, a
      // próxima atualização dá por isso: as imagens entram (ou saem) do índice.
      this.ocr?.recheck?.();
      const ocr = this.ocr && (await this.ocr.available()) ? this.ocr : null;
      const known = new Map<string, { size: number; mtime: string }>();
      for (const r of this.db
        .prepare('SELECT path, size, mtime FROM content_files WHERE space = ? AND owner_id = ?')
        .all(ctx.space, owner) as { path: string; size: number; mtime: string }[]) {
        known.set(r.path, { size: r.size, mtime: r.mtime });
      }
      const seen = new Set<string>();
      // Gravado em lotes, cada lote numa transação (um commit por lote, não por ficheiro).
      type Pending = { rel: string; size: number; mtime: string; text: string };
      let pending: Pending[] = [];
      const flush = () => {
        if (pending.length === 0) return;
        const batch = pending;
        pending = [];
        transaction(this.db, () => {
          for (const f of batch) this.put(ctx.space, owner, f.rel, f.size, f.mtime, f.text);
        });
      };
      const walk = async (dir: string): Promise<void> => {
        const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
        for (const entry of entries) {
          const full = path.join(dir, entry.name);
          if (entry.isSymbolicLink() || entry.name.endsWith('.part')) continue;
          if (entry.isDirectory()) {
            await walk(full);
            continue;
          }
          if (!entry.isFile()) continue;
          const image = ocr !== null && isOcrImage(entry.name);
          if (!image && !isSearchable(entry.name)) continue;
          const stat = await fsp.stat(full).catch(() => null);
          if (!stat || stat.size > (image ? MAX_OCR_BYTES : MAX_FILE_BYTES)) continue;
          status.scannedFiles++;
          const rel = path.relative(base, full).split(path.sep).join('/');
          seen.add(rel);
          const mtime = stat.mtime.toISOString();
          const before = known.get(rel);
          if (before && before.size === stat.size && before.mtime === mtime) continue;
          // Guarda-se mesmo sem texto (uma foto de férias): assim não se volta a ler.
          const text = (image ? await ocr.read(full) : await extractText(full)).slice(
            0,
            MAX_TEXT_CHARS,
          );
          pending.push({ rel, size: stat.size, mtime, text });
          if (pending.length >= WRITE_BATCH) flush();
        }
      };
      await walk(base);
      flush();
      transaction(this.db, () => {
        for (const p of known.keys()) if (!seen.has(p)) this.drop(ctx.space, owner, p);
      });
      status.indexed = this.count(ctx);
      status.state = 'done';
    } catch (err) {
      status.state = 'failed';
      status.error = err instanceof Error ? err.message : String(err);
    }
  }

  private put(space: Space, owner: number, rel: string, size: number, mtime: string, text: string) {
    this.drop(space, owner, rel);
    this.db
      .prepare(
        'INSERT INTO content_files (space, owner_id, path, size, mtime) VALUES (?, ?, ?, ?, ?)',
      )
      .run(space, owner, rel, size, mtime);
    this.db
      .prepare('INSERT INTO content_fts (space, owner_id, path, body) VALUES (?, ?, ?, ?)')
      .run(space, owner, rel, text);
  }

  private drop(space: Space, owner: number, rel: string) {
    this.db
      .prepare('DELETE FROM content_files WHERE space = ? AND owner_id = ? AND path = ?')
      .run(space, owner, rel);
    this.db
      .prepare('DELETE FROM content_fts WHERE space = ? AND owner_id = ? AND path = ?')
      .run(space, owner, rel);
  }
}
