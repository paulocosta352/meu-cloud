import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import type { AuthGuards } from '../../http/auth-guards.ts';
import type { Space } from '../../storage/storage-layout.ts';
import { resolveContext } from '../files/files.routes.ts';
import { sendFile } from '../files/send-file.ts';

const scope = {
  space: { type: 'string', enum: ['personal', 'shared'], default: 'personal' },
  share: { type: 'integer', minimum: 1 },
  external: { type: 'integer', minimum: 1 },
} as const;
const pathProperty = { type: 'string', minLength: 1, maxLength: 4096 } as const;

type Query = { space: Space; share?: number; external?: number; path: string };

/** /api/v1/versions — versões anteriores de um ficheiro: listar, descarregar, restaurar. */
export function versionsRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { versionsService: versions } = container;
    app.addHook('onRequest', guards.authenticate);

    app.get<{ Querystring: Query }>(
      '/',
      {
        schema: {
          querystring: {
            type: 'object',
            required: ['path'],
            additionalProperties: false,
            properties: { ...scope, path: pathProperty },
          },
        },
      },
      async (request) => ({
        versions: await versions.list(resolveContext(container, request), request.query.path),
      }),
    );

    app.get<{ Querystring: Query & { id: number } }>(
      '/download',
      {
        schema: {
          querystring: {
            type: 'object',
            required: ['path', 'id'],
            additionalProperties: false,
            properties: { ...scope, path: pathProperty, id: { type: 'integer', minimum: 1 } },
          },
        },
      },
      async (request, reply) => {
        const file = await versions.file(
          resolveContext(container, request),
          request.query.path,
          request.query.id,
        );
        return sendFile(reply, file, request.headers.range, 'attachment');
      },
    );

    // Restaurar mexe no ficheiro: exige poder editar (numa pasta partilhada).
    app.post<{ Querystring: Omit<Query, 'path'>; Body: { path: string; id: number } }>(
      '/restore',
      {
        schema: {
          querystring: { type: 'object', additionalProperties: false, properties: scope },
          body: {
            type: 'object',
            required: ['path', 'id'],
            additionalProperties: false,
            properties: { path: pathProperty, id: { type: 'integer', minimum: 1 } },
          },
        },
      },
      async (request, reply) => {
        await versions.restore(
          resolveContext(container, request, true),
          request.body.path,
          request.body.id,
        );
        return reply.status(204).send();
      },
    );
  };
}
