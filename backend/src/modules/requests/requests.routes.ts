import type { FastifyInstance, FastifyPluginAsync, FastifyRequest } from 'fastify';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import type { TokenPayload } from '../../types/fastify.d.ts';
import { quotaExceeded } from '../storage/quota.service.ts';
import { REQUEST_EXPIRY_DAYS, type FileRequest } from './requests.service.ts';

const ACCESS_TTL = '1h';

const tokenParams = {
  type: 'object',
  required: ['token'],
  properties: { token: { type: 'string', minLength: 3, maxLength: 100 } },
} as const;

/** /api/v1/file-requests — os pedidos de ficheiros de quem tem sessão. */
export function fileRequestsRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { fileRequestsService: requests } = container;
    app.addHook('onRequest', guards.authenticate);

    app.post<{
      Querystring: { space: Space };
      Body: { path: string; title: string; expiresInDays: number | null; password?: string };
    }>(
      '/',
      {
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: { space: { type: 'string', enum: SPACES, default: 'personal' } },
          },
          body: {
            type: 'object',
            required: ['path', 'title', 'expiresInDays'],
            additionalProperties: false,
            properties: {
              path: { type: 'string', maxLength: 4096 },
              title: { type: 'string', minLength: 1, maxLength: 200 },
              expiresInDays: {
                anyOf: [{ type: 'integer', enum: REQUEST_EXPIRY_DAYS }, { type: 'null' }],
              },
              password: { type: 'string', maxLength: 200 },
            },
          },
        },
      },
      async (request, reply) => {
        const { path, ...options } = request.body;
        const created = await requests.create(
          { userId: currentUser(request).id, space: request.query.space },
          path,
          options,
        );
        return reply.status(201).send({ request: created });
      },
    );

    app.get('/', async (request) => ({ requests: requests.listMine(currentUser(request).id) }));

    app.delete<{ Params: { id: number } }>(
      '/:id',
      {
        schema: {
          params: {
            type: 'object',
            required: ['id'],
            properties: { id: { type: 'integer', minimum: 1 } },
          },
        },
      },
      async (request, reply) => {
        requests.revoke(currentUser(request).id, request.params.id);
        return reply.status(204).send();
      },
    );
  };
}

type PublicRequest = {
  Params: { token: string };
  Querystring: { access?: string; from?: string };
};

/** /api/v1/public/requests — o que vê quem recebeu o link (sem conta). */
export function publicRequestsRoutes(container: Container): FastifyPluginAsync {
  return async (app) => {
    const { fileRequestsService: requests, config } = container;
    const limited = { rateLimit: { max: config.authRateLimitPerMinute, timeWindow: '1 minute' } };
    const publicQuery = {
      type: 'object',
      additionalProperties: false,
      properties: {
        access: { type: 'string', maxLength: 2000 },
        from: { type: 'string', maxLength: 100 },
      },
    } as const;

    /** O pedido; se tiver password, exige o acesso dado pelo /unlock. */
    function open(app: FastifyInstance, request: FastifyRequest<PublicRequest>): FileRequest {
      const r = requests.resolve(request.params.token);
      if (r.passwordHash === null) return r;
      const access = request.query.access;
      if (access === undefined) throw new AppError('LINK_PASSWORD_REQUIRED');
      let payload: TokenPayload;
      try {
        payload = app.jwt.verify<TokenPayload>(access);
      } catch {
        throw new AppError('LINK_PASSWORD_REQUIRED');
      }
      if (payload.scope !== 'request' || payload.request !== r.id) {
        throw new AppError('LINK_PASSWORD_REQUIRED');
      }
      return r;
    }

    app.get<PublicRequest>(
      '/:token',
      { schema: { params: tokenParams, querystring: publicQuery } },
      async (request) => {
        const r = requests.resolve(request.params.token);
        let needsPassword = false;
        try {
          open(app, request);
        } catch (err) {
          if (!(err instanceof AppError && err.code === 'LINK_PASSWORD_REQUIRED')) throw err;
          needsPassword = true;
        }
        return requests.info(r, needsPassword);
      },
    );

    app.post<{ Params: { token: string }; Body: { password: string } }>(
      '/:token/unlock',
      {
        schema: {
          params: tokenParams,
          body: {
            type: 'object',
            required: ['password'],
            additionalProperties: false,
            properties: { password: { type: 'string', maxLength: 200 } },
          },
        },
        config: limited,
      },
      async (request) => {
        const r = requests.resolve(request.params.token);
        await requests.checkPassword(r, request.body.password);
        const access = app.jwt.sign(
          { sub: '0', ver: 0, scope: 'request', request: r.id },
          { expiresIn: ACCESS_TTL },
        );
        return { access };
      },
    );

    // Enviar ficheiros (multipart). Não devolve nada sobre o que está na pasta.
    app.post<PublicRequest>(
      '/:token/upload',
      { schema: { params: tokenParams, querystring: publicQuery }, config: limited },
      async (request, reply) => {
        const r = open(app, request);
        const { ctx, folder } = requests.target(r, request.query.from);
        const allowance = await container.quotaService.allowance(ctx.space, ctx.userId);
        const saved = await container.filesService.upload(ctx, folder, request.files(), {
          bytes: allowance.bytes,
          error: () => quotaExceeded(allowance.limitedBy),
        });
        if (saved.length === 0) throw new AppError('NO_FILES_UPLOADED');
        container.usageTracker.invalidate(ctx.space === 'shared' ? 'shared' : ctx.userId);
        return reply.status(201).send({ received: saved.map((f) => f.name) });
      },
    );
  };
}
