import type { FastifyPluginAsync } from 'fastify';
import type { Readable } from 'node:stream';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { sendFile } from '../files/send-file.ts';

const idParams = {
  type: 'object',
  required: ['id'],
  properties: { id: { type: 'string', pattern: '^[a-zA-Z0-9_-]{1,64}$' } },
} as const;

/** /api/v1/vault — encrypted vault in the app (the server only stores data it can't read). */
export function vaultRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { vaultService: vault } = container;
    app.addHook('onRequest', guards.authenticate);
    // Blocks arrive raw and are streamed to disk (never held in memory).
    app.addContentTypeParser('application/octet-stream', (_request, payload, done) => {
      done(null, payload);
    });

    app.get('/', async (request) => ({ vault: vault.getMeta(currentUser(request).id) }));

    app.put<{ Body: { meta: Record<string, unknown> } }>(
      '/',
      {
        bodyLimit: 64 * 1024,
        schema: {
          body: {
            type: 'object',
            required: ['meta'],
            additionalProperties: false,
            properties: { meta: { type: 'object' } },
          },
        },
      },
      async (request) => ({ vault: vault.setMeta(currentUser(request).id, request.body.meta) }),
    );

    // Delete the whole vault (without the password there's no way to recover the contents).
    app.delete('/', async (request, reply) => {
      await vault.destroy(currentUser(request).id);
      return reply.status(204).send();
    });

    app.get('/blobs', async (request) => ({
      blobs: await vault.listBlobs(currentUser(request).id),
    }));

    app.put<{ Params: { id: string } }>(
      '/blobs/:id',
      { schema: { params: idParams } },
      async (request, reply) =>
        reply
          .status(201)
          .send(
            await vault.putBlob(
              currentUser(request).id,
              request.params.id,
              request.body as Readable,
            ),
          ),
    );

    app.get<{ Params: { id: string } }>(
      '/blobs/:id',
      { schema: { params: idParams } },
      async (request, reply) => {
        const blob = await vault.blobPath(currentUser(request).id, request.params.id);
        return sendFile(
          reply,
          {
            absolutePath: blob.path,
            name: request.params.id,
            size: blob.size,
            mimeType: 'application/octet-stream',
            modifiedAt: blob.modifiedAt,
          },
          request.headers.range,
          'attachment',
        );
      },
    );

    app.delete<{ Params: { id: string } }>(
      '/blobs/:id',
      { schema: { params: idParams } },
      async (request, reply) => {
        await vault.deleteBlob(currentUser(request).id, request.params.id);
        return reply.status(204).send();
      },
    );
  };
}
