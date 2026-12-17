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

/** Headroom for multipart headers when comparing Content-Length with the quota. */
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
/** Folder shared by someone else (paths become relative to it). */
const shareProperty = { type: 'integer', minimum: 1 } as const;
const pathProperty = { type: 'string', maxLength: 1024, default: '' } as const;

/** ?space=personal|shared&path=... (path optional: space root) */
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

/** ?space=...&path=... (path required: points to a specific file/folder) */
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

/** Same as itemQuery, but also accepts a signed link (?access=...). */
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
 * Context of a request that may concern a folder shared by someone else
 * (`?share=<id>`). With [write], requires edit permission on that folder.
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

/** /api/v1/files — list, upload, download, view, create folders and delete. */
export function filesRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { filesService } = container;
    // onRequest runs BEFORE reading the body: an upload without login is rejected right away.
    app.addHook('onRequest', guards.authenticate);

    // List a folder's contents
    app.get<{ Querystring: SpaceQuery }>('/', { schema: folderQuery }, async (request) => {
      const { path, entries } = await filesService.list(
        resolveContext(container, request),
        request.query.path,
      );
      return { space: request.query.space, path, entries };
    });

    // Upload one or more files (multipart/form-data)
    app.post<{ Querystring: SpaceQuery }>(
      '/upload',
      { schema: folderQuery },
      async (request, reply) => {
        const ctx = resolveContext(container, request, true);
        const allowance = await allowanceFor(container.quotaService, ctx);
        const error = () => quotaExceeded(allowance.limitedBy);
        // If the announced size already doesn't fit, reject immediately (without waiting for the full upload).
        // The headroom covers multipart headers; the exact limit is enforced during the upload.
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

    // Download (save the file)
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

    // View (image, video, PDF... with the real MIME type and Range support)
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

    // Thumbnail (photo or video) in WebP, for the app's list and grid.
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

    // Signed link to a file: used where the Authorization header can't be sent
    // (e.g. <video> and browser downloads). Valid for 15 minutes and only for THIS file.
    app.post<{ Querystring: SpaceQuery }>('/link', { schema: itemQuery }, async (request) => {
      await filesService.getFile(resolveContext(container, request), request.query.path); // must exist
      const user = container.usersRepository.findById(currentUser(request).id)!;
      const access = issueFileToken(app, user, request.query.space, request.query.path);
      return { access, expiresIn: FILE_LINK_TTL };
    });

    // Download several files/folders as a ZIP, generated as a stream: bytes go out
    // as files are read (no temporary files, no 4 GB limit
    // — ZIP64). Uncompressed: photos and videos are already compressed.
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

    // Signed link to a ZIP (on the web, the browser downloads without the Authorization header).
    app.post<{
      Querystring: { space: Space; share?: number; external?: number };
      Body: { paths: string[] };
    }>('/zip-link', { schema: zipLinkSchema }, async (request) => {
      const ctx = resolveContext(container, request);
      await filesService.zipItems(ctx, request.body.paths); // everything must exist
      const user = container.usersRepository.findById(currentUser(request).id)!;
      const access = issueZipToken(app, user, {
        space: request.query.space,
        share: request.query.share,
        external: request.query.external,
        paths: request.body.paths,
      });
      return { access, expiresIn: FILE_LINK_TTL };
    });

    // The most recently modified or uploaded files across the whole space.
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

    // Search by name in the current folder and all subfolders
    app.get<{ Querystring: SpaceQuery & { q: string } }>(
      '/search',
      { schema: searchQuery },
      async (request) => {
        const { space, path: where, q } = request.query;
        const result = await filesService.search(resolveContext(container, request), where, q);
        return { space, path: where, query: q, ...result };
      },
    );

    // Rename a file or folder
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

    // Create folder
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

    // Delete file or folder: goes to the Trash (restorable for 2 h).
    app.delete<{ Querystring: SpaceQuery }>('/', { schema: itemQuery }, async (request, reply) => {
      await container.trashService.moveToTrash(resolveContext(container, request, true), [
        request.query.path,
      ]);
      return reply.status(204).send();
    });

    // Copy or move several items to another folder (in the same space or the other one).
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

    // Delete several at once (selection in the app): all go to the Trash.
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
