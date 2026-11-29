import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';

/**
 * /api/v1/admin/access — acesso de fora de casa (só o admin): estado, Tailscale com HTTPS,
 * domínio público com Let's Encrypt e a porta HTTPS. Os certificados pedem-se em segundo
 * plano: a app vai perguntando o estado.
 */
export function accessRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { accessService: access } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => access.status());

    app.put<{ Body: { enabled: boolean } }>(
      '/tailscale',
      {
        schema: {
          body: {
            type: 'object',
            required: ['enabled'],
            additionalProperties: false,
            properties: { enabled: { type: 'boolean' } },
          },
        },
      },
      async (request) => {
        if (request.body.enabled) access.enableTailscale();
        else await access.disableTailscale();
        return access.status();
      },
    );

    app.put<{ Body: { domain: string; email: string; publicOnly: boolean } }>(
      '/domain',
      {
        schema: {
          body: {
            type: 'object',
            required: ['domain', 'email'],
            additionalProperties: false,
            properties: {
              domain: { type: 'string', minLength: 4, maxLength: 253 },
              email: { type: 'string', format: 'email', maxLength: 254 },
              publicOnly: { type: 'boolean', default: true },
            },
          },
        },
        config: { rateLimit: { max: 5, timeWindow: '1 minute' } },
      },
      async (request) => {
        await access.setDomain(request.body);
        return access.status();
      },
    );

    app.delete('/domain', async () => {
      await access.removeDomain();
      return access.status();
    });

    app.patch<{ Body: { domainPublicOnly?: boolean; httpsPort?: number } }>(
      '/',
      {
        schema: {
          body: {
            type: 'object',
            additionalProperties: false,
            properties: {
              domainPublicOnly: { type: 'boolean' },
              httpsPort: { type: 'integer', minimum: 1, maximum: 65535 },
            },
          },
        },
      },
      async (request) => {
        const { domainPublicOnly, httpsPort } = request.body;
        if (domainPublicOnly !== undefined) access.setPublicOnly(domainPublicOnly);
        if (httpsPort !== undefined) await access.setHttpsPort(httpsPort);
        return access.status();
      },
    );
  };
}

/** /api/v1/access/public-url — para a app montar os links públicos com o endereço certo. */
export function publicUrlRoute(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    app.get('/public-url', { onRequest: [guards.authenticate] }, async () => ({
      publicUrl: container.accessService.publicUrl(),
    }));
  };
}
