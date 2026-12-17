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

/** /api/v1/content — full-text search inside files in the personal or shared space. */
export function contentRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { contentSearchService: content } = container;
    app.addHook('onRequest', guards.authenticate);

    app.get<{ Querystring: { space: Space } }>(
      '/status',
      { schema: { querystring: spaceOnly } },
      async (request) => content.status(context(request)),
    );

    // Updates the index (only reads what changed). The app calls it when opening search.
    app.post<{ Querystring: { space: Space } }>(
      '/scan',
      { schema: { querystring: spaceOnly } },
      async (request, reply) => reply.status(202).send(await content.scan(context(request))),
    );

    app.get<{ Querystring: { space: Space; q: string; path: string } }>(
      '/search',
      {
        schema: {
          querystring: {
            type: 'object',
            required: ['q'],
            additionalProperties: false,
            properties: {
              space: { type: 'string', enum: SPACES, default: 'personal' },
              q: { type: 'string', minLength: 1, maxLength: 200 },
              path: { type: 'string', maxLength: 4096, default: '' },
            },
          },
        },
      },
      async (request) => ({
        results: content.search(context(request), request.query.q, request.query.path),
      }),
    );
  };
}
