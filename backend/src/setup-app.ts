import { legalRoutes } from './legal/legal.routes.ts';
import { setSecurityHeaders } from './app.ts';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import jwt from '@fastify/jwt';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import Fastify, { type FastifyInstance, type FastifyServerOptions } from 'fastify';
import { API_PREFIX } from './app.ts';
import { AppError } from './errors/app-error.ts';
import { registerErrorHandling } from './errors/error-handler.ts';
import { setupRoutes } from './modules/setup/setup.routes.ts';
import type { SetupService } from './modules/setup/setup.service.ts';

/**
 * App do "modo de configuração": só o assistente inicial (e o site, que o mostra).
 * Corre enquanto falta escolher o armazenamento ou criar o administrador; depois o
 * servidor fecha-a e arranca a app completa na mesma porta.
 */
export async function buildSetupApp(
  setup: SetupService,
  options: {
    jwtSecret: string;
    webDir: string;
    onDone: () => void;
    logger?: FastifyServerOptions['logger'];
  },
): Promise<FastifyInstance> {
  const app = Fastify({ logger: options.logger ?? false, genReqId: () => crypto.randomUUID() });
  app.addHook('onSend', async (request, reply) => {
    setSecurityHeaders(request.protocol === 'https', (name, value) => {
      if (!reply.hasHeader(name)) reply.header(name, value);
    });
  });

  const serveWebApp = fs.existsSync(path.join(options.webDir, 'index.html'));
  registerErrorHandling(app, { serveWebApp });
  if (serveWebApp) {
    await app.register(fastifyStatic, { root: options.webDir, wildcard: false });
  }
  await app.register(rateLimit, {
    global: false,
    errorResponseBuilder: (_request, context) =>
      new AppError('RATE_LIMITED', {
        details: { retryAfterSeconds: Math.ceil(context.ttl / 1000) },
      }),
  });
  await app.register(jwt, { secret: options.jwtSecret });

  // A app (no telemóvel) liga-se pelo /health: responde, para se saber que é este servidor.
  app.get(`${API_PREFIX}/health`, async () => ({
    status: 'setup',
    time: new Date().toISOString(),
  }));
  await app.register(setupRoutes(setup, options.onDone), { prefix: `${API_PREFIX}/setup` });
  await app.register(legalRoutes(), { prefix: `${API_PREFIX}/legal` });
  return app;
}
