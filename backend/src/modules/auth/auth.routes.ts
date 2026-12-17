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
  /** Username or email. */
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

// Schemas validate the request SHAPE; the rules (lengths, username format)
// are checked in the service, so they also apply to the CLI.
const text = (maxLength: number) => ({ type: 'string', minLength: 1, maxLength }) as const;

const registerSchema = {
  body: {
    type: 'object',
    // Creating an account = accepting this server's Terms.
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

/** /api/v1/auth — registration (with invite), login and own account. */
export function authRoutes(container: Container, guards: AuthGuards): FastifyPluginAsync {
  return async (app) => {
    const { authService, config } = container;
    // Per-IP attempt limit: slows down anyone guessing passwords or invites.
    const rateLimited = {
      rateLimit: { max: config.authRateLimitPerMinute, timeWindow: '1 minute' },
    };

    app.post<{ Body: RegisterBody }>(
      '/register',
      { schema: registerSchema, config: rateLimited },
      async (request, reply) => {
        // acceptTerms is already enforced by the schema (only true is accepted).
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
        // The app language is stored: emails to this account use that language.
        container.usersRepository.setLanguage(
          user.id,
          pickLanguage(request.headers['accept-language']),
        );
        return { token: issueToken(app, user), user: toPublicUser(user) };
      },
    );

    // Requests a code by email. Always responds 202 (doesn't reveal whether the account exists).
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

    // New password using the received code. Returns a signed-in session (old ones are ended).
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
        // Old sessions have ended; we immediately return a new token to whoever changed it.
        return { token: issueToken(app, user) };
      },
    );

    // Accounts that haven't accepted the current version yet (old accounts or new Terms).
    app.post('/accept-legal', { onRequest: guards.authenticate }, async (request) => {
      const user = container.usersRepository.acceptLegal(currentUser(request).id, LEGAL_VERSION)!;
      return { user: toPublicUser(user) };
    });
    // "Sign out of other devices" (e.g. lost phone). This device
    // immediately gets a new token and stays signed in.
    app.post(
      '/logout-others',
      { onRequest: guards.authenticate, config: rateLimited },
      async (request) => {
        const user = container.usersRepository.revokeSessions(currentUser(request).id)!;
        return { token: issueToken(app, user) };
      },
    );

    // Export account data (GDPR portability): first a signed link (the browser
    // downloads without the Authorization header), then the streamed ZIP.
    app.post(
      '/export-link',
      { onRequest: guards.authenticate, config: rateLimited },
      async (request) => {
        const user = container.usersRepository.findById(currentUser(request).id)!;
        // Approximate size (personal files + Vault; the ZIP is uncompressed): the
        // mobile app uses it to warn before downloading something too large.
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
        // Uncompressed (like the other ZIPs): photos and videos are already compressed; ZIP64.
        const archive = new ZipArchive({ store: true });
        archive.on('warning', (err) => request.log.warn({ err }, 'Exportação: aviso'));
        archive.on('error', (err) => {
          request.log.error({ err }, 'Exportação: erro');
          // The 200 headers are already sent: dropping the connection is the only way for the
          // browser (or app) to know the download failed, instead of saving a broken ZIP.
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

    // Delete your own account (requires the password). Tokens stop working because the
    // user no longer exists.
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
