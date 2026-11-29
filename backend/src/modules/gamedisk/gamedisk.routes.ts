import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';

/** /api/v1/admin/game-disks — discos de jogos por iSCSI (só o admin; servidor Linux). */
export function gameDiskRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { gameDiskService: games } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => games.overview());

    app.post<{
      Body: {
        name: string;
        sizeGb: number;
        backing: { kind: 'zvol'; pool: string } | { kind: 'file'; dir: string };
        initiator: string;
      };
    }>(
      '/',
      {
        schema: {
          body: {
            type: 'object',
            required: ['name', 'sizeGb', 'backing', 'initiator'],
            additionalProperties: false,
            properties: {
              name: { type: 'string', minLength: 1, maxLength: 40 },
              sizeGb: { type: 'integer', minimum: 10, maximum: 262144 },
              backing: {
                type: 'object',
                required: ['kind'],
                additionalProperties: false,
                properties: {
                  kind: { type: 'string', enum: ['zvol', 'file'] },
                  pool: { type: 'string', maxLength: 200 },
                  dir: { type: 'string', maxLength: 1024 },
                },
              },
              initiator: { type: 'string', minLength: 4, maxLength: 223 },
            },
          },
        },
        config: { rateLimit: { max: 5, timeWindow: '1 minute' } },
      },
      async (request, reply) => {
        const b = request.body.backing;
        const backing =
          b.kind === 'zvol'
            ? { kind: 'zvol' as const, pool: (b as { pool?: string }).pool ?? '' }
            : { kind: 'file' as const, dir: (b as { dir?: string }).dir ?? '' };
        return reply.status(201).send(await games.create({ ...request.body, backing }));
      },
    );

    // Apaga o disco e os jogos que lá estão: nome escrito e password do admin.
    app.post<{ Params: { name: string }; Body: { confirmName: string; password: string } }>(
      '/:name/delete',
      {
        schema: {
          params: {
            type: 'object',
            required: ['name'],
            properties: { name: { type: 'string', pattern: '^[a-z][a-z0-9]{2,23}$' } },
          },
          body: {
            type: 'object',
            required: ['confirmName', 'password'],
            additionalProperties: false,
            properties: {
              confirmName: { type: 'string', maxLength: 40 },
              password: { type: 'string', maxLength: 200 },
            },
          },
        },
        config: { rateLimit: { max: 5, timeWindow: '1 minute' } },
      },
      async (request, reply) => {
        await games.remove({
          name: request.params.name,
          ...request.body,
          userId: currentUser(request).id,
        });
        return reply.status(204).send();
      },
    );
  };
}
