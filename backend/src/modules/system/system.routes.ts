import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';

/** /api/v1 — estado do servidor. */
export function systemRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { layout } = container;

    // Público: usado pela app (e por monitorização) para saber se o servidor está bem.
    app.get('/health', async (_request, reply) => {
      const storageOk = layout.isAvailable();
      return reply.status(storageOk ? 200 : 503).send({
        status: storageOk ? 'ok' : 'degraded',
        storage: storageOk ? 'available' : 'unavailable',
        uptimeSeconds: Math.round(process.uptime()),
        time: new Date().toISOString(),
      });
    });

    // Só admin: espaço em disco e números gerais.
    app.get(
      '/admin/storage',
      { onRequest: [guards.authenticate, guards.requireAdmin] },
      async () => {
        layout.assertAvailable();
        const disk = await layout.diskUsage();
        return {
          root: layout.root,
          disk: { ...disk, usedBytes: disk.totalBytes - disk.freeBytes },
          users: container.usersRepository.count(),
        };
      },
    );
  };
}
