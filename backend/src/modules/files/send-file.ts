import fs from 'node:fs';
import type { FastifyReply } from 'fastify';
import { AppError } from '../../errors/app-error.ts';
import { DEFAULT_MIME_TYPE } from '../../storage/mime-types.ts';
import { parseRange } from '../../storage/http-range.ts';
import type { FileToServe } from './files.service.ts';

/** Content-Disposition com suporte a acentos (RFC 6266) e um nome ASCII de recurso. */
export function contentDisposition(type: 'inline' | 'attachment', filename: string): string {
  const ascii = filename.replace(/[^\x20-\x7e]/g, '_').replace(/["\\]/g, '_');
  return `${type}; filename="${ascii}"; filename*=UTF-8''${encodeURIComponent(filename)}`;
}

/**
 * Envia um ficheiro em stream (sem o carregar todo para a memória), com suporte a
 * pedidos parciais (Range): vídeos com avanço rápido e downloads que retomam.
 *
 * - `attachment`: download — o browser/app guarda o ficheiro.
 * - `inline`: visualização — o tipo MIME real é enviado para a app o poder mostrar.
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
    // no-transform: o ficheiro vai tal e qual (a compressão das respostas não lhe toca).
    .header('Cache-Control', 'private, max-age=0, must-revalidate, no-transform')
    .header('Content-Type', textual ? `${contentType}; charset=utf-8` : contentType)
    .header('Content-Disposition', contentDisposition(disposition, file.name))
    // Impede que o browser "adivinhe" o tipo e que HTML/SVG enviados corram scripts.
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
