import { execFile } from 'node:child_process';
import path from 'node:path';

/** Images tesseract can read (via the leptonica library). Not HEIC. */
const OCR_EXTS = new Set(['jpg', 'jpeg', 'png', 'tif', 'tiff', 'bmp', 'webp']);
/** Images larger than this skip OCR (RAW photos, huge panoramas). */
export const MAX_OCR_BYTES = 20 * 1024 * 1024;
/** An image taking longer than this gets no text (doesn't stall indexing). */
const OCR_TIMEOUT_MS = 60_000;
/** Languages requested, if installed (in this order). */
const WANTED_LANGS = ['por', 'eng'];

export function isOcrImage(name: string): boolean {
  return OCR_EXTS.has(path.extname(name).slice(1).toLowerCase());
}

/** Runs a program and returns stdout + stderr (no shell: the file name is passed as-is). */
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

/** Text from images (photos of documents, scans, screenshots). */
export interface Ocr {
  /** Is the program installed? (asked once; `recheck` looks again) */
  available(): Promise<boolean>;
  /** Forgets what was detected (before each index update). */
  recheck?(): void;
  /** The image's text; '' if it has none, fails or takes too long. */
  read(file: string): Promise<string>;
}

/**
 * OCR with `tesseract`, if installed (it's optional: without it, images are only found
 * by name). Portuguese and English when both languages are installed.
 */
export class TesseractOcr implements Ocr {
  private readonly bin: string;
  private readonly run: Runner;
  private langs: Promise<string[] | null> | null = null;

  constructor(bin = 'tesseract', run: Runner = defaultRunner) {
    this.bin = bin;
    this.run = run;
  }

  /** The languages to use, or `null` if the program doesn't exist. */
  private detect(): Promise<string[] | null> {
    this.langs ??= (async () => {
      try {
        // Older versions print the list to stderr; newer ones to stdout.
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

  /** Forgets what was detected (e.g. tesseract was installed while the server was running). */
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
