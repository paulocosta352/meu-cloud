import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import type { Space } from '../../storage/storage-layout.ts';
import { resolveContext } from '../files/files.routes.ts';

const scope = {
  space: { type: 'string', enum: ['personal', 'shared'], default: 'personal' },
  share: { type: 'integer', minimum: 1 },
  external: { type: 'integer', minimum: 1 },
} as const;

type ScopeQuery = { space: Space; share?: number; external?: number };

/**
 * /api/v1/analysis — análise de espaço do espaço indicado (como nas rotas de ficheiros:
 * `space`, `share` ou `external`). Para apagar duplicados usa-se o `POST /files/trash` normal.
 */
export function analysisRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { analysisService: analysis } = container;
    app.addHook('onRequest', guards.authenticate);

    const querystring = { type: 'object', additionalProperties: false, properties: scope } as const;

    app.get<{ Querystring: ScopeQuery }>('/', { schema: { querystring } }, async (request) =>
      analysis.status(resolveContext(container, request)),
    );

    app.post<{ Querystring: ScopeQuery }>(
      '/',
      { schema: { querystring } },
      async (request, reply) =>
        reply.status(202).send(await analysis.start(resolveContext(container, request))),
    );

    // Tamanho de cada subpasta de `path` (da última análise), para ir entrando nelas.
    app.get<{ Querystring: ScopeQuery & { path?: string } }>(
      '/folders',
      {
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: { ...scope, path: { type: 'string', maxLength: 4096, default: '' } },
          },
        },
      },
      async (request) => ({
        folders: analysis.folders(resolveContext(container, request), request.query.path ?? ''),
      }),
    );
  };
}
