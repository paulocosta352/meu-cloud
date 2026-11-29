import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import { pickLanguage } from '../../i18n/i18n.ts';

/**
 * /api/v1/admin/health — saúde dos discos (só o admin): o estado da última verificação, os
 * alertas (ativos e resolvidos) e "verificar agora".
 */
export function healthRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { healthService: health } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    // Ainda sem nenhuma verificação (servidor acabado de arrancar): verifica já.
    app.get('/', async (request) => {
      const snapshot = health.snapshot ?? (await health.check());
      return {
        ...snapshot,
        alerts: health.alerts(pickLanguage(request.headers['accept-language'])),
      };
    });

    // Pequeno, para a app mostrar o aviso sem ler os discos.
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
