import fs from 'node:fs';
import type { FastifyReply } from 'fastify';
import { AppError } from '../../errors/app-error.ts';
import { DEFAULT_MIME_TYPE } from '../../storage/mime-types.ts';
import { parseRange } from '../../storage/http-range.ts';
import type { FileToServe } from './files.service.ts';

/** Content-Disposition with accent support (RFC 6266) and an ASCII fallback name. */
export function contentDisposition(type: 'inline' | 'attachment', filename: string): string {
  const ascii = filename.replace(/[^\x20-\x7e]/g, '_').replace(/["\\]/g, '_');
  return `${type}; filename="${ascii}"; filename*=UTF-8''${encodeURIComponent(filename)}`;
}

/**
 * Streams a file (without loading it all into memory), with support for
 * partial requests (Range): video seeking and resumable downloads.
 *
 * - `attachment`: download — the browser/app saves the file.
 * - `inline`: preview — the real MIME type is sent so the app can display it.
 */
export function sendFile(
  reply: FastifyReply,
  file: FileToServe,
  rangeHeader: string | undefined,
  disposition: 'inline' | 'attachment',
): FastifyReply {
  const contentType = disposition === 'inline' ? file.mimeType : DEFAULT_MIME_TYPE;
  const textual = contentType.startsWith('text/') || contentType === 'application/json';

  reply
    .header('Accept-Ranges', 'bytes')
    .header('Last-Modified', file.modifiedAt.toUTCString())
    // no-transform: the file goes out as-is (response compression doesn't touch it).
    .header('Cache-Control', 'private, max-age=0, must-revalidate, no-transform')
    .header('Content-Type', textual ? `${contentType}; charset=utf-8` : contentType)
    .header('Content-Disposition', contentDisposition(disposition, file.name))
    // Stops the browser from "sniffing" the type and uploaded HTML/SVG from running scripts.
    .header('X-Content-Type-Options', 'nosniff')
    .header('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; sandbox");

  const range = parseRange(rangeHeader, file.size);

  if (range === 'unsatisfiable') {
    reply.header('Content-Range', `bytes */${file.size}`);
    throw new AppError('RANGE_NOT_SATISFIABLE');
  }

  if (range) {
    return reply
      .status(206)
      .header('Content-Range', `bytes ${range.start}-${range.end}/${file.size}`)
      .header('Content-Length', range.end - range.start + 1)
      .send(fs.createReadStream(file.absolutePath, { start: range.start, end: range.end }));
  }

  return reply.header('Content-Length', file.size).send(fs.createReadStream(file.absolutePath));
}
