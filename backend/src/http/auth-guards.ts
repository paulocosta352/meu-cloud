import type { FastifyInstance, FastifyRequest } from 'fastify';
import { AppError } from '../errors/app-error.ts';
import type { AuthService } from '../modules/auth/auth.service.ts';
import type { AuthUser, User } from '../modules/users/users.types.ts';
import type { TokenPayload } from '../types/fastify.d.ts';

/** Validade dos links assinados para ficheiros. */
export const FILE_LINK_TTL = '15m';

export interface AuthGuards {
  /**
   * Exige um token de sessão válido (cabeçalho Authorization) e preenche
   * `request.currentUser`. Em rotas com `config.allowFileLink`, aceita também um link
   * assinado (`?access=...`) — mas só para o ficheiro exato para que foi emitido.
   */
  authenticate(request: FastifyRequest): Promise<void>;
  /** Exige que o utilizador seja admin (usar depois de `authenticate`). */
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

/** Os parâmetros de um ZIP batem certo com os do link? (corre antes da validação) */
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

      // Link assinado: só em rotas que o permitem e só para o ficheiro do link.
      if (query.access !== undefined) {
        if (!request.routeOptions.config.allowFileLink) throw new AppError('UNAUTHENTICATED');
        let payload: TokenPayload;
        try {
          payload = app.jwt.verify<TokenPayload>(query.access);
        } catch {
          throw new AppError('UNAUTHENTICATED');
        }
        const space = query.space ?? 'personal';
        // A exportação da conta só aceita o token de exportação, e esse token só serve
        // nessa rota: um link de um ficheiro ou de um ZIP nunca descarrega a conta inteira.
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
      // Um link de ficheiro NUNCA serve como sessão (não dá acesso ao resto da API).
      if (payload.scope !== undefined) throw new AppError('UNAUTHENTICATED');
      setUser(request, payload);
    },

    async requireAdmin(request) {
      if (currentUser(request).role !== 'admin') throw new AppError('FORBIDDEN');
    },
  };
}

/** O utilizador autenticado (para usar em rotas protegidas por `authenticate`). */
export function currentUser(request: FastifyRequest): AuthUser {
  if (!request.currentUser) throw new AppError('UNAUTHENTICATED');
  return request.currentUser;
}

/** Emite um token de sessão para o utilizador. */
export function issueToken(app: FastifyInstance, user: User): string {
  return app.jwt.sign({ sub: String(user.id), ver: user.tokenVersion });
}

/** Link assinado para um ZIP: só para ESTES caminhos (e esta pasta partilhada). */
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

/** Link assinado para descarregar a exportação da própria conta (só essa rota). */
export function issueExportToken(
  app: FastifyInstance,
  user: AuthUser & { tokenVersion: number },
): string {
  return app.jwt.sign(
    { sub: String(user.id), ver: user.tokenVersion, scope: 'export' },
    { expiresIn: FILE_LINK_TTL },
  );
}

/** Emite um link assinado: acesso de curta duração a UM ficheiro. */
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
