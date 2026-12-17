import type { FastifyInstance, FastifyRequest } from 'fastify';
import { AppError } from '../errors/app-error.ts';
import type { AuthService } from '../modules/auth/auth.service.ts';
import type { AuthUser, User } from '../modules/users/users.types.ts';
import type { TokenPayload } from '../types/fastify.d.ts';

/** Validity of signed file links. */
export const FILE_LINK_TTL = '15m';

export interface AuthGuards {
  /**
   * Requires a valid session token (Authorization header) and populates
   * `request.currentUser`. On routes with `config.allowFileLink`, also accepts a signed
   * link (`?access=...`) — but only for the exact file it was issued for.
   */
  authenticate(request: FastifyRequest): Promise<void>;
  /** Requires the user to be an admin (use after `authenticate`). */
  requireAdmin(request: FastifyRequest): Promise<void>;
}

interface FileQuery {
  space?: string;
  share?: string;
  external?: string;
  path?: string;
  paths?: string | string[];
  access?: string;
}

/** Do a ZIP's parameters match the link's? (runs before validation) */
function sameZip(payload: TokenPayload, query: FileQuery, space: string): boolean {
  const paths = query.paths === undefined ? [] : [query.paths].flat();
  return (
    payload.space === space &&
    String(payload.share ?? '') === (query.share ?? '') &&
    String(payload.external ?? '') === (query.external ?? '') &&
    JSON.stringify(payload.paths) === JSON.stringify(paths)
  );
}

export function createAuthGuards(app: FastifyInstance, authService: AuthService): AuthGuards {
  function setUser(request: FastifyRequest, payload: TokenPayload): void {
    const user = authService.resolveTokenUser(Number(payload.sub), payload.ver);
    if (!user) throw new AppError('UNAUTHENTICATED');
    request.currentUser = { id: user.id, username: user.username, role: user.role };
  }

  return {
    async authenticate(request) {
      const query = (request.query ?? {}) as FileQuery;

      // Signed link: only on routes that allow it and only for the link's file.
      if (query.access !== undefined) {
        if (!request.routeOptions.config.allowFileLink) throw new AppError('UNAUTHENTICATED');
        let payload: TokenPayload;
        try {
          payload = app.jwt.verify<TokenPayload>(query.access);
        } catch {
          throw new AppError('UNAUTHENTICATED');
        }
        const space = query.space ?? 'personal';
        // Account export only accepts the export token, and that token only works
        // on that route: a file or ZIP link can never download the whole account.
        const exportRoute = request.routeOptions.config.accountExport === true;
        const valid = exportRoute
          ? payload.scope === 'export'
          : payload.scope === 'zip'
            ? sameZip(payload, query, space)
            : payload.scope === 'file' && payload.space === space && payload.path === query.path;
        if (!valid) throw new AppError('UNAUTHENTICATED');
        return setUser(request, payload);
      }

      let payload: TokenPayload;
      try {
        payload = await request.jwtVerify<TokenPayload>();
      } catch {
        throw new AppError('UNAUTHENTICATED');
      }
      // A file link NEVER works as a session (it grants no access to the rest of the API).
      if (payload.scope !== undefined) throw new AppError('UNAUTHENTICATED');
      setUser(request, payload);
    },

    async requireAdmin(request) {
      if (currentUser(request).role !== 'admin') throw new AppError('FORBIDDEN');
    },
  };
}

/** The authenticated user (for routes protected by `authenticate`). */
export function currentUser(request: FastifyRequest): AuthUser {
  if (!request.currentUser) throw new AppError('UNAUTHENTICATED');
  return request.currentUser;
}

/** Issues a session token for the user. */
export function issueToken(app: FastifyInstance, user: User): string {
  return app.jwt.sign({ sub: String(user.id), ver: user.tokenVersion });
}

/** Signed link for a ZIP: only for THESE paths (and this shared folder). */
export function issueZipToken(
  app: FastifyInstance,
  user: AuthUser & { tokenVersion: number },
  zip: { space: string; share?: number; external?: number; paths: string[] },
): string {
  return app.jwt.sign(
    { sub: String(user.id), ver: user.tokenVersion, scope: 'zip', ...zip },
    { expiresIn: FILE_LINK_TTL },
  );
}

/** Signed link to download the user's own account export (that route only). */
export function issueExportToken(
  app: FastifyInstance,
  user: AuthUser & { tokenVersion: number },
): string {
  return app.jwt.sign(
    { sub: String(user.id), ver: user.tokenVersion, scope: 'export' },
    { expiresIn: FILE_LINK_TTL },
  );
}

/** Issues a signed link: short-lived access to ONE file. */
export function issueFileToken(
  app: FastifyInstance,
  user: AuthUser & { tokenVersion: number },
  space: string,
  path: string,
): string {
  return app.jwt.sign(
    { sub: String(user.id), ver: user.tokenVersion, scope: 'file', space, path },
    { expiresIn: FILE_LINK_TTL },
  );
}
