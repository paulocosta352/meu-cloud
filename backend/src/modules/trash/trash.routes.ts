import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import { context } from '../files/files.routes.ts';

const spaceQuery = {
  type: 'object',
  additionalProperties: false,
  properties: { space: { type: 'string', enum: SPACES, default: 'personal' } },
} as const;

const idsBody = {
  type: 'object',
  required: ['ids'],
  additionalProperties: false,
  properties: {
    ids: { type: 'array', minItems: 1, maxItems: 1000, items: { type: 'integer', minimum: 1 } },
  },
} as const;

type SpaceRequest = { Querystring: { space: Space } };
type IdsRequest = SpaceRequest & { Body: { ids: number[] } };

/** /api/v1/trash — Lixo de cada espaço: listar, restaurar, apagar de vez, esvaziar. */
export function trashRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { trashService } = container;
    app.addHook('onRequest', guards.authenticate);

    app.get<SpaceRequest>('/', { schema: { querystring: spaceQuery } }, async (request) => ({
      items: trashService.list(context(request)),
      retentionHours: trashService.retentionHours,
    }));

    app.post<IdsRequest>(
      '/restore',
      { schema: { querystring: spaceQuery, body: idsBody } },
      async (request) => ({
        restored: await trashService.restore(context(request), request.body.ids),
      }),
    );

    app.post<IdsRequest>(
      '/delete',
      { schema: { querystring: spaceQuery, body: idsBody } },
      async (request, reply) => {
        await trashService.deletePermanently(context(request), request.body.ids);
        return reply.status(204).send();
      },
    );

    // Esvaziar o Lixo do espaço.
    app.delete<SpaceRequest>('/', { schema: { querystring: spaceQuery } }, async (request) => ({
      deleted: await trashService.empty(context(request)),
    }));
  };
}
