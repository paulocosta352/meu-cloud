import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';

const storageQuery = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { refresh: { type: 'boolean', default: false } },
  },
} as const;

const cloudQuotaSchema = {
  body: {
    type: 'object',
    required: ['quotaBytes'],
    additionalProperties: false,
    properties: { quotaBytes: { type: ['integer', 'null'], minimum: 0 } },
  },
} as const;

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
    app.get<{ Querystring: { refresh: boolean } }>(
      '/storage',
      { onRequest: [guards.authenticate], schema: storageQuery },
      async (request) => {
        layout.assertAvailable();
        const { usageTracker: tracker, quotaService: quotas } = container;
        const me = currentUser(request);
        const isAdmin = me.role === 'admin';
        // "Atualizar" na app: recalcula tudo de raiz em vez de usar a cache.
        if (request.query.refresh) tracker.invalidate();

        const disk = await layout.diskUsage();
        const totals = await tracker.totals();
        const accounts = container.usersRepository.list();
        const users = await Promise.all(
          accounts.map(async (user) => ({
            id: user.id,
            username: user.username,
            quotaBytes: user.quotaBytes,
            ...(await tracker.usage(user.id)),
          })),
        );
        const mine = users.find((u) => u.id === me.id);

        return {
          location: {
            // O caminho no servidor só interessa (e só é mostrado) ao admin.
            ...(isAdmin && { path: layout.root }),
            available: true,
          },
          disk: { ...disk, usedBytes: disk.totalBytes - disk.freeBytes },
          cloud: {
            usedBytes: totals.cloud.bytes,
            files: totals.cloud.files,
            personalBytes: totals.personal.bytes,
            sharedBytes: totals.shared.bytes,
            sharedFiles: totals.shared.files,
            users: accounts.length,
            quotaBytes: quotas.cloudQuota(),
          },
          me: {
            bytes: mine?.bytes ?? 0,
            files: mine?.files ?? 0,
            quotaBytes: mine?.quotaBytes ?? null,
          },
          ...(isAdmin && { users }),
          computedAt: new Date().toISOString(),
        };
      },
    );

    // Só admin: quota de toda a cloud (bytes; null = sem limite).
    app.put<{ Body: { quotaBytes: number | null } }>(
      '/admin/storage/quota',
      { onRequest: [guards.authenticate, guards.requireAdmin], schema: cloudQuotaSchema },
      async (request) => {
        container.quotaService.setCloudQuota(request.body.quotaBytes);
        return { quotaBytes: request.body.quotaBytes };
      },
    );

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
