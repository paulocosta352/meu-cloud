import crypto from 'node:crypto';
import path from 'node:path';
import fs from 'node:fs';
import jwt from '@fastify/jwt';
import multipart from '@fastify/multipart';
import rateLimit from '@fastify/rate-limit';
import compress from '@fastify/compress';
import fastifyStatic from '@fastify/static';
import Fastify, { type FastifyInstance, type FastifyServerOptions } from 'fastify';
import type { Container } from './container.ts';
import { AppError } from './errors/app-error.ts';
import { trashRoutes } from './modules/trash/trash.routes.ts';
import { uploadsRoutes } from './modules/uploads/uploads.routes.ts';
import { linksRoutes, publicRoutes } from './modules/links/links.routes.ts';
import { sharesRoutes } from './modules/shares/shares.routes.ts';
import { favoritesRoutes } from './modules/favorites/favorites.routes.ts';
import { migrationRoutes } from './modules/storage/migration.routes.ts';
import { externalRoutes } from './modules/external/external.routes.ts';
import { analysisRoutes } from './modules/analysis/analysis.routes.ts';
import { versionsRoutes } from './modules/versions/versions.routes.ts';
import { photosRoutes } from './modules/photos/photos.routes.ts';
import { contentRoutes } from './modules/content/content.routes.ts';
import { vaultRoutes } from './modules/vault/vault.routes.ts';
import { gameDiskRoutes } from './modules/gamedisk/gamedisk.routes.ts';
import { updatesRoutes } from './modules/updates/updates.routes.ts';
import { disksRoutes } from './modules/disks/disks.routes.ts';
import { accessRoutes, publicUrlRoute } from './modules/access/access.routes.ts';
import { allowedOnPublicDomain } from './modules/access/access.service.ts';
import { backupRoutes } from './modules/backup/backup.routes.ts';
import { healthRoutes } from './modules/health/health.routes.ts';
import { networkRoutes } from './modules/network/network.routes.ts';
import { fileRequestsRoutes, publicRequestsRoutes } from './modules/requests/requests.routes.ts';
import { registerErrorHandling } from './errors/error-handler.ts';
import { createAuthGuards } from './http/auth-guards.ts';
import { authRoutes } from './modules/auth/auth.routes.ts';
import { filesRoutes } from './modules/files/files.routes.ts';
import { invitesRoutes } from './modules/invites/invites.routes.ts';
import { systemRoutes } from './modules/system/system.routes.ts';
import { usersRoutes } from './modules/users/users.routes.ts';
import { legalRoutes } from './legal/legal.routes.ts';

export const API_PREFIX = '/api/v1';
const MAX_FILES_PER_UPLOAD = 50;

const TRASH_PURGE_INTERVAL_MS = 60 * 1000;

/**
 * Content policy for the web app (Flutter): only code from this server itself. The
 * 'wasm-unsafe-eval' is for the graphics engine (WebAssembly); no third-party scripts.
 */
// Outside the server, the web app only fetches the Photos map tiles (OpenStreetMap) and
// Flutter's fallback fonts (fonts.gstatic.com); Flutter uses fetch for both.
export const WEB_CSP = [
  "default-src 'self'",
  "script-src 'self' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https://tile.openstreetmap.org",
  "media-src 'self' blob:",
  "font-src 'self' data: https://fonts.gstatic.com",
  "connect-src 'self' blob: data: https://tile.openstreetmap.org https://fonts.gstatic.com",
  "worker-src 'self' blob:",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join('; ');

/** Security headers for every response (CSP, clickjacking, Referer, HSTS). */
export function setSecurityHeaders(
  https: boolean,
  set: (name: string, value: string) => void,
): void {
  set('Content-Security-Policy', WEB_CSP);
  set('X-Content-Type-Options', 'nosniff');
  // Don't let other sites frame the app (clickjacking).
  set('X-Frame-Options', 'DENY');
  // Public links carry the token in the URL: don't leak it to other sites.
  set('Referrer-Policy', 'no-referrer');
  set('Cross-Origin-Opener-Policy', 'same-origin');
  set('Permissions-Policy', 'camera=(), microphone=(), geolocation=(), payment=()');
  // With HTTPS: the browser never tries HTTP on this host again (1 year).
  if (https) set('Strict-Transport-Security', 'max-age=31536000');
}

/**
 * Builds the Fastify application (without starting to listen).
 * Kept separate from server.ts so tests can create an app and send requests
 * without opening network ports.
 */
export async function buildApp(
  container: Container,
  options: { logger?: FastifyServerOptions['logger'] } = {},
): Promise<FastifyInstance> {
  const { config } = container;

  const app = Fastify({
    logger: options.logger ?? false,
    // Every request gets a unique id, shown in the logs and in error responses.
    genReqId: () => crypto.randomUUID(),
  });

  app.decorateRequest('currentUser', null);
  app.addHook('onSend', async (request, reply) => {
    reply.header('X-Request-Id', request.id);
    setSecurityHeaders(request.protocol === 'https', (name, value) => {
      // Anything that already set its own (e.g. sandboxed served files) keeps it.
      if (!reply.hasHeader(name)) reply.header(name, value);
    });
  });

  // Compressed responses (brotli or gzip, per Accept-Encoding) from 1 KB up:
  // JSON lists and the web UI get 5-15x smaller. User files are not compressed
  // (sendFile marks them no-transform: Range and progress stay intact).
  await app.register(compress, { encodings: ['br', 'gzip'], respectNoTransform: true });

  // Web UI (compiled Flutter Web), served by the server itself at the root "/".
  const serveWebApp = fs.existsSync(path.join(config.webDir, 'index.html'));
  registerErrorHandling(app, { serveWebApp });
  if (serveWebApp) {
    // preCompressed: if the installer left main.dart.js.br/.gz, send them as-is.
    await app.register(fastifyStatic, {
      root: config.webDir,
      wildcard: false,
      preCompressed: true,
    });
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

  // Public domain in "public links only" mode: nothing else exists under that name.
  app.addHook('onRequest', async (request) => {
    if (
      container.accessService.isRestrictedHost(request.hostname, request.ip) &&
      !allowedOnPublicDomain(request.method, request.url)
    ) {
      throw new AppError('ROUTE_NOT_FOUND');
    }
  });

  // Switching disks: read-only. Browsing and downloading still work; everything else waits
  // (so nothing changes on the old disk mid-copy). Login keeps working too.
  const MIGRATION_URL = `${API_PREFIX}/admin/storage/migration`;
  app.addHook('onRequest', async (request) => {
    if (!container.migrationService.readOnly) return;
    if (['GET', 'HEAD', 'OPTIONS'].includes(request.method)) return;
    const url = request.url.split('?')[0] ?? '';
    if (url.startsWith(MIGRATION_URL) || url === `${API_PREFIX}/auth/login`) return;
    throw new AppError('STORAGE_READ_ONLY');
  });

  await app.register(systemRoutes(container, guards), { prefix: API_PREFIX });
  await app.register(authRoutes(container, guards), { prefix: `${API_PREFIX}/auth` });
  await app.register(invitesRoutes(container, guards), { prefix: `${API_PREFIX}/invites` });
  await app.register(usersRoutes(container, guards), { prefix: `${API_PREFIX}/users` });
  await app.register(filesRoutes(container, guards), { prefix: `${API_PREFIX}/files` });
  await app.register(trashRoutes(container, guards), { prefix: `${API_PREFIX}/trash` });
  await app.register(uploadsRoutes(container, guards), { prefix: `${API_PREFIX}/uploads` });
  await app.register(linksRoutes(container, guards), { prefix: `${API_PREFIX}/links` });
  await app.register(sharesRoutes(container, guards), { prefix: `${API_PREFIX}/shares` });
  await app.register(favoritesRoutes(container, guards), { prefix: `${API_PREFIX}/favorites` });
  await app.register(externalRoutes(container, guards), { prefix: `${API_PREFIX}/admin/external` });
  await app.register(analysisRoutes(container, guards), { prefix: `${API_PREFIX}/analysis` });
  await app.register(versionsRoutes(container, guards), { prefix: `${API_PREFIX}/versions` });
  await app.register(photosRoutes(container, guards), { prefix: `${API_PREFIX}/photos` });
  await app.register(contentRoutes(container, guards), { prefix: `${API_PREFIX}/content` });
  await app.register(vaultRoutes(container, guards), { prefix: `${API_PREFIX}/vault` });
  await app.register(networkRoutes(container, guards), { prefix: `${API_PREFIX}/network` });
  await app.register(healthRoutes(container, guards), { prefix: `${API_PREFIX}/admin/health` });
  await app.register(backupRoutes(container, guards), { prefix: `${API_PREFIX}/admin/backup` });
  await app.register(accessRoutes(container, guards), { prefix: `${API_PREFIX}/admin/access` });
  await app.register(disksRoutes(container, guards), { prefix: `${API_PREFIX}/admin/disks` });
  await app.register(gameDiskRoutes(container, guards), {
    prefix: `${API_PREFIX}/admin/game-disks`,
  });
  await app.register(updatesRoutes(container, guards), { prefix: `${API_PREFIX}/admin/updates` });
  await app.register(publicUrlRoute(container, guards), { prefix: `${API_PREFIX}/access` });
  await app.register(fileRequestsRoutes(container, guards), {
    prefix: `${API_PREFIX}/file-requests`,
  });
  // No session: whoever received a file request uploads through here.
  await app.register(publicRequestsRoutes(container), {
    prefix: `${API_PREFIX}/public/requests`,
  });
  await app.register(migrationRoutes(container, guards), {
    prefix: `${API_PREFIX}/admin/storage`,
  });
  // The app asks this on startup: once the server is configured, there is no wizard.
  app.get(`${API_PREFIX}/setup/status`, async () => ({ setup: false }));
  // No session: the License and Terms (to read before accepting).
  await app.register(legalRoutes(), { prefix: `${API_PREFIX}/legal` });
  // No session: what someone opening a public link sees.
  await app.register(publicRoutes(container), { prefix: `${API_PREFIX}/public` });

  // Every minute: Trash older than 2 h and abandoned uploads.
  const purgeTimer = setInterval(() => {
    // Nothing is deleted during a disk switch (the copy must stay identical).
    if (container.migrationService.readOnly) return;
    container.trashService
      .purgeExpired()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a limpar o Lixo'));
    // Resumable uploads abandoned for more than 24 h.
    container.uploadsService
      .purgeStale()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a limpar envios abandonados'));
    // File versions older than the retention period.
    container.versionsService
      .purgeExpired()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a limpar versões antigas'));
    // Expired file requests.
    try {
      container.fileRequestsService.purgeExpired();
    } catch (err) {
      app.log.error({ err }, 'Falha a limpar pedidos de ficheiros expirados');
    }
    // Scheduled automatic backups (one at a time).
    try {
      container.backupService.tick();
    } catch (err) {
      app.log.error({ err }, 'Falha a começar o backup automático');
    }
    // Expired public links.
    try {
      container.linksService.purgeExpired();
    } catch (err) {
      app.log.error({ err }, 'Falha a limpar links expirados');
    }
  }, TRASH_PURGE_INTERVAL_MS);
  purgeTimer.unref(); // doesn't keep the process alive

  // Disk health: first check shortly after startup, then every N minutes.
  const healthEvery = config.healthCheckMinutes * 60_000;
  const checkHealth = () => {
    container.healthService
      .check()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a verificar a saúde dos discos'));
  };
  const healthStart = healthEvery > 0 ? setTimeout(checkHealth, 10_000) : undefined;
  const healthTimer = healthEvery > 0 ? setInterval(checkHealth, healthEvery) : undefined;
  healthStart?.unref();
  healthTimer?.unref();

  // Updates: check once a day and, if the admin enabled auto-install, install at 04:00.
  // Doesn't run in tests (it would go to the internet).
  const updatesEvery = process.env.VITEST ? 0 : 3_600_000;
  const checkUpdates = () => {
    container.updatesService
      .tick()
      .catch((err: unknown) => app.log.error({ err }, 'Falha a procurar atualizações'));
  };
  const updatesStart = updatesEvery > 0 ? setTimeout(checkUpdates, 60_000) : undefined;
  const updatesTimer = updatesEvery > 0 ? setInterval(checkUpdates, updatesEvery) : undefined;
  updatesStart?.unref();
  updatesTimer?.unref();

  app.addHook('onClose', async () => {
    clearInterval(purgeTimer);
    clearTimeout(healthStart);
    clearInterval(healthTimer);
    clearTimeout(updatesStart);
    clearInterval(updatesTimer);
    await container.accessService.stop();
    container.networkMonitor.stop();
  });

  return app;
}
