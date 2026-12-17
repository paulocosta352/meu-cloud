import type { FastifyError, FastifyInstance } from 'fastify';
import { pickLanguage } from '../i18n/i18n.ts';
import { AppError, type ErrorResponseBody } from './app-error.ts';

/**
 * Converts any error (ours, Fastify's, plugins' or unexpected) into an AppError.
 * Unknown errors become INTERNAL_ERROR: details go to the logs, never to the client.
 */
export function toAppError(err: unknown): AppError {
  if (err instanceof AppError) return err;

  const e = err as Partial<FastifyError>;

  // Schema validation failed (body, query or params)
  if (e.validation) {
    return new AppError('VALIDATION_ERROR', {
      details: e.validation.map((v) => ({
        field:
          v.instancePath.replace(/^\//, '').replaceAll('/', '.') ||
          String((v.params as { missingProperty?: string }).missingProperty ?? ''),
        message: v.message,
      })),
    });
  }

  switch (e.code) {
    case 'FST_REQ_FILE_TOO_LARGE':
      return new AppError('FILE_TOO_LARGE');
    case 'FST_FILES_LIMIT':
    case 'FST_PARTS_LIMIT':
      return new AppError('TOO_MANY_FILES');
    case 'FST_INVALID_MULTIPART_CONTENT_TYPE':
      return new AppError('VALIDATION_ERROR', { key: 'error.multipartRequired' });
    case 'FST_ERR_CTP_EMPTY_JSON_BODY':
    case 'FST_ERR_CTP_INVALID_MEDIA_TYPE':
    case 'FST_ERR_CTP_BODY_TOO_LARGE':
      return new AppError('VALIDATION_ERROR', { message: e.message });
  }

  // Malformed JSON and other Fastify 4xx errors
  if (typeof e.statusCode === 'number' && e.statusCode >= 400 && e.statusCode < 500) {
    if (e.statusCode === 429) return new AppError('RATE_LIMITED');
    return new AppError('VALIDATION_ERROR', { message: e.message });
  }

  return new AppError('INTERNAL_ERROR');
}

/** Wires up central error handling and "route not found". */
export function registerErrorHandling(
  app: FastifyInstance,
  options: { serveWebApp?: boolean } = {},
): void {
  app.setErrorHandler((err, request, reply) => {
    const appError = toAppError(err);

    if (appError.statusCode >= 500) {
      // Our own error: full log with stack trace
      request.log.error({ err, code: appError.code }, 'Erro no pedido');
    } else {
      request.log.info({ code: appError.code, msg: appError.message }, 'Pedido rejeitado');
    }

    const lang = pickLanguage(request.headers['accept-language']);
    const body: ErrorResponseBody = {
      error: {
        code: appError.code,
        message: appError.messageIn(lang),
        ...(appError.details !== undefined && { details: appError.detailsIn(lang) }),
        requestId: request.id,
      },
    };
    return reply.status(appError.statusCode).send(body);
  });

  app.setNotFoundHandler((request, reply) => {
    // Web UI: any GET outside /api returns the app (Flutter handles navigation).
    if (options.serveWebApp && request.method === 'GET' && !request.url.startsWith('/api/')) {
      return reply
        .header('Cache-Control', 'no-cache')
        .sendFile('index.html', { cacheControl: false });
    }
    throw new AppError('ROUTE_NOT_FOUND', {
      key: 'error.routeNotFoundAt',
      params: { method: request.method, url: request.url.split('?')[0] ?? '' },
    });
  });
}
