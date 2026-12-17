import { LEGAL_VERSION } from '../../legal/vendor.ts';
import type { FastifyPluginAsync } from 'fastify';
import { pickLanguage, t } from '../../i18n/i18n.ts';
import type { Container } from '../../container.ts';
import { ZipArchive } from 'archiver';
import {
  currentUser,
  FILE_LINK_TTL,
  issueExportToken,
  issueToken,
  type AuthGuards,
} from '../../http/auth-guards.ts';
import { accountExport } from '../account/account-export.ts';
import { contentDisposition } from '../files/send-file.ts';
import { PASSWORD_MAX_LENGTH } from '../../lib/password-hasher.ts';
import { EMAIL_MAX_LENGTH } from '../users/users.service.ts';
import { toPublicUser } from '../users/users.types.ts';

interface RegisterBody {
  inviteCode: string;
  username: string;
  email: string;
  password: string;
  acceptTerms: true;
}
interface LoginBody {
  username: string;
  password: string;
}
interface ForgotPasswordBody {
  /** Nome de utilizador ou email. */
  login: string;
}
interface ResetPasswordBody {
  login: string;
  code: string;
  newPassword: string;
}
interface ChangeEmailBody {
  currentPassword: string;
  email: string;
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
    // Criar conta = aceitar os Termos deste servidor.
    required: ['inviteCode', 'username', 'email', 'password', 'acceptTerms'],
    additionalProperties: false,
    properties: {
      inviteCode: text(64),
      username: text(64),
      email: text(EMAIL_MAX_LENGTH),
      password: text(PASSWORD_MAX_LENGTH),
      acceptTerms: { type: 'boolean', const: true },
    },
  },
} as const;

const forgotPasswordSchema = {
  body: {
    type: 'object',
    required: ['login'],
    additionalProperties: false,
    properties: { login: text(EMAIL_MAX_LENGTH) },
  },
} as const;

const resetPasswordSchema = {
  body: {
    type: 'object',
    required: ['login', 'code', 'newPassword'],
    additionalProperties: false,
    properties: {
      login: text(EMAIL_MAX_LENGTH),
      code: text(16),
      newPassword: text(PASSWORD_MAX_LENGTH),
    },
  },
} as const;

const changeEmailSchema = {
  body: {
    type: 'object',
    required: ['currentPassword', 'email'],
    additionalProperties: false,
    properties: {
      currentPassword: text(PASSWORD_MAX_LENGTH),
      email: text(EMAIL_MAX_LENGTH),
    },
  },
} as const;

const deleteAccountSchema = {
  body: {
    type: 'object',
    required: ['currentPassword'],
    additionalProperties: false,
    properties: { currentPassword: text(PASSWORD_MAX_LENGTH) },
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
        // acceptTerms já foi exigido pelo schema (só aceita true).
        const registered = await authService.register(request.body);
        const user = container.usersRepository.acceptLegal(registered.id, LEGAL_VERSION)!;
        return reply.status(201).send({ token: issueToken(app, user), user: toPublicUser(user) });
      },
    );

    app.post<{ Body: LoginBody }>(
      '/login',
      { schema: loginSchema, config: rateLimited },
      async (request) => {
        const user = await authService.login(
          request.body.username,
          request.body.password,
          request.ip,
        );
        // A língua da app fica guardada: os emails para esta conta vão nessa língua.
        container.usersRepository.setLanguage(
          user.id,
          pickLanguage(request.headers['accept-language']),
        );
        return { token: issueToken(app, user), user: toPublicUser(user) };
      },
    );

    // Pede um código por email. Responde sempre 202 (não revela se a conta existe).
    app.post<{ Body: ForgotPasswordBody }>(
      '/forgot-password',
      { schema: forgotPasswordSchema, config: rateLimited },
      async (request, reply) => {
        await authService.requestPasswordReset(
          request.body.login,
          pickLanguage(request.headers['accept-language']),
        );
        return reply.status(202).send({
          message: t(pickLanguage(request.headers['accept-language']), 'auth.resetCodeSent'),
        });
      },
    );

    // Nova password com o código recebido. Devolve sessão iniciada (as antigas terminam).
    app.post<{ Body: ResetPasswordBody }>(
      '/reset-password',
      { schema: resetPasswordSchema, config: rateLimited },
      async (request) => {
        const user = await authService.resetPassword(request.body);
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

    // Contas que ainda não aceitaram a versão atual (contas antigas ou Termos novos).
    app.post('/accept-legal', { onRequest: guards.authenticate }, async (request) => {
      const user = container.usersRepository.acceptLegal(currentUser(request).id, LEGAL_VERSION)!;
      return { user: toPublicUser(user) };
    });
    // "Terminar sessão nos outros aparelhos" (ex.: telemóvel perdido). Este aparelho
    // recebe logo um token novo e continua com sessão.
    app.post(
      '/logout-others',
      { onRequest: guards.authenticate, config: rateLimited },
      async (request) => {
        const user = container.usersRepository.revokeSessions(currentUser(request).id)!;
        return { token: issueToken(app, user) };
      },
    );

    // Exportar os dados da conta (portabilidade, RGPD): primeiro um link assinado (o browser
    // descarrega sem o cabeçalho Authorization), depois o ZIP em stream.
    app.post(
      '/export-link',
      { onRequest: guards.authenticate, config: rateLimited },
      async (request) => {
        const user = container.usersRepository.findById(currentUser(request).id)!;
        // Tamanho aproximado (ficheiros pessoais + Cofre; o ZIP vai sem compressão): a
        // app do telemóvel usa-o para avisar antes de descarregar algo grande demais.
        const { bytes } = await container.usageTracker.usage(user.id);
        return {
          access: issueExportToken(app, user),
          expiresIn: FILE_LINK_TTL,
          estimatedBytes: bytes,
        };
      },
    );

    app.get(
      '/export',
      {
        onRequest: guards.authenticate,
        config: { allowFileLink: true, accountExport: true },
      },
      async (request, reply) => {
        const lang = pickLanguage(request.headers['accept-language']);
        const { name, items } = await accountExport(container, currentUser(request).id, lang);
        // Sem compressão (como os outros ZIPs): fotos e vídeos já vêm comprimidos; ZIP64.
        const archive = new ZipArchive({ store: true });
        archive.on('warning', (err) => request.log.warn({ err }, 'Exportação: aviso'));
        archive.on('error', (err) => {
          request.log.error({ err }, 'Exportação: erro');
          // Os cabeçalhos 200 já foram: cortar a ligação é a única forma de o browser
          // (ou a app) saber que a descarga falhou, em vez de guardar um ZIP partido.
          reply.raw.destroy(err);
        });
        for (const item of items) {
          if ('absolute' in item) archive.file(item.absolute, { name: item.name });
          else if ('text' in item) archive.append(item.text, { name: item.name });
          else archive.append(Buffer.alloc(0), { name: item.name });
        }
        void archive.finalize();
        return reply
          .header('Content-Type', 'application/zip')
          .header('Content-Disposition', contentDisposition('attachment', `${name}.zip`))
          .header('Cache-Control', 'no-store')
          .send(archive);
      },
    );

    app.post<{ Body: ChangeEmailBody }>(
      '/change-email',
      { onRequest: guards.authenticate, schema: changeEmailSchema, config: rateLimited },
      async (request) => {
        const { currentPassword, email } = request.body;
        const user = await authService.changeEmail(currentUser(request).id, currentPassword, email);
        return { user: toPublicUser(user) };
      },
    );

    // Apagar a própria conta (exige a password). Os tokens deixam de servir porque o
    // utilizador já não existe.
    app.post<{ Body: { currentPassword: string } }>(
      '/delete-account',
      { onRequest: guards.authenticate, schema: deleteAccountSchema, config: rateLimited },
      async (request, reply) => {
        const { id } = currentUser(request);
        await authService.verifyCurrentPassword(id, request.body.currentPassword);
        await container.usersService.deleteOwnAccount(id);
        container.usageTracker.invalidate(id);
        return reply.status(204).send();
      },
    );
  };
}
