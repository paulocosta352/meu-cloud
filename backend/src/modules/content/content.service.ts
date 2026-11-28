import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';

/** Ficheiros maiores do que isto não são lidos (o texto útil de um documento é pequeno). */
const MAX_FILE_BYTES = 50 * 1024 * 1024;
/** Texto guardado por ficheiro (o resto não entra no índice). */
const MAX_TEXT_CHARS = 2_000_000;

const TEXT_EXTS = new Set(['txt', 'md', 'markdown', 'csv', 'log', 'json', 'xml', 'html', 'htm']);
const SUPPORTED = new Set([...TEXT_EXTS, 'pdf', 'docx']);

/** Tem texto que se possa procurar? */
export function isSearchable(name: string): boolean {
  return SUPPORTED.has(path.extname(name).slice(1).toLowerCase());
}

/** O texto de um documento (PDF, Word .docx ou texto simples). Sem texto, devolve ''. */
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
      const mammoth = await import('mammoth');
      const { value } = await mammoth.extractRawText({ path: file });
      return value;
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
 * Pesquisa dentro dos ficheiros: o texto de PDFs, documentos Word e ficheiros de texto vai
 * para um índice FTS5 do SQLite (acentos ignorados: "ferias" encontra "férias"). Atualiza-se
 * por diferença, como as fotos: só se volta a ler o que mudou (tamanho ou data).
 */
export class ContentSearchService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly jobs = new Map<string, ContentStatus>();

  constructor(db: Database, layout: StorageLayout) {
    this.db = db;
    this.layout = layout;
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
      const known = new Map<string, { size: number; mtime: string }>();
      for (const r of this.db
        .prepare('SELECT path, size, mtime FROM content_files WHERE space = ? AND owner_id = ?')
        .all(ctx.space, owner) as { path: string; size: number; mtime: string }[]) {
        known.set(r.path, { size: r.size, mtime: r.mtime });
      }
      const seen = new Set<string>();
      const walk = async (dir: string): Promise<void> => {
        const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
        for (const entry of entries) {
          const full = path.join(dir, entry.name);
          if (entry.isSymbolicLink() || entry.name.endsWith('.part')) continue;
          if (entry.isDirectory()) {
            await walk(full);
            continue;
          }
          if (!entry.isFile() || !isSearchable(entry.name)) continue;
          const stat = await fsp.stat(full).catch(() => null);
          if (!stat || stat.size > MAX_FILE_BYTES) continue;
          status.scannedFiles++;
          const rel = path.relative(base, full).split(path.sep).join('/');
          seen.add(rel);
          const mtime = stat.mtime.toISOString();
          const before = known.get(rel);
          if (before && before.size === stat.size && before.mtime === mtime) continue;
          const text = (await extractText(full)).slice(0, MAX_TEXT_CHARS);
          this.put(ctx.space, owner, rel, stat.size, mtime, text);
        }
      };
      await walk(base);
      for (const p of known.keys()) if (!seen.has(p)) this.drop(ctx.space, owner, p);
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
