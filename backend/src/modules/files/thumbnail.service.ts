import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { FileToServe } from './files.service.ts';
import { loadSharp, type Sharp } from './sharp-loader.ts';

/** Tamanhos permitidos (px do lado maior); a app pede o que precisa para a vista atual. */
export const THUMBNAIL_SIZES = [128, 256, 512] as const;
export type ThumbnailSize = (typeof THUMBNAIL_SIZES)[number];

/** Quantas miniaturas se geram ao mesmo tempo (uma pasta com 500 fotos não pode parar o servidor). */
const MAX_CONCURRENT = 3;

/**
 * Miniaturas de fotos (sharp) e de vídeos (primeiro segundo, com ffmpeg).
 *
 * O sharp carrega-se só na 1.ª miniatura e só se funcionar neste processador (ver
 * sharp-loader.ts): num processador sem SSE4.2 o servidor arranca na mesma, sem miniaturas.
 *
 * Ficam em cache em disco (<storage>/system/thumbnails). A chave inclui o caminho, o
 * tamanho do ficheiro e a data de modificação: se o ficheiro mudar, a miniatura antiga
 * simplesmente deixa de ser usada.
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

  /** Miniatura WebP de [file]. Lança PREVIEW_UNAVAILABLE se não for possível. */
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
    if (!sharp) throw new AppError('PREVIEW_UNAVAILABLE'); // processador sem suporte
    try {
      const source = file.mimeType.startsWith('video/')
        ? await this.videoFrame(file.absolutePath)
        : file.absolutePath;
      return await sharp(source, { failOn: 'none' })
        .rotate() // respeita a orientação EXIF das fotos do telemóvel
        .resize(size, size, { fit: 'inside', withoutEnlargement: true })
        .webp({ quality: 70 })
        .toBuffer();
    } catch (err) {
      if (err instanceof AppError) throw err;
      throw new AppError('PREVIEW_UNAVAILABLE'); // formato não suportado ou ficheiro danificado
    }
  }

  /** Extrai uma imagem do vídeo (aos 1 s; se for mais curto, a primeira). */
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
        // ffmpeg não instalado: deixa de tentar (os vídeos ficam só com ícone).
        if (err.code === 'ENOENT') this.ffmpegPath = undefined;
        reject(new AppError('PREVIEW_UNAVAILABLE'));
      });
      child.on('close', () => resolve(Buffer.concat(chunks)));
    });
  }

  /** Limita quantas gerações correm em paralelo; as outras esperam a vez. */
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
