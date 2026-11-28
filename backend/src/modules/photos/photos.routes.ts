import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import { context } from '../files/files.routes.ts';

const spaceOnly = {
  type: 'object',
  additionalProperties: false,
  properties: { space: { type: 'string', enum: SPACES, default: 'personal' } },
} as const;

type Timeline = { space: Space; year?: number; month?: number; limit: number; offset: number };

/** /api/v1/photos — cronologia e mapa das fotos do espaço pessoal ou do partilhado. */
export function photosRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { photosService: photos } = container;
    app.addHook('onRequest', guards.authenticate);

    // Estado do índice; o POST atualiza-o (só lê o que mudou).
    app.get<{ Querystring: { space: Space } }>(
      '/status',
      { schema: { querystring: spaceOnly } },
      async (request) => photos.status(context(request)),
    );
    app.post<{ Querystring: { space: Space } }>(
      '/scan',
      { schema: { querystring: spaceOnly } },
      async (request, reply) => reply.status(202).send(await photos.scan(context(request))),
    );

    app.get<{ Querystring: { space: Space } }>(
      '/months',
      { schema: { querystring: spaceOnly } },
      async (request) => ({ months: photos.months(context(request)) }),
    );

    app.get<{ Querystring: Timeline }>(
      '/',
      {
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: {
              space: { type: 'string', enum: SPACES, default: 'personal' },
              year: { type: 'integer', minimum: 1800, maximum: 3000 },
              month: { type: 'integer', minimum: 1, maximum: 12 },
              limit: { type: 'integer', minimum: 1, maximum: 500, default: 200 },
              offset: { type: 'integer', minimum: 0, default: 0 },
            },
          },
        },
      },
      async (request) => {
        const { year, month, limit, offset } = request.query;
        return photos.timeline(context(request), { year, month, limit, offset });
      },
    );

    app.get<{ Querystring: { space: Space } }>(
      '/places',
      { schema: { querystring: spaceOnly } },
      async (request) => ({ places: photos.places(context(request)) }),
    );
  };
}
