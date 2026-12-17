import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { pickLanguage } from '../../i18n/i18n.ts';

/**
 * /api/v1/admin/health — disk health (admin only): the status from the last check, the
 * alerts (active and resolved) and "check now".
 */
export function healthRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { healthService: health } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    // No check yet (server just started): check right away.
    app.get('/', async (request) => {
      const snapshot = health.snapshot ?? (await health.check());
      return {
        ...snapshot,
        alerts: health.alerts(pickLanguage(request.headers['accept-language'])),
      };
    });

    // Lightweight, so the app can show the warning without reading the disks.
    app.get('/alerts/count', async () => health.counts());

    app.post(
      '/check',
      { config: { rateLimit: { max: 6, timeWindow: '1 minute' } } },
      async (request) => ({
        ...(await health.check()),
        alerts: health.alerts(pickLanguage(request.headers['accept-language'])),
      }),
    );
  };
}
