import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { directoryUsage } from '../../storage/directory-usage.ts';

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

    // Estado do armazenamento, para qualquer utilizador com sessão.
    // O admin vê também onde estão os ficheiros e quanto ocupa cada utilizador.
    app.get('/storage', { onRequest: [guards.authenticate] }, async (request) => {
      layout.assertAvailable();
      const me = currentUser(request);
      const isAdmin = me.role === 'admin';

      const disk = await layout.diskUsage();
      const shared = await directoryUsage(layout.sharedDir);
      const users = await Promise.all(
        container.usersRepository.list().map(async (user) => ({
          id: user.id,
          username: user.username,
          ...(await directoryUsage(layout.userDir(user.id))),
        })),
      );
      const personalBytes = users.reduce((sum, u) => sum + u.bytes, 0);
      const personalFiles = users.reduce((sum, u) => sum + u.files, 0);
      const mine = users.find((u) => u.id === me.id) ?? { bytes: 0, files: 0 };

      return {
        location: {
          // O caminho no servidor só interessa (e só é mostrado) ao admin.
          ...(isAdmin && { path: layout.root }),
          available: true,
        },
        disk: { ...disk, usedBytes: disk.totalBytes - disk.freeBytes },
        cloud: {
          usedBytes: personalBytes + shared.bytes,
          files: personalFiles + shared.files,
          personalBytes,
          sharedBytes: shared.bytes,
          sharedFiles: shared.files,
          users: users.length,
        },
        me: { bytes: mine.bytes, files: mine.files },
        ...(isAdmin && { users }),
        computedAt: new Date().toISOString(),
      };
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
