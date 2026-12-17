import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { FileToServe } from './files.service.ts';
import { loadSharp, type Sharp } from './sharp-loader.ts';

/** Allowed sizes (px of the longer side); the app requests what the current view needs. */
export const THUMBNAIL_SIZES = [128, 256, 512] as const;
export type ThumbnailSize = (typeof THUMBNAIL_SIZES)[number];

/** How many thumbnails are generated concurrently (a folder with 500 photos can't stall the server). */
const MAX_CONCURRENT = 3;

/**
 * Thumbnails for photos (sharp) and videos (first second, with ffmpeg).
 *
 * sharp is loaded only on the 1st thumbnail and only if it works on this CPU (see
 * sharp-loader.ts): on a CPU without SSE4.2 the server still starts, without thumbnails.
 *
 * Cached on disk (<storage>/system/thumbnails). The key includes the path, the
 * file size and the modification time: if the file changes, the old thumbnail
 * simply stops being used.
 */
export class ThumbnailService {
  private readonly cacheDir: string;
  private ffmpegPath: string | undefined;
  private running = 0;
  private readonly queue: (() => void)[] = [];

  private readonly getSharp: () => Promise<Sharp | null>;

  constructor(
    cacheDir: string,
    ffmpegPath: string | undefined,
    getSharp: () => Promise<Sharp | null> = () => loadSharp(),
  ) {
    this.cacheDir = cacheDir;
    this.ffmpegPath = ffmpegPath;
    this.getSharp = getSharp;
  }

  static canPreview(mimeType: string): boolean {
    return mimeType.startsWith('image/') || mimeType.startsWith('video/');
  }

  /** WebP thumbnail of [file]. Throws PREVIEW_UNAVAILABLE if not possible. */
  async thumbnail(file: FileToServe, size: ThumbnailSize): Promise<Buffer> {
    if (!ThumbnailService.canPreview(file.mimeType)) throw new AppError('PREVIEW_UNAVAILABLE');

    const key = crypto
      .createHash('sha1')
      .update(`${file.absolutePath}|${file.size}|${file.modifiedAt.getTime()}|${size}`)
      .digest('hex');
    const cached = path.join(this.cacheDir, key.slice(0, 2), `${key}.webp`);
    const hit = await fsp.readFile(cached).catch(() => null);
    if (hit) return hit;

    const image = await this.limited(() => this.generate(file, size));
    await fsp.mkdir(path.dirname(cached), { recursive: true });
    await fsp.writeFile(cached, image);
    return image;
  }

  private async generate(file: FileToServe, size: number): Promise<Buffer> {
    const sharp = await this.getSharp();
    if (!sharp) throw new AppError('PREVIEW_UNAVAILABLE'); // unsupported CPU
    try {
      const source = file.mimeType.startsWith('video/')
        ? await this.videoFrame(file.absolutePath)
        : file.absolutePath;
      return await sharp(source, { failOn: 'none' })
        .rotate() // honors the EXIF orientation of phone photos
        .resize(size, size, { fit: 'inside', withoutEnlargement: true })
        .webp({ quality: 70 })
        .toBuffer();
    } catch (err) {
      if (err instanceof AppError) throw err;
      throw new AppError('PREVIEW_UNAVAILABLE'); // unsupported format or damaged file
    }
  }

  /** Extracts a frame from the video (at 1 s; if shorter, the first one). */
  private async videoFrame(file: string): Promise<Buffer> {
    if (!this.ffmpegPath) throw new AppError('PREVIEW_UNAVAILABLE');
    const at1s = await this.ffmpeg(['-ss', '1', '-i', file]);
    if (at1s.length > 0) return at1s;
    const first = await this.ffmpeg(['-i', file]);
    if (first.length > 0) return first;
    throw new AppError('PREVIEW_UNAVAILABLE');
  }

  private ffmpeg(input: string[]): Promise<Buffer> {
    const args = [
      '-v',
      'error',
      ...input,
      '-frames:v',
      '1',
      '-f',
      'image2pipe',
      '-vcodec',
      'png',
      '-',
    ];
    return new Promise((resolve, reject) => {
      const child = spawn(this.ffmpegPath!, args, { stdio: ['ignore', 'pipe', 'ignore'] });
      const chunks: Buffer[] = [];
      child.stdout.on('data', (c: Buffer) => chunks.push(c));
      child.on('error', (err: NodeJS.ErrnoException) => {
        // ffmpeg not installed: stop trying (videos just get an icon).
        if (err.code === 'ENOENT') this.ffmpegPath = undefined;
        reject(new AppError('PREVIEW_UNAVAILABLE'));
      });
      child.on('close', () => resolve(Buffer.concat(chunks)));
    });
  }

  /** Limits how many generations run in parallel; the rest wait their turn. */
  private async limited<T>(task: () => Promise<T>): Promise<T> {
    if (this.running >= MAX_CONCURRENT) {
      await new Promise<void>((resolve) => this.queue.push(resolve));
    }
    this.running++;
    try {
      return await task();
    } finally {
      this.running--;
      this.queue.shift()?.();
    }
  }
}
