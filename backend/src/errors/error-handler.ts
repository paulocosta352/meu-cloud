import type { FastifyError, FastifyInstance } from 'fastify';
import { pickLanguage } from '../i18n/i18n.ts';
import { AppError, type ErrorResponseBody } from './app-error.ts';

/**
 * Converte qualquer erro (nosso, do Fastify, dos plugins ou inesperado) num AppError.
 * Erros desconhecidos viram INTERNAL_ERROR: o detalhe vai para os logs, nunca para o cliente.
 */
export function toAppError(err: unknown): AppError {
  if (err instanceof AppError) return err;

  const e = err as Partial<FastifyError>;

  // Falhou a validação do schema (body, query ou params)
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

  // JSON mal formado e outros erros 4xx do Fastify
  if (typeof e.statusCode === 'number' && e.statusCode >= 400 && e.statusCode < 500) {
    if (e.statusCode === 429) return new AppError('RATE_LIMITED');
    return new AppError('VALIDATION_ERROR', { message: e.message });
  }

  return new AppError('INTERNAL_ERROR');
}

/** Liga o tratamento central de erros e o "rota não encontrada". */
export function registerErrorHandling(
  app: FastifyInstance,
  options: { serveWebApp?: boolean } = {},
): void {
  app.setErrorHandler((err, request, reply) => {
    const appError = toAppError(err);

    if (appError.statusCode >= 500) {
      // Erro nosso: log completo com stack trace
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
    // Interface web: qualquer GET fora de /api devolve a app (o Flutter trata da navegação).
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
