import type { FastifyPluginAsync, FastifyRequest } from 'fastify';
import { issueToken } from '../../http/auth-guards.ts';
import { PASSWORD_MAX_LENGTH } from '../../lib/password-hasher.ts';
import { listDisks } from '../../storage/disks.ts';
import { EMAIL_MAX_LENGTH } from '../users/users.service.ts';
import { toPublicUser } from '../users/users.types.ts';
import type { SetupService } from './setup.service.ts';

/** Cabeçalho com o código do assistente (em todos os pedidos depois do primeiro). */
export const SETUP_CODE_HEADER = 'x-setup-code';

const text = (maxLength: number) => ({ type: 'string', minLength: 1, maxLength }) as const;

const codeOf = (request: FastifyRequest) => {
  const value = request.headers[SETUP_CODE_HEADER];
  return Array.isArray(value) ? value[0] : value;
};

/**
 * /api/v1/setup — o assistente inicial. [onDone] é chamado depois de a resposta que acaba a
 * configuração ter sido enviada (o servidor passa então para a app completa).
 */
export function setupRoutes(setup: SetupService, onDone: () => void): FastifyPluginAsync {
  return async (app) => {
    // Cada passo é protegido pelo código; o limite de tentativas impede adivinhá-lo.
    const limited = { rateLimit: { max: 10, timeWindow: '1 minute' } };
    const finishAfterReply = (reply: { raw: { once: (e: string, f: () => void) => void } }) => {
      if (setup.done) reply.raw.once('finish', onDone);
    };

    app.get('/status', async () => ({
      setup: true,
      needsStorage: setup.needsStorage,
      needsAdmin: setup.needsAdmin,
    }));

    app.post<{ Body: { code: string } }>(
      '/verify',
      {
        config: limited,
        schema: {
          body: {
            type: 'object',
            required: ['code'],
            additionalProperties: false,
            properties: { code: text(32) },
          },
        },
      },
      async (request, reply) => {
        setup.checkCode(request.body.code);
        return reply.status(204).send();
      },
    );

    app.get('/disks', { config: limited }, async (request) => {
      setup.checkCode(codeOf(request));
      return { disks: await listDisks() };
    });

    app.post<{ Body: { path: string } }>(
      '/storage',
      {
        config: limited,
        schema: {
          body: {
            type: 'object',
            required: ['path'],
            additionalProperties: false,
            properties: { path: text(1024) },
          },
        },
      },
      async (request, reply) => {
        setup.checkCode(codeOf(request));
        const result = await setup.chooseStorage(request.body.path);
        finishAfterReply(reply);
        return { ...result, needsAdmin: setup.needsAdmin };
      },
    );

    app.post<{
      Body: { username: string; password: string; email?: string; acceptTerms: true };
    }>(
      '/admin',
      {
        config: limited,
        schema: {
          body: {
            type: 'object',
            // Sem aceitar a Licença e os Termos não se cria o administrador.
            required: ['username', 'password', 'acceptTerms'],
            additionalProperties: false,
            properties: {
              username: text(64),
              password: text(PASSWORD_MAX_LENGTH),
              email: { type: 'string', maxLength: EMAIL_MAX_LENGTH },
              acceptTerms: { type: 'boolean', const: true },
            },
          },
        },
      },
      async (request, reply) => {
        setup.checkCode(codeOf(request));
        const { username, password, email } = request.body;
        const user = await setup.createAdmin(username, password, email);
        finishAfterReply(reply);
        // Já entra: o assistente acaba com a sessão do administrador iniciada.
        return reply.status(201).send({ token: issueToken(app, user), user: toPublicUser(user) });
      },
    );
  };
}
