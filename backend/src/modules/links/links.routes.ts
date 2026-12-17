import type { FastifyInstance, FastifyPluginAsync, FastifyRequest } from 'fastify';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import { context } from '../files/files.routes.ts';
import { sendFile } from '../files/send-file.ts';
import { THUMBNAIL_SIZES, type ThumbnailSize } from '../files/thumbnail.service.ts';
import type { TokenPayload } from '../../types/fastify.d.ts';
import type { ShareLink } from './links.repository.ts';
import { LINK_EXPIRY_DAYS } from './links.service.ts';

/** How long access to a password-protected link lasts after entering the password. */
export const LINK_ACCESS_TTL = '1h';

const pathProperty = { type: 'string', maxLength: 4096, default: '' } as const;

const createSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: { type: 'string', enum: SPACES, default: 'personal' } },
  },
  body: {
    type: 'object',
    required: ['path'],
    additionalProperties: false,
    properties: {
      path: { type: 'string', minLength: 1, maxLength: 4096 },
      expiresInDays: {
        anyOf: [{ type: 'integer', enum: LINK_EXPIRY_DAYS }, { type: 'null' }],
        default: 7,
      },
      password: { type: 'string', maxLength: 200 },
    },
  },
} as const;

const tokenParams = {
  type: 'object',
  required: ['token'],
  properties: { token: { type: 'string', minLength: 3, maxLength: 100 } },
} as const;

const publicQuery = {
  type: 'object',
  additionalProperties: false,
  properties: { path: pathProperty, access: { type: 'string', maxLength: 2000 } },
} as const;

type CreateRequest = {
  Querystring: { space: Space };
  Body: { path: string; expiresInDays: number | null; password?: string };
};
type PublicRequest = {
  Params: { token: string };
  Querystring: { path: string; access?: string };
};

/** /api/v1/links — signed-in users' public links: create, list, revoke. */
export function linksRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { linksService } = container;
    app.addHook('onRequest', guards.authenticate);

    app.post<CreateRequest>('/', { schema: createSchema }, async (request, reply) => {
      const { path, expiresInDays, password } = request.body;
      const link = await linksService.create(context(request), path, { expiresInDays, password });
      return reply.status(201).send({ link });
    });

    app.get('/', async (request) => ({ links: linksService.listMine(currentUser(request).id) }));

    app.delete<{ Params: { id: number } }>(
      '/:id',
      {
        schema: {
          params: { type: 'object', properties: { id: { type: 'integer', minimum: 1 } } },
        },
      },
      async (request, reply) => {
        const user = currentUser(request);
        linksService.revoke(user.id, user.role === 'admin', request.params.id);
        return reply.status(204).send();
      },
    );
  };
}

/**
 * /api/v1/public/:token — what someone opening a public link sees (NO session).
 * Password-protected links: `POST /unlock` grants 1 h of access (`?access=...`) to that link only.
 */
export function publicRoutes(container: Container): FastifyPluginAsync {
  return async (app) => {
    const { linksService, config } = container;
    const rateLimited = {
      rateLimit: { max: config.authRateLimitPerMinute, timeWindow: '1 minute' },
    };

    /** The request's link; if it has a password, requires the access granted by /unlock. */
    function open(app: FastifyInstance, request: FastifyRequest<PublicRequest>): ShareLink {
      const link = linksService.resolve(request.params.token);
      if (link.passwordHash === null) return link;
      const access = request.query.access;
      if (access === undefined) throw new AppError('LINK_PASSWORD_REQUIRED');
      let payload: TokenPayload;
      try {
        payload = app.jwt.verify<TokenPayload>(access);
      } catch {
        throw new AppError('LINK_PASSWORD_REQUIRED');
      }
      if (payload.scope !== 'share' || payload.link !== link.id) {
        throw new AppError('LINK_PASSWORD_REQUIRED');
      }
      return link;
    }

    // Info about the shared item. With a password and no access, it only says one is needed.
    app.get<PublicRequest>(
      '/:token',
      { schema: { params: tokenParams, querystring: publicQuery } },
      async (request) => {
        const link = linksService.resolve(request.params.token);
        try {
          open(app, request);
        } catch (err) {
          if (err instanceof AppError && err.code === 'LINK_PASSWORD_REQUIRED') {
            return { needsPassword: true, expiresAt: link.expiresAt };
          }
          throw err;
        }
        return linksService.info(link);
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
        config: rateLimited,
      },
      async (request) => {
        const link = linksService.resolve(request.params.token);
        await linksService.checkPassword(link, request.body.password);
        const access = app.jwt.sign(
          { sub: '0', ver: 0, scope: 'share', link: link.id },
          { expiresIn: LINK_ACCESS_TTL },
        );
        return { access, expiresIn: LINK_ACCESS_TTL };
      },
    );

    app.get<PublicRequest>(
      '/:token/files',
      { schema: { params: tokenParams, querystring: publicQuery } },
      async (request) => linksService.list(open(app, request), request.query.path),
    );

    for (const [route, disposition] of [
      ['/:token/view', 'inline'],
      ['/:token/download', 'attachment'],
    ] as const) {
      app.get<PublicRequest>(
        route,
        { schema: { params: tokenParams, querystring: publicQuery } },
        async (request, reply) => {
          const file = await linksService.getFile(open(app, request), request.query.path);
          return sendFile(reply, file, request.headers.range, disposition);
        },
      );
    }

    app.get<PublicRequest & { Querystring: { size: ThumbnailSize } }>(
      '/:token/thumbnail',
      {
        schema: {
          params: tokenParams,
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: {
              ...publicQuery.properties,
              size: { type: 'string', enum: THUMBNAIL_SIZES, default: THUMBNAIL_SIZES[0] },
            },
          },
        },
      },
      async (request, reply) => {
        const file = await linksService.getFile(open(app, request), request.query.path);
        const image = await container.thumbnailService.thumbnail(file, request.query.size);
        return reply
          .header('Content-Type', 'image/webp')
          .header('Cache-Control', 'private, max-age=3600')
          .send(image);
      },
    );
  };
}
