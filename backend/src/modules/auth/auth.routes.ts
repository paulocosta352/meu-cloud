import type { FastifyPluginAsync } from 'fastify';
import type { Container } from '../../container.ts';
import { currentUser, issueToken, type AuthGuards } from '../../http/auth-guards.ts';
import { PASSWORD_MAX_LENGTH } from '../../lib/password-hasher.ts';
import { toPublicUser } from '../users/users.types.ts';

interface RegisterBody {
  inviteCode: string;
  username: string;
  password: string;
}
interface LoginBody {
  username: string;
  password: string;
}
interface ChangePasswordBody {
  currentPassword: string;
  newPassword: string;
}

// Os schemas validam a FORMA do pedido; as regras (tamanhos, formato do nome)
// são verificadas no serviço, para valerem também no CLI.
const text = (maxLength: number) => ({ type: 'string', minLength: 1, maxLength }) as const;

const registerSchema = {
  body: {
    type: 'object',
    required: ['inviteCode', 'username', 'password'],
    additionalProperties: false,
    properties: {
      inviteCode: text(64),
      username: text(64),
      password: text(PASSWORD_MAX_LENGTH),
    },
  },
} as const;

const loginSchema = {
  body: {
    type: 'object',
    required: ['username', 'password'],
    additionalProperties: false,
    properties: { username: text(64), password: text(PASSWORD_MAX_LENGTH) },
  },
} as const;

const changePasswordSchema = {
  body: {
    type: 'object',
    required: ['currentPassword', 'newPassword'],
    additionalProperties: false,
    properties: {
      currentPassword: text(PASSWORD_MAX_LENGTH),
      newPassword: text(PASSWORD_MAX_LENGTH),
    },
  },
} as const;

/** /api/v1/auth — registo (com convite), login e conta própria. */
export function authRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { authService, config } = container;
    // Limite de tentativas por IP: trava quem tente adivinhar passwords ou convites.
    const rateLimited = {
      rateLimit: { max: config.authRateLimitPerMinute, timeWindow: '1 minute' },
    };

    app.post<{ Body: RegisterBody }>(
      '/register',
      { schema: registerSchema, config: rateLimited },
      async (request, reply) => {
        const user = await authService.register(request.body);
        return reply.status(201).send({ token: issueToken(app, user), user: toPublicUser(user) });
      },
    );

    app.post<{ Body: LoginBody }>(
      '/login',
      { schema: loginSchema, config: rateLimited },
      async (request) => {
        const user = await authService.login(request.body.username, request.body.password);
        return { token: issueToken(app, user), user: toPublicUser(user) };
      },
    );

    app.get('/me', { onRequest: guards.authenticate }, async (request) => {
      const user = container.usersRepository.findById(currentUser(request).id)!;
      return { user: toPublicUser(user), spaces: ['personal', 'shared'] };
    });

    app.post<{ Body: ChangePasswordBody }>(
      '/change-password',
      { onRequest: guards.authenticate, schema: changePasswordSchema, config: rateLimited },
      async (request) => {
        const { currentPassword, newPassword } = request.body;
        const user = await authService.changePassword(
          currentUser(request).id,
          currentPassword,
          newPassword,
        );
        // As sessões antigas terminaram; devolvemos já um token novo a quem mudou.
        return { token: issueToken(app, user) };
      },
    );
  };
}
