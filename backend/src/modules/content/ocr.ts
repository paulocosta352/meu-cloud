import { execFile } from 'node:child_process';
import path from 'node:path';

/** Imagens que o tesseract lê (através da biblioteca leptonica). HEIC não. */
const OCR_EXTS = new Set(['jpg', 'jpeg', 'png', 'tif', 'tiff', 'bmp', 'webp']);
/** Imagens maiores do que isto não passam pelo OCR (fotos RAW, panorâmicas enormes). */
export const MAX_OCR_BYTES = 20 * 1024 * 1024;
/** Uma imagem que demore mais do que isto fica sem texto (não prende a indexação). */
const OCR_TIMEOUT_MS = 60_000;
/** As línguas que se pedem, se estiverem instaladas (por esta ordem). */
const WANTED_LANGS = ['por', 'eng'];

export function isOcrImage(name: string): boolean {
  return OCR_EXTS.has(path.extname(name).slice(1).toLowerCase());
}

/** Corre um programa e devolve stdout + stderr (sem shell: o nome do ficheiro vai tal como está). */
export type Runner = (
  cmd: string,
  args: string[],
  timeoutMs: number,
) => Promise<{ stdout: string; stderr: string }>;

const defaultRunner: Runner = (cmd, args, timeoutMs) =>
  new Promise((resolve, reject) => {
    execFile(
      cmd,
      args,
      { timeout: timeoutMs, maxBuffer: 16 * 1024 * 1024, windowsHide: true, encoding: 'utf8' },
      (err, stdout, stderr) => (err ? reject(err) : resolve({ stdout, stderr })),
    );
  });

/** Texto das imagens (fotos de documentos, digitalizações, capturas de ecrã). */
export interface Ocr {
  /** O programa está instalado? (perguntado uma vez; `recheck` volta a ver) */
  available(): Promise<boolean>;
  /** Esquece o que se viu (antes de cada atualização do índice). */
  recheck?(): void;
  /** O texto da imagem; '' se não tiver texto, falhar ou demorar demasiado. */
  read(file: string): Promise<string>;
}

/**
 * OCR com o `tesseract`, se estiver instalado (é opcional: sem ele, as imagens só se encontram
 * pelo nome). Português e inglês quando os dois idiomas estão instalados.
 */
export class TesseractOcr implements Ocr {
  private readonly bin: string;
  private readonly run: Runner;
  private langs: Promise<string[] | null> | null = null;

  constructor(bin = 'tesseract', run: Runner = defaultRunner) {
    this.bin = bin;
    this.run = run;
  }

  /** As línguas a usar, ou `null` se o programa não existir. */
  private detect(): Promise<string[] | null> {
    this.langs ??= (async () => {
      try {
        // Versões antigas escrevem a lista no stderr; as novas no stdout.
        const { stdout, stderr } = await this.run(this.bin, ['--list-langs'], 10_000);
        const installed = `${stdout}\n${stderr}`
          .split(/\r?\n/)
          .map((l) => l.trim())
          .filter((l) => /^[a-z_]{3,}$/i.test(l) && l !== 'osd');
        const chosen = WANTED_LANGS.filter((l) => installed.includes(l));
        return chosen.length > 0 ? chosen : installed.slice(0, 1);
      } catch {
        return null;
      }
    })();
    return this.langs;
  }

  /** Esquece o que se viu (ex.: o tesseract foi instalado com o servidor ligado). */
  recheck(): void {
    this.langs = null;
  }

  async available(): Promise<boolean> {
    return (await this.detect()) !== null;
  }

  async read(file: string): Promise<string> {
    const langs = await this.detect();
    if (!langs) return '';
    const args = [file, 'stdout'];
    if (langs.length > 0) args.push('-l', langs.join('+'));
    try {
      const { stdout } = await this.run(this.bin, args, OCR_TIMEOUT_MS);
      return stdout.replace(/\f/g, '\n').trim();
    } catch {
      return '';
    }
  }
}
