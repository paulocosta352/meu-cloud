import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { listDisks } from '../../storage/disks.ts';

/** /api/v1/admin/storage — move the cloud to another disk (admin only). */
export function migrationRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { migrationService: migration } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    // Disks the cloud can be moved to (the current one is flagged in `current`).
    app.get('/disks', async () => ({
      current: container.layout.root,
      fixedByEnv: container.config.storageFromEnv,
      disks: await listDisks(),
    }));

    app.get('/migration', async () => migration.current);

    app.post<{ Body: { path: string } }>(
      '/migration',
      {
        schema: {
          body: {
            type: 'object',
            required: ['path'],
            additionalProperties: false,
            properties: { path: { type: 'string', minLength: 1, maxLength: 1024 } },
          },
        },
      },
      async (request, reply) => reply.status(202).send(migration.start(request.body.path)),
    );

    // Cancel midway (deletes the incomplete copy; the current disk never changed).
    app.delete('/migration', async (_request, reply) => {
      migration.cancel();
      return reply.status(204).send();
    });

    // Dismiss the result of the last switch.
    app.post('/migration/dismiss', async (_request, reply) => {
      migration.dismiss();
      return reply.status(204).send();
    });
  };
}
