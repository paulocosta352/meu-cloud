// Acrescenta os nossos tipos aos do Fastify e do @fastify/jwt.
import '@fastify/jwt';
import 'fastify';
import type { AuthUser } from '../modules/users/users.types.ts';

/** Conteúdo do token JWT. */
export interface TokenPayload {
  /** Id do utilizador (em texto, como manda a norma JWT). */
  sub: string;
  /** token_version do utilizador quando o token foi emitido. */
  ver: number;
}

declare module '@fastify/jwt' {
  interface FastifyJWT {
    payload: TokenPayload;
    user: TokenPayload;
  }
}

declare module 'fastify' {
  interface FastifyRequest {
    /** Preenchido pelo guard `authenticate`. */
    currentUser: AuthUser | null;
  }
}
