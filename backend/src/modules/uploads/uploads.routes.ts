import type { Readable } from 'node:stream';
import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import { resolveContext } from '../files/files.routes.ts';

/** Tipo de conteúdo dos pedaços (o mesmo do protocolo tus). */
const CHUNK_CONTENT_TYPE = 'application/offset+octet-stream';

const createSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: {
      space: { type: 'string', enum: SPACES, default: 'personal' },
      share: { type: 'integer', minimum: 1 },
      external: { type: 'integer', minimum: 1 },
    },
  },
  body: {
    type: 'object',
    required: ['name', 'size'],
    additionalProperties: false,
    properties: {
      path: { type: 'string', maxLength: 1024, default: '' },
      name: { type: 'string', minLength: 1, maxLength: 255 },
      replace: { type: 'boolean', default: false },
      size: { type: 'integer', minimum: 0 },
    },
  },
} as const;

const idParams = {
  type: 'object',
  required: ['id'],
  properties: { id: { type: 'string', format: 'uuid' } },
} as const;

type IdRequest = { Params: { id: string } };

/**
 * /api/v1/uploads — envios retomáveis em pedaços.
 *
 *   POST   /uploads?space=     {path, name, size}       -> 201 estado (com id e offset 0)
 *   GET    /uploads/:id                                  -> estado (quanto já chegou)
 *   PATCH  /uploads/:id   Upload-Offset: n, bytes crus   -> estado (+ item quando acaba)
 *   DELETE /uploads/:id                                  -> 204 (cancelar)
 */
export function uploadsRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { uploadsService } = container;
    app.addHook('onRequest', guards.authenticate);

    // Os pedaços chegam "em bruto": entregues ao serviço como stream, sem os guardar
    // em memória (cada pedaço pode ter vários MB).
    app.addContentTypeParser(CHUNK_CONTENT_TYPE, (_request, payload, done) => {
      done(null, payload);
    });

    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { path: string; name: string; size: number; replace: boolean };
    }>('/', { schema: createSchema }, async (request, reply) => {
      const { path, name, size, replace } = request.body;
      const status = await uploadsService.create(
        resolveContext(container, request, true),
        path,
        name,
        size,
        new Date(),
        replace,
      );
      return reply.status(201).send(status);
    });

    app.get<IdRequest>('/:id', { schema: { params: idParams } }, async (request) =>
      uploadsService.status(currentUser(request).id, request.params.id),
    );

    app.patch<IdRequest & { Body: Readable }>(
      '/:id',
      { schema: { params: idParams } },
      async (request) => {
        if (request.headers['content-type'] !== CHUNK_CONTENT_TYPE) {
          throw new AppError('VALIDATION_ERROR', {
            key: 'error.chunkContentType',
            params: { type: CHUNK_CONTENT_TYPE },
          });
        }
        const offset = Number(request.headers['upload-offset']);
        if (!Number.isInteger(offset) || offset < 0) {
          throw new AppError('VALIDATION_ERROR', { key: 'error.uploadOffsetHeader' });
        }
        const { status, item } = await uploadsService.append(
          currentUser(request).id,
          request.params.id,
          offset,
          request.body,
        );
        return { ...status, done: item !== null, item };
      },
    );

    app.delete<IdRequest>('/:id', { schema: { params: idParams } }, async (request, reply) => {
      await uploadsService.cancel(currentUser(request).id, request.params.id);
      return reply.status(204).send();
    });
  };
}
