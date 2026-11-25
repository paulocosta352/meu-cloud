import type { FastifyPluginAsync, FastifyRequest } from 'fastify';
import type { Container } from '../../container.ts';
import {
  currentUser,
  FILE_LINK_TTL,
  issueFileToken,
  type AuthGuards,
} from '../../http/auth-guards.ts';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import type { SpaceContext } from './files.service.ts';
import { quotaExceeded } from '../storage/quota.service.ts';
import { sendFile } from './send-file.ts';

interface SpaceQuery {
  space: Space;
  path: string;
}

/** Folga para os cabeçalhos do multipart ao comparar o Content-Length com a quota. */
const MULTIPART_OVERHEAD = 64 * 1024;

const spaceProperty = { type: 'string', enum: SPACES, default: 'personal' } as const;
const pathProperty = { type: 'string', maxLength: 1024, default: '' } as const;

/** ?space=personal|shared&path=... (path opcional: raiz do espaço) */
const folderQuery = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: spaceProperty, path: pathProperty },
  },
} as const;

/** ?space=...&path=... (path obrigatório: aponta para um ficheiro/pasta concreto) */
const itemQuery = {
  querystring: {
    type: 'object',
    required: ['path'],
    additionalProperties: false,
    properties: { space: spaceProperty, path: { type: 'string', minLength: 1, maxLength: 1024 } },
  },
} as const;

/** Igual a itemQuery, mas aceita também um link assinado (?access=...). */
const linkableItemQuery = {
  querystring: {
    type: 'object',
    required: ['path'],
    additionalProperties: false,
    properties: {
      space: spaceProperty,
      path: { type: 'string', minLength: 1, maxLength: 1024 },
      access: { type: 'string', minLength: 1, maxLength: 2048 },
    },
  },
} as const;

const createFolderSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: spaceProperty },
  },
  body: {
    type: 'object',
    required: ['name'],
    additionalProperties: false,
    properties: { path: pathProperty, name: { type: 'string', minLength: 1, maxLength: 255 } },
  },
} as const;

function context(request: FastifyRequest<{ Querystring: { space: Space } }>): SpaceContext {
  return { userId: currentUser(request).id, space: request.query.space };
}

/** /api/v1/files — listar, enviar, descarregar, ver, criar pastas e apagar. */
export function filesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { filesService } = container;
    // onRequest corre ANTES de ler o corpo: um upload sem login é recusado logo de início.
    app.addHook('onRequest', guards.authenticate);

    // Listar o conteúdo de uma pasta
    app.get<{ Querystring: SpaceQuery }>('/', { schema: folderQuery }, async (request) => {
      const { path, entries } = await filesService.list(context(request), request.query.path);
      return { space: request.query.space, path, entries };
    });

    // Enviar um ou mais ficheiros (multipart/form-data)
    app.post<{ Querystring: SpaceQuery }>(
      '/upload',
      { schema: folderQuery },
      async (request, reply) => {
        const ctx = context(request);
        const allowance = await container.quotaService.allowance(ctx.space, ctx.userId);
        const error = () => quotaExceeded(allowance.limitedBy);
        // Se o tamanho anunciado já não cabe, recusa logo (sem esperar pelo envio todo).
        // A folga cobre os cabeçalhos do multipart; o limite exato é aplicado durante o envio.
        const announced = Number(request.headers['content-length'] ?? 0);
        if (allowance.bytes !== Infinity && announced > allowance.bytes + MULTIPART_OVERHEAD) {
          throw error();
        }
        const uploaded = await filesService.upload(ctx, request.query.path, request.files(), {
          bytes: allowance.bytes,
          error,
        });
        return reply.status(201).send({ uploaded });
      },
    );

    // Descarregar (guardar o ficheiro)
    app.get<{ Querystring: SpaceQuery }>(
      '/download',
      { schema: linkableItemQuery, config: { allowFileLink: true } },
      async (request, reply) => {
        const file = await filesService.getFile(context(request), request.query.path);
        return sendFile(reply, file, request.headers.range, 'attachment');
      },
    );

    // Ver (imagem, vídeo, PDF... com o tipo MIME real e suporte a Range)
    app.get<{ Querystring: SpaceQuery }>(
      '/view',
      { schema: linkableItemQuery, config: { allowFileLink: true } },
      async (request, reply) => {
        const file = await filesService.getFile(context(request), request.query.path);
        return sendFile(reply, file, request.headers.range, 'inline');
      },
    );

    // Link assinado para um ficheiro: usado onde não dá para enviar o cabeçalho Authorization
    // (ex.: <video> e downloads no browser). Válido 15 minutos e só para ESTE ficheiro.
    app.post<{ Querystring: SpaceQuery }>('/link', { schema: itemQuery }, async (request) => {
      await filesService.getFile(context(request), request.query.path); // tem de existir
      const user = container.usersRepository.findById(currentUser(request).id)!;
      const access = issueFileToken(app, user, request.query.space, request.query.path);
      return { access, expiresIn: FILE_LINK_TTL };
    });

    // Criar pasta
    app.post<{ Querystring: { space: Space }; Body: { path: string; name: string } }>(
      '/folders',
      { schema: createFolderSchema },
      async (request, reply) => {
        const folder = await filesService.createFolder(
          context(request),
          request.body.path,
          request.body.name,
        );
        return reply.status(201).send({ folder });
      },
    );

    // Apagar ficheiro ou pasta
    app.delete<{ Querystring: SpaceQuery }>('/', { schema: itemQuery }, async (request, reply) => {
      await filesService.remove(context(request), request.query.path);
      return reply.status(204).send();
    });
  };
}
