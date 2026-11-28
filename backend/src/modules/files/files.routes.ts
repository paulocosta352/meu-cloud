import type { FastifyPluginAsync, FastifyRequest } from 'fastify';
import type { Container } from '../../container.ts';
import {
  currentUser,
  FILE_LINK_TTL,
  issueFileToken,
  issueZipToken,
  type AuthGuards,
} from '../../http/auth-guards.ts';
import { ZipArchive } from 'archiver';
import { SPACES, type Space } from '../../storage/storage-layout.ts';
import type { SpaceContext } from './files.service.ts';
import { allowanceFor, quotaExceeded } from '../storage/quota.service.ts';
import { THUMBNAIL_SIZES, type ThumbnailSize } from './thumbnail.service.ts';
import { contentDisposition, sendFile } from './send-file.ts';

interface SpaceQuery {
  space: Space;
  share?: number;
  external?: number;
  path: string;
}

/** Folga para os cabeçalhos do multipart ao comparar o Content-Length com a quota. */
const MULTIPART_OVERHEAD = 64 * 1024;

const thumbnailQuery = {
  querystring: {
    type: 'object',
    required: ['path'],
    additionalProperties: false,
    properties: {
      space: { type: 'string', enum: SPACES, default: 'personal' },
      share: { type: 'integer', minimum: 1 },
      external: { type: 'integer', minimum: 1 },
      path: { type: 'string', minLength: 1, maxLength: 1024 },
      size: { type: 'integer', enum: THUMBNAIL_SIZES, default: 256 },
    },
  },
} as const;

interface TransferBody {
  paths: string[];
  to: { space: Space; path: string };
}

const transferSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: {
      space: { type: 'string', enum: SPACES, default: 'personal' },
      share: { type: 'integer', minimum: 1 },
      external: { type: 'integer', minimum: 1 },
    },
  },
  body: {
    type: 'object',
    required: ['paths', 'to'],
    additionalProperties: false,
    properties: {
      paths: {
        type: 'array',
        minItems: 1,
        maxItems: 1000,
        items: { type: 'string', minLength: 1, maxLength: 1024 },
      },
      to: {
        type: 'object',
        required: ['space'],
        additionalProperties: false,
        properties: {
          space: { type: 'string', enum: SPACES },
          path: { type: 'string', maxLength: 1024, default: '' },
        },
      },
    },
  },
} as const;

const trashManySchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: {
      space: { type: 'string', enum: SPACES, default: 'personal' },
      share: { type: 'integer', minimum: 1 },
      external: { type: 'integer', minimum: 1 },
    },
  },
  body: {
    type: 'object',
    required: ['paths'],
    additionalProperties: false,
    properties: {
      paths: {
        type: 'array',
        minItems: 1,
        maxItems: 1000,
        items: { type: 'string', minLength: 1, maxLength: 1024 },
      },
    },
  },
} as const;

const spaceProperty = { type: 'string', enum: SPACES, default: 'personal' } as const;
/** Pasta partilhada por outra pessoa (os caminhos passam a ser relativos a ela). */
const shareProperty = { type: 'integer', minimum: 1 } as const;
const pathProperty = { type: 'string', maxLength: 1024, default: '' } as const;

/** ?space=personal|shared&path=... (path opcional: raiz do espaço) */
const folderQuery = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: {
      space: spaceProperty,
      share: shareProperty,
      external: shareProperty,
      path: pathProperty,
    },
  },
} as const;

/** ?space=...&path=... (path obrigatório: aponta para um ficheiro/pasta concreto) */
const itemQuery = {
  querystring: {
    type: 'object',
    required: ['path'],
    additionalProperties: false,
    properties: {
      space: spaceProperty,
      share: shareProperty,
      external: shareProperty,
      path: { type: 'string', minLength: 1, maxLength: 1024 },
    },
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
      share: shareProperty,
      external: shareProperty,
      path: { type: 'string', minLength: 1, maxLength: 1024 },
      access: { type: 'string', minLength: 1, maxLength: 2048 },
    },
  },
} as const;

const searchQuery = {
  querystring: {
    type: 'object',
    required: ['q'],
    additionalProperties: false,
    properties: {
      space: { type: 'string', enum: SPACES, default: 'personal' },
      share: { type: 'integer', minimum: 1 },
      external: { type: 'integer', minimum: 1 },
      path: { type: 'string', maxLength: 1024, default: '' },
      q: { type: 'string', minLength: 1, maxLength: 200 },
    },
  },
} as const;

const renameSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: spaceProperty, share: shareProperty, external: shareProperty },
  },
  body: {
    type: 'object',
    required: ['path', 'name'],
    additionalProperties: false,
    properties: {
      path: { type: 'string', minLength: 1, maxLength: 1024 },
      name: { type: 'string', minLength: 1, maxLength: 255 },
    },
  },
} as const;

const createFolderSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: spaceProperty, share: shareProperty, external: shareProperty },
  },
  body: {
    type: 'object',
    required: ['name'],
    additionalProperties: false,
    properties: { path: pathProperty, name: { type: 'string', minLength: 1, maxLength: 255 } },
  },
} as const;

const zipPaths = {
  type: 'array',
  minItems: 1,
  maxItems: 1000,
  items: { type: 'string', minLength: 1, maxLength: 1024 },
} as const;

const zipQuery = {
  querystring: {
    type: 'object',
    required: ['paths'],
    additionalProperties: false,
    properties: {
      space: spaceProperty,
      share: shareProperty,
      external: shareProperty,
      paths: zipPaths,
      access: { type: 'string', maxLength: 4000 },
    },
  },
} as const;

const zipLinkSchema = {
  querystring: {
    type: 'object',
    additionalProperties: false,
    properties: { space: spaceProperty, share: shareProperty, external: shareProperty },
  },
  body: {
    type: 'object',
    required: ['paths'],
    additionalProperties: false,
    properties: { paths: zipPaths },
  },
} as const;

export function context(
  request: FastifyRequest<{ Querystring: { space: Space; share?: number; external?: number } }>,
): SpaceContext {
  return { userId: currentUser(request).id, space: request.query.space };
}

/**
 * Contexto de um pedido que pode ser sobre uma pasta partilhada por outra pessoa
 * (`?share=<id>`). Com [write], exige permissão de edição nessa pasta.
 */
export function resolveContext(
  container: Container,
  request: FastifyRequest<{ Querystring: { space: Space; share?: number; external?: number } }>,
  write = false,
): SpaceContext {
  const { share, external } = request.query;
  if (external !== undefined) {
    return container.externalFoldersService.contextFor(currentUser(request).id, external, write);
  }
  if (share === undefined) return context(request);
  return container.sharesService.contextFor(currentUser(request).id, share, write);
}

/** /api/v1/files — listar, enviar, descarregar, ver, criar pastas e apagar. */
export function filesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { filesService } = container;
    // onRequest corre ANTES de ler o corpo: um upload sem login é recusado logo de início.
    app.addHook('onRequest', guards.authenticate);

    // Listar o conteúdo de uma pasta
    app.get<{ Querystring: SpaceQuery }>('/', { schema: folderQuery }, async (request) => {
      const { path, entries } = await filesService.list(
        resolveContext(container, request),
        request.query.path,
      );
      return { space: request.query.space, path, entries };
    });

    // Enviar um ou mais ficheiros (multipart/form-data)
    app.post<{ Querystring: SpaceQuery }>(
      '/upload',
      { schema: folderQuery },
      async (request, reply) => {
        const ctx = resolveContext(container, request, true);
        const allowance = await allowanceFor(container.quotaService, ctx);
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
        const file = await filesService.getFile(
          resolveContext(container, request),
          request.query.path,
        );
        return sendFile(reply, file, request.headers.range, 'attachment');
      },
    );

    // Ver (imagem, vídeo, PDF... com o tipo MIME real e suporte a Range)
    app.get<{ Querystring: SpaceQuery }>(
      '/view',
      { schema: linkableItemQuery, config: { allowFileLink: true } },
      async (request, reply) => {
        const file = await filesService.getFile(
          resolveContext(container, request),
          request.query.path,
        );
        return sendFile(reply, file, request.headers.range, 'inline');
      },
    );

    // Miniatura (foto ou vídeo) em WebP, para a lista e a grelha da app.
    app.get<{ Querystring: SpaceQuery & { size: ThumbnailSize } }>(
      '/thumbnail',
      { schema: thumbnailQuery },
      async (request, reply) => {
        const file = await filesService.getFile(
          resolveContext(container, request),
          request.query.path,
        );
        const image = await container.thumbnailService.thumbnail(file, request.query.size);
        return reply
          .header('Content-Type', 'image/webp')
          .header('Cache-Control', 'private, max-age=86400')
          .send(image);
      },
    );

    // Link assinado para um ficheiro: usado onde não dá para enviar o cabeçalho Authorization
    // (ex.: <video> e downloads no browser). Válido 15 minutos e só para ESTE ficheiro.
    app.post<{ Querystring: SpaceQuery }>('/link', { schema: itemQuery }, async (request) => {
      await filesService.getFile(resolveContext(container, request), request.query.path); // tem de existir
      const user = container.usersRepository.findById(currentUser(request).id)!;
      const access = issueFileToken(app, user, request.query.space, request.query.path);
      return { access, expiresIn: FILE_LINK_TTL };
    });

    // Descarregar vários ficheiros/pastas num ZIP, gerado em stream: os bytes vão saindo
    // à medida que os ficheiros são lidos (sem ficheiros temporários, sem limite de 4 GB
    // — ZIP64). Sem compressão: fotos e vídeos já vêm comprimidos.
    app.get<{ Querystring: { space: Space; share?: number; external?: number; paths: string[] } }>(
      '/zip',
      { schema: zipQuery, config: { allowFileLink: true } },
      async (request, reply) => {
        const { name, items } = await filesService.zipItems(
          resolveContext(container, request),
          request.query.paths,
        );
        const archive = new ZipArchive({ store: true });
        archive.on('warning', (err) => request.log.warn({ err }, 'ZIP: aviso'));
        archive.on('error', (err) => request.log.error({ err }, 'ZIP: erro'));
        for (const item of items) {
          if (item.absolute === null) archive.append(Buffer.alloc(0), { name: item.name });
          else archive.file(item.absolute, { name: item.name });
        }
        void archive.finalize();
        return reply
          .header('Content-Type', 'application/zip')
          .header('Content-Disposition', contentDisposition('attachment', `${name}.zip`))
          .header('Cache-Control', 'no-store')
          .send(archive);
      },
    );

    // Link assinado para um ZIP (na web, o browser descarrega sem o cabeçalho Authorization).
    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { paths: string[] };
    }>('/zip-link', { schema: zipLinkSchema }, async (request) => {
      const ctx = resolveContext(container, request);
      await filesService.zipItems(ctx, request.body.paths); // tem de existir tudo
      const user = container.usersRepository.findById(currentUser(request).id)!;
      const access = issueZipToken(app, user, {
        space: request.query.space,
        share: request.query.share,
        external: request.query.external,
        paths: request.body.paths,
      });
      return { access, expiresIn: FILE_LINK_TTL };
    });

    // Os ficheiros mudados ou enviados há menos tempo, em todo o espaço.
    app.get<{ Querystring: { space: Space; share?: number; external?: number } }>(
      '/recent',
      {
        schema: {
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: { space: spaceProperty, share: shareProperty, external: shareProperty },
          },
        },
      },
      async (request) => ({
        entries: await filesService.recent(resolveContext(container, request)),
      }),
    );

    // Pesquisar por nome na pasta atual e em todas as subpastas
    app.get<{ Querystring: SpaceQuery & { q: string } }>(
      '/search',
      { schema: searchQuery },
      async (request) => {
        const { space, path: where, q } = request.query;
        const result = await filesService.search(resolveContext(container, request), where, q);
        return { space, path: where, query: q, ...result };
      },
    );

    // Mudar o nome de um ficheiro ou pasta
    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { path: string; name: string };
    }>('/rename', { schema: renameSchema }, async (request) => ({
      item: await filesService.rename(
        resolveContext(container, request, true),
        request.body.path,
        request.body.name,
      ),
    }));

    // Criar pasta
    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { path: string; name: string };
    }>('/folders', { schema: createFolderSchema }, async (request, reply) => {
      const folder = await filesService.createFolder(
        resolveContext(container, request, true),
        request.body.path,
        request.body.name,
      );
      return reply.status(201).send({ folder });
    });

    // Apagar ficheiro ou pasta: vai para o Lixo (pode ser restaurado durante 2 h).
    app.delete<{ Querystring: SpaceQuery }>('/', { schema: itemQuery }, async (request, reply) => {
      await container.trashService.moveToTrash(resolveContext(container, request, true), [
        request.query.path,
      ]);
      return reply.status(204).send();
    });

    // Copiar ou mover vários itens para outra pasta (do mesmo espaço ou do outro).
    for (const op of ['copy', 'move'] as const) {
      app.post<{
        Querystring: { space: Space; share?: number; external?: number };
        Body: TransferBody;
      }>(`/${op}`, { schema: transferSchema }, async (request) => {
        const ctx = resolveContext(container, request, true);
        const { paths, to } = request.body;
        const allowance = await allowanceFor(container.quotaService, { ...ctx, space: to.space });
        const items = await filesService.transfer(op, ctx, paths, to.space, to.path, {
          bytes: allowance.bytes,
          error: () => quotaExceeded(allowance.limitedBy),
        });
        return { items };
      });
    }

    // Apagar vários de uma vez (seleção na app): todos vão para o Lixo.
    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { paths: string[] };
    }>('/trash', { schema: trashManySchema }, async (request) => {
      const trashed = await container.trashService.moveToTrash(
        resolveContext(container, request, true),
        request.body.paths,
      );
      return { trashed };
    });
  };
}
