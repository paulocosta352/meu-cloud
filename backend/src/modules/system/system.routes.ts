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

/** /api/v1 — server status. */
export function systemRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { layout } = container;

    // Public: used by the app (and monitoring) to check the server is healthy.
    app.get('/health', async (_request, reply) => {
      const storageOk = layout.isAvailable();
      return reply.status(storageOk ? 200 : 503).send({
        status: storageOk ? 'ok' : 'degraded',
        storage: storageOk ? 'available' : 'unavailable',
        uptimeSeconds: Math.round(process.uptime()),
        time: new Date().toISOString(),
      });
    });

    // Storage status, for any signed-in user.
    // The admin also sees where the files are and how much each user uses.
    app.get<{ Querystring: { refresh: boolean } }>(
      '/storage',
      { onRequest: [guards.authenticate], schema: storageQuery },
      async (request) => {
        layout.assertAvailable();
        const { usageTracker: tracker, quotaService: quotas } = container;
        const me = currentUser(request);
        const isAdmin = me.role === 'admin';
        // "Refresh" in the app: recompute everything from scratch instead of using the cache.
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
            // The server path only matters to (and is only shown to) the admin.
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

    // Admin only: whole-cloud quota (bytes; null = unlimited).
    app.put<{ Body: { quotaBytes: number | null } }>(
      '/admin/storage/quota',
      { onRequest: [guards.authenticate, guards.requireAdmin], schema: cloudQuotaSchema },
      async (request) => {
        container.quotaService.setCloudQuota(request.body.quotaBytes);
        return { quotaBytes: request.body.quotaBytes };
      },
    );

    // Admin only: disk space and general stats.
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
