import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';

/**
 * /api/v1/admin/updates — versão instalada, a mais recente publicada e o botão Atualizar.
 * Só o admin. Procurar e instalar têm limite de pedidos (vão à internet).
 */
export function updatesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { updatesService: updates } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => updates.status());

    app.post(
      '/check',
      { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } },
      async () => updates.check(),
    );

    app.post(
      '/install',
      { config: { rateLimit: { max: 3, timeWindow: '1 minute' } } },
      async (_request, reply) => reply.status(202).send(await updates.install()),
    );

    app.put<{ Body: { auto: boolean } }>(
      '/settings',
      {
        schema: {
          body: {
            type: 'object',
            required: ['auto'],
            additionalProperties: false,
            properties: { auto: { type: 'boolean' } },
          },
        },
      },
      async (request) => updates.setAuto(request.body.auto),
    );
  };
}
