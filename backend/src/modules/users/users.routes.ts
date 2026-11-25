import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';

const deleteSchema = {
  params: {
    type: 'object',
    required: ['id'],
    properties: { id: { type: 'integer', minimum: 1 } },
  },
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { deleteFiles: { type: 'boolean', default: false } },
  },
} as const;

const quotaSchema = {
  params: deleteSchema.params,
  body: {
    type: 'object',
    required: ['quotaBytes'],
    additionalProperties: false,
    properties: { quotaBytes: { type: ['integer', 'null'], minimum: 0 } },
  },
} as const;

/** /api/v1/users — gestão de utilizadores (só admin). */
export function usersRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { usersService } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => ({ users: usersService.list() }));

    app.delete<{ Params: { id: number }; Querystring: { deleteFiles: boolean } }>(
      '/:id',
      { schema: deleteSchema },
      async (request, reply) => {
        await usersService.delete(
          currentUser(request).id,
          request.params.id,
          request.query.deleteFiles,
        );
        container.usageTracker.invalidate(request.params.id);
        return reply.status(204).send();
      },
    );

    // Quota do espaço pessoal (bytes; null = sem limite).
    app.put<{ Params: { id: number }; Body: { quotaBytes: number | null } }>(
      '/:id/quota',
      { schema: quotaSchema },
      async (request) => {
        container.quotaService.setUserQuota(request.params.id, request.body.quotaBytes);
        return { id: request.params.id, quotaBytes: request.body.quotaBytes };
      },
    );
  };
}
