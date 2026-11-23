import type { FastifyInstance, FastifyRequest } from 'fastify';
import { AppError } from '../errors/app-error.ts';
import type { AuthService } from '../modules/auth/auth.service.ts';
import type { AuthUser, User } from '../modules/users/users.types.ts';
import type { TokenPayload } from '../types/fastify.d.ts';

export interface AuthGuards {
  /** Exige um token válido; preenche `request.currentUser`. */
  authenticate(request: FastifyRequest): Promise<void>;
  /** Exige que o utilizador seja admin (usar depois de `authenticate`). */
  requireAdmin(request: FastifyRequest): Promise<void>;
}

export function createAuthGuards(authService: AuthService): AuthGuards {
  return {
    async authenticate(request) {
      let payload: TokenPayload;
      try {
        payload = await request.jwtVerify<TokenPayload>();
      } catch {
        throw new AppError('UNAUTHENTICATED');
      }
      const user = authService.resolveTokenUser(Number(payload.sub), payload.ver);
      if (!user) throw new AppError('UNAUTHENTICATED');
      request.currentUser = { id: user.id, username: user.username, role: user.role };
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

/** Emite um token JWT para o utilizador. */
export function issueToken(app: FastifyInstance, user: User): string {
  return app.jwt.sign({ sub: String(user.id), ver: user.tokenVersion });
}
