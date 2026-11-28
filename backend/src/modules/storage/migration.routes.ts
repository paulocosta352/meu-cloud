import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { listDisks } from '../../storage/disks.ts';

/** /api/v1/admin/storage — mudar a cloud de disco (só admin). */
export function migrationRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { migrationService: migration } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    // Discos onde se pode pôr a cloud (o atual aparece marcado em `current`).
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

    // Cancelar a meio (apaga a cópia incompleta; o disco atual nunca mudou).
    app.delete('/migration', async (_request, reply) => {
      migration.cancel();
      return reply.status(204).send();
    });

    // Esconder o resultado da última mudança.
    app.post('/migration/dismiss', async (_request, reply) => {
      migration.dismiss();
      return reply.status(204).send();
    });
  };
}
