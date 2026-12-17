import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { ROLES, type Role } from '../users/users.types.ts';
import { INVITE_MAX_DAYS } from './invites.service.ts';

interface CreateInviteBody {
  role?: Role;
  expiresInDays?: number;
}

const createSchema = {
  body: {
    type: 'object',
    additionalProperties: false,
    properties: {
      role: { type: 'string', enum: ROLES },
      expiresInDays: { type: 'integer', minimum: 1, maximum: INVITE_MAX_DAYS },
    },
  },
} as const;

const idParamSchema = {
  params: {
    type: 'object',
    required: ['id'],
    properties: { id: { type: 'integer', minimum: 1 } },
  },
} as const;

/** /api/v1/invites — invite management (admin only). */
export function invitesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { invitesService } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.post<{ Body: CreateInviteBody | undefined }>(
      '/',
      { schema: createSchema },
      async (request, reply) => {
        const invite = invitesService.create(currentUser(request).id, request.body ?? {});
        return reply.status(201).send({ invite });
      },
    );

    app.get('/', async () => ({ invites: invitesService.list() }));

    app.delete<{ Params: { id: number } }>(
      '/:id',
      { schema: idParamSchema },
      async (request, reply) => {
        invitesService.revoke(request.params.id);
        return reply.status(204).send();
      },
    );
  };
}
