import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import type { PoolLayout } from './disks.layouts.ts';

/**
 * /api/v1/admin/disks — disks and redundancy (admin only): view disks and pools,
 * plan a pool (without erasing anything), create it (erases the chosen disks) and move
 * meu-cloud onto it.
 */
export function disksRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { disksService: disks } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/', async () => disks.overview());

    app.get('/job', async () => ({ job: disks.status }));

    app.post<{ Body: { diskIds: string[]; layout: PoolLayout; name: string; wipe: string[] } }>(
      '/plan',
      {
        schema: {
          body: {
            type: 'object',
            required: ['diskIds', 'layout', 'name'],
            additionalProperties: false,
            properties: {
              diskIds: {
                type: 'array',
                minItems: 1,
                maxItems: 24,
                items: { type: 'string', minLength: 1, maxLength: 200 },
              },
              layout: { type: 'string', enum: ['single', 'mirror', 'parity', 'parity2'] },
              name: { type: 'string', minLength: 1, maxLength: 40 },
              wipe: {
                type: 'array',
                maxItems: 24,
                items: { type: 'string', maxLength: 200 },
                default: [],
              },
            },
          },
        },
      },
      async (request) => disks.plan(request.body),
    );

    // Erases disks: password and name typed by hand, and few requests per minute.
    app.post<{ Body: { planId: string; confirmName: string; password: string } }>(
      '/create',
      {
        schema: {
          body: {
            type: 'object',
            required: ['planId', 'confirmName', 'password'],
            additionalProperties: false,
            properties: {
              planId: { type: 'string', pattern: '^[0-9a-f]{32}$' },
              confirmName: { type: 'string', maxLength: 40 },
              password: { type: 'string', maxLength: 200 },
            },
          },
        },
        config: { rateLimit: { max: 5, timeWindow: '1 minute' } },
      },
      async (request, reply) =>
        reply
          .status(202)
          .send(await disks.create({ ...request.body, userId: currentUser(request).id })),
    );

    // A pool's state (disks and rebuild) and a plan to replace a disk.
    app.get<{ Params: { name: string } }>(
      '/pools/:name',
      {
        schema: {
          params: {
            type: 'object',
            required: ['name'],
            properties: { name: { type: 'string', minLength: 1, maxLength: 64 } },
          },
        },
      },
      async (request) => disks.poolDetail(request.params.name),
    );

    app.post<{
      Params: { name: string };
      Body: { member: string; newDiskId: string; wipe: boolean };
    }>(
      '/pools/:name/replace-plan',
      {
        schema: {
          params: {
            type: 'object',
            required: ['name'],
            properties: { name: { type: 'string', minLength: 1, maxLength: 64 } },
          },
          body: {
            type: 'object',
            required: ['member', 'newDiskId'],
            additionalProperties: false,
            properties: {
              member: { type: 'string', minLength: 1, maxLength: 300 },
              newDiskId: { type: 'string', minLength: 1, maxLength: 200 },
              wipe: { type: 'boolean', default: false },
            },
          },
        },
      },
      async (request) => disks.planReplace({ pool: request.params.name, ...request.body }),
    );

    app.post('/job/dismiss', async (_request, reply) => {
      disks.dismiss();
      return reply.status(204).send();
    });

    // Moves meu-cloud onto the new pool (the existing disk-switch flow).
    app.post('/job/use', async (_request, reply) => reply.status(202).send(disks.useForStorage()));
  };
}
