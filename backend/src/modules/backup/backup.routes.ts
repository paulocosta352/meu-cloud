import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import { currentUser, type AuthGuards } from '../../http/auth-guards.ts';
import { PASSWORD_MAX_LENGTH } from '../../lib/password-hasher.ts';
import { DEFAULT_KEEP, type NewTarget } from './backup.service.ts';
import type { TargetKind } from './backup.targets.ts';

const idParams = {
  type: 'object',
  required: ['id'],
  properties: { id: { type: 'integer', minimum: 1 } },
} as const;

const snapParams = {
  type: 'object',
  required: ['id', 'snap'],
  properties: {
    id: { type: 'integer', minimum: 1 },
    snap: { type: 'string', pattern: '^[0-9TZ-]{10,40}$' },
  },
} as const;

const text = (max: number, min = 0) =>
  ({ type: 'string', minLength: min, maxLength: max }) as const;

const createSchema = {
  body: {
    type: 'object',
    required: ['name', 'kind', 'settings', 'password'],
    additionalProperties: false,
    properties: {
      name: text(80, 1),
      kind: { type: 'string', enum: ['folder', 's3', 'sftp'] },
      settings: {
        type: 'object',
        additionalProperties: false,
        properties: {
          path: text(1024),
          endpoint: text(500),
          region: text(100),
          bucket: text(255),
          prefix: text(500),
          host: text(255),
          port: { type: 'integer', minimum: 1, maximum: 65535 },
          username: text(255),
        },
      },
      secrets: {
        type: 'object',
        additionalProperties: false,
        properties: {
          accessKeyId: text(255),
          secretAccessKey: text(500),
          password: text(500),
          privateKey: text(20_000),
        },
        default: {},
      },
      // A password do backup: sem ela não se recupera nada. Pelo menos 10 caracteres.
      password: text(200, 10),
      scheduleHour: { type: ['integer', 'null'], minimum: 0, maximum: 23, default: 3 },
      keep: { type: 'integer', minimum: 1, maximum: 1000, default: DEFAULT_KEEP },
    },
  },
} as const;

type Body = {
  name: string;
  kind: TargetKind;
  settings: Record<string, string | number | undefined>;
  secrets: Record<string, string | undefined>;
  password: string;
  scheduleHour: number | null;
  keep: number;
};

/** Os campos obrigatórios de cada tipo de destino (o resto é ignorado). */
function normalize(body: Body): NewTarget {
  const s = body.settings;
  const need = (...fields: string[]) => {
    for (const f of fields) {
      if (s[f] === undefined || s[f] === '') {
        throw new AppError('VALIDATION_ERROR', {
          details: [{ field: `settings.${f}`, key: 'validation.required' }],
        });
      }
    }
  };
  const str = (f: string) => String(s[f] ?? '').trim();
  const base = {
    name: body.name.trim(),
    kind: body.kind,
    password: body.password,
    scheduleHour: body.scheduleHour,
    keep: body.keep,
  };
  switch (body.kind) {
    case 'folder':
      need('path');
      return { ...base, settings: { path: str('path') }, secrets: {} };
    case 's3':
      need('bucket');
      return {
        ...base,
        settings: {
          endpoint: str('endpoint'),
          region: str('region'),
          bucket: str('bucket'),
          prefix: str('prefix'),
        },
        secrets: {
          accessKeyId: body.secrets.accessKeyId?.trim() ?? '',
          secretAccessKey: body.secrets.secretAccessKey?.trim() ?? '',
        },
      };
    case 'sftp':
      need('host', 'username');
      return {
        ...base,
        settings: {
          host: str('host'),
          port: Number(s.port ?? 22),
          username: str('username'),
          path: str('path'),
        },
        secrets: {
          password: body.secrets.password || undefined,
          privateKey: body.secrets.privateKey || undefined,
        },
      };
  }
}

/**
 * /api/v1/admin/backup — backup do servidor para fora (só o admin): destinos, fazer agora,
 * lista de backups, ver o que tem cada um, restaurar e verificar.
 */
export function backupRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { backupService: backups } = container;
    app.addHook('onRequest', guards.authenticate);
    app.addHook('onRequest', guards.requireAdmin);

    app.get('/targets', async () => ({ targets: backups.list() }));

    app.get('/status', async () => ({ job: backups.status, last: backups.last }));

    // Liga ao destino e abre (ou cria) o backup: pode demorar uns segundos.
    app.post<{ Body: Body }>(
      '/targets',
      { schema: createSchema, config: { rateLimit: { max: 10, timeWindow: '1 minute' } } },
      async (request, reply) =>
        reply.status(201).send(await backups.create(normalize(request.body))),
    );

    app.patch<{
      Params: { id: number };
      Body: { name?: string; scheduleHour?: number | null; keep?: number };
    }>(
      '/targets/:id',
      {
        schema: {
          params: idParams,
          body: {
            type: 'object',
            additionalProperties: false,
            properties: {
              name: text(80, 1),
              scheduleHour: { type: ['integer', 'null'], minimum: 0, maximum: 23 },
              keep: { type: 'integer', minimum: 1, maximum: 1000 },
            },
          },
        },
      },
      async (request) =>
        backups.update(request.params.id, {
          ...request.body,
          name: request.body.name?.trim(),
        }),
    );

    app.delete<{ Params: { id: number } }>(
      '/targets/:id',
      { schema: { params: idParams } },
      async (request, reply) => {
        backups.remove(request.params.id);
        return reply.status(204).send();
      },
    );

    app.post<{ Params: { id: number } }>(
      '/targets/:id/run',
      { schema: { params: idParams } },
      async (request, reply) => reply.status(202).send(backups.start(request.params.id)),
    );

    app.post<{ Params: { id: number } }>(
      '/targets/:id/verify',
      { schema: { params: idParams }, config: { rateLimit: { max: 6, timeWindow: '1 minute' } } },
      async (request) => backups.verify(request.params.id),
    );

    // O kit leva as chaves de acesso ao destino: pede outra vez a password da conta (um
    // telemóvel desbloqueado ou uma sessão esquecida aberta não chegam para o levar).
    app.post<{ Params: { id: number }; Body: { currentPassword: string } }>(
      '/targets/:id/recovery-kit',
      {
        schema: {
          params: idParams,
          body: {
            type: 'object',
            required: ['currentPassword'],
            additionalProperties: false,
            properties: { currentPassword: text(PASSWORD_MAX_LENGTH, 1) },
          },
        },
        config: { rateLimit: { max: 5, timeWindow: '1 minute' } },
      },
      async (request) => {
        await container.authService.verifyCurrentPassword(
          currentUser(request).id,
          request.body.currentPassword,
        );
        return backups.recoveryKit(request.params.id);
      },
    );

    app.get<{ Params: { id: number } }>(
      '/targets/:id/snapshots',
      { schema: { params: idParams } },
      async (request) => ({ snapshots: backups.snapshots(request.params.id) }),
    );

    app.get<{ Params: { id: number; snap: string }; Querystring: { path: string } }>(
      '/targets/:id/snapshots/:snap/browse',
      {
        schema: {
          params: snapParams,
          querystring: {
            type: 'object',
            additionalProperties: false,
            properties: { path: { type: 'string', maxLength: 4096, default: '' } },
          },
        },
      },
      async (request) => ({
        items: await backups.browse(request.params.id, request.params.snap, request.query.path),
      }),
    );

    app.post<{ Params: { id: number; snap: string }; Body: { path: string } }>(
      '/targets/:id/snapshots/:snap/restore',
      {
        schema: {
          params: snapParams,
          body: {
            type: 'object',
            required: ['path'],
            additionalProperties: false,
            properties: { path: text(4096, 1) },
          },
        },
      },
      async (request, reply) =>
        reply
          .status(202)
          .send(backups.startRestore(request.params.id, request.params.snap, request.body.path)),
    );
  };
}
