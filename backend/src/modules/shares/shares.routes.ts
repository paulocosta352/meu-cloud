import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';

const idParams = {
  type: 'object',
  required: ['id'],
  properties: { id: { type: 'integer', minimum: 1 } },
} as const;

const canEditBody = {
  type: 'object',
  required: ['canEdit'],
  additionalProperties: false,
  properties: { canEdit: { type: 'boolean' } },
} as const;

/**
 * /api/v1/shares — share personal-space folders with other people on the cloud.
 * A shared folder's contents use the /files and /uploads routes with `?share=<id>`.
 */
export function sharesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { sharesService } = container;
    app.addHook('onRequest', guards.authenticate);

    app.post<{ Body: { path: string; username: string; canEdit: boolean } }>(
      '/',
      {
        schema: {
          body: {
            type: 'object',
            required: ['path', 'username'],
            additionalProperties: false,
            properties: {
              path: { type: 'string', minLength: 1, maxLength: 4096 },
              username: { type: 'string', minLength: 1, maxLength: 100 },
              canEdit: { type: 'boolean', default: false },
            },
          },
        },
      },
      async (request, reply) => {
        const { path, username, canEdit } = request.body;
        const share = await sharesService.share(currentUser(request).id, path, username, canEdit);
        return reply.status(201).send({ share });
      },
    );

    // The ones I created.
    app.get('/', async (request) => ({
      shares: sharesService.listOutgoing(currentUser(request).id),
    }));

    // The ones shared with me.
    app.get('/incoming', async (request) => ({
      shares: sharesService.listIncoming(currentUser(request).id),
      // Server disk folders the admin shared with me.
      disks: container.externalFoldersService.listForUser(currentUser(request).id),
    }));

    app.put<{ Params: { id: number }; Body: { canEdit: boolean } }>(
      '/:id',
      { schema: { params: idParams, body: canEditBody } },
      async (request) => ({
        share: sharesService.setCanEdit(
          currentUser(request).id,
          request.params.id,
          request.body.canEdit,
        ),
      }),
    );

    // The owner stops sharing, or the recipient leaves the folder.
    app.delete<{ Params: { id: number } }>(
      '/:id',
      { schema: { params: idParams } },
      async (request, reply) => {
        sharesService.remove(currentUser(request).id, request.params.id);
        return reply.status(204).send();
      },
    );
  };
}
