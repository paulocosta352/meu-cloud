import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { listDisks } from '../../storage/disks.ts';
import { listSubfolders, type EveryoneAccess } from './external.service.ts';

const idParams = {
  type: 'object',
  required: ['id'],
  properties: { id: { type: 'integer', minimum: 1 } },
} as const;
const everyone = { type: 'string', enum: ['none', 'view', 'edit'] } as const;

/** /api/v1/admin/external — juntar pastas que já existem nos discos (só admin). */
export function externalRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { externalFoldersService: externals } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => ({ folders: externals.list() }));

    // Para escolher a pasta: os discos, e depois as subpastas de cada um.
    app.get<{ Querystring: { path?: string } }>(
      '/browse',
      {
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: { path: { type: 'string', maxLength: 4096 } },
          },
        },
      },
      async (request) =>
        request.query.path
          ? { path: request.query.path, folders: await listSubfolders(request.query.path) }
          : { disks: await listDisks() },
    );

    app.post<{ Body: { name: string; path: string; everyone?: EveryoneAccess } }>(
      '/',
      {
        schema: {
          body: {
            type: 'object',
            required: ['name', 'path'],
            additionalProperties: false,
            properties: {
              name: { type: 'string', minLength: 1, maxLength: 255 },
              path: { type: 'string', minLength: 1, maxLength: 4096 },
              everyone,
            },
          },
        },
      },
      async (request, reply) => {
        const { name, path, everyone: who } = request.body;
        return reply.status(201).send({ folder: externals.create(name, path, who ?? 'none') });
      },
    );

    app.put<{ Params: { id: number }; Body: { name?: string; everyone?: EveryoneAccess } }>(
      '/:id',
      {
        schema: {
          params: idParams,
          body: {
            type: 'object',
            additionalProperties: false,
            properties: { name: { type: 'string', maxLength: 255 }, everyone },
          },
        },
      },
      async (request) => ({ folder: externals.update(request.params.id, request.body) }),
    );

    // Deixa de fazer parte da cloud (os ficheiros no disco ficam como estão).
    app.delete<{ Params: { id: number } }>(
      '/:id',
      { schema: { params: idParams } },
      async (request, reply) => {
        externals.remove(request.params.id);
        return reply.status(204).send();
      },
    );

    // Acesso de uma pessoa: { canEdit: true|false } dá/muda; { canEdit: null } retira.
    app.put<{ Params: { id: number; userId: number }; Body: { canEdit: boolean | null } }>(
      '/:id/access/:userId',
      {
        schema: {
          params: {
            type: 'object',
            required: ['id', 'userId'],
            properties: {
              id: { type: 'integer', minimum: 1 },
              userId: { type: 'integer', minimum: 1 },
            },
          },
          body: {
            type: 'object',
            required: ['canEdit'],
            additionalProperties: false,
            properties: { canEdit: { type: ['boolean', 'null'] } },
          },
        },
      },
      async (request) => ({
        folder: externals.setAccess(request.params.id, request.params.userId, request.body.canEdit),
      }),
    );
  };
}
