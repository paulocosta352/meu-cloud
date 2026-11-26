import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';

const itemQuery = {
  type: 'object',
  required: ['path'],
  additionalProperties: false,
  properties: {
    space: { type: 'string', enum: SPACES, default: 'personal' },
    path: { type: 'string', minLength: 1, maxLength: 4096 },
  },
} as const;

type ItemRequest = { Querystring: { space: Space; path: string } };

/** /api/v1/favorites — marcar ficheiros e pastas como favoritos. */
export function favoritesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { favoritesService } = container;
    app.addHook('onRequest', guards.authenticate);

    app.get('/', async (request) => ({
      favorites: await favoritesService.list(currentUser(request).id),
    }));

    app.post<ItemRequest>('/', { schema: { querystring: itemQuery } }, async (request, reply) => {
      const { space, path } = request.query;
      const favorite = await favoritesService.add(currentUser(request).id, space, path);
      return reply.status(201).send({ favorite });
    });

    app.delete<ItemRequest>('/', { schema: { querystring: itemQuery } }, async (request, reply) => {
      const { space, path } = request.query;
      favoritesService.remove(currentUser(request).id, space, path);
      return reply.status(204).send();
    });
  };
}
