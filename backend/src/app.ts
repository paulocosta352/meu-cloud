import crypto from 'node:crypto';
import path from 'node:path';
import fs from 'node:fs';
import jwt from '@fastify/jwt';
import multipart from '@fastify/multipart';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import Fastify, { type FastifyInstance, type FastifyServerOptions } from 'fastify';
import type { Container } from './container.ts';
import { AppError } from './errors/app-error.ts';
import { trashRoutes } from './modules/trash/trash.routes.ts';
import { registerErrorHandling } from './errors/error-handler.ts';
import { createAuthGuards } from './http/auth-guards.ts';
import { authRoutes } from './modules/auth/auth.routes.ts';
import { filesRoutes } from './modules/files/files.routes.ts';
import { invitesRoutes } from './modules/invites/invites.routes.ts';
import { systemRoutes } from './modules/system/system.routes.ts';
import { usersRoutes } from './modules/users/users.routes.ts';

export const API_PREFIX = '/api/v1';
const MAX_FILES_PER_UPLOAD = 50;

const TRASH_PURGE_INTERVAL_MS = 60 * 1000;

/**
 * Constrói a aplicação Fastify (sem a pôr a escutar).
 * Separado do server.ts para os testes poderem criar uma app e fazer pedidos
 * sem abrir portas de rede.
 */
export async function buildApp(
  container: Container,
  options: { logger?: FastifyServerOptions['logger'] } = {},
): Promise<FastifyInstance> {
  const { config } = container;

  const app = Fastify({
    logger: options.logger ?? false,
    // Cada pedido recebe um id único, que aparece nos logs e nas respostas de erro.
    genReqId: () => crypto.randomUUID(),
  });

  app.decorateRequest('currentUser', null);
  app.addHook('onSend', async (request, reply) => {
    reply.header('X-Request-Id', request.id);
  });

  // Interface web (Flutter Web compilado), servida pelo próprio servidor na raiz "/".
  const serveWebApp = fs.existsSync(path.join(config.webDir, 'index.html'));
  registerErrorHandling(app, { serveWebApp });
  if (serveWebApp) {
    await app.register(fastifyStatic, { root: config.webDir, wildcard: false });
  }

  await app.register(rateLimit, {
    global: false,
    errorResponseBuilder: (_request, context) =>
      new AppError('RATE_LIMITED', {
        details: { retryAfterSeconds: Math.ceil(context.ttl / 1000) },
      }),
  });
  await app.register(jwt, { secret: config.jwtSecret, sign: { expiresIn: config.jwtExpiresIn } });
  await app.register(multipart, {
    limits: { fileSize: config.maxFileSizeBytes, files: MAX_FILES_PER_UPLOAD },
  });

  const guards = createAuthGuards(app, container.authService);

  await app.register(systemRoutes(container, guards), { prefix: API_PREFIX });
  await app.register(authRoutes(container, guards), { prefix: `${API_PREFIX}/auth` });
  await app.register(invitesRoutes(container, guards), { prefix: `${API_PREFIX}/invites` });
  await app.register(usersRoutes(container, guards), { prefix: `${API_PREFIX}/users` });
  await app.register(filesRoutes(container, guards), { prefix: `${API_PREFIX}/files` });
  await app.register(trashRoutes(container, guards), { prefix: `${API_PREFIX}/trash` });

  // Lixo: a cada minuto apaga de vez o que passou das 2 h.
  const purgeTimer = setInterval(() => {
    container.trashService
      .purgeExpired()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a limpar o Lixo'));
  }, TRASH_PURGE_INTERVAL_MS);
  purgeTimer.unref(); // não impede o processo de terminar
  app.addHook('onClose', async () => clearInterval(purgeTimer));

  return app;
}
