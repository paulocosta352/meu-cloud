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
  /**
   * Ausente = token de sessão (acesso normal à API).
   * "file" = link assinado: só dá acesso a UM ficheiro (space + path), por pouco tempo.
   * "share" = acesso a um link público com password, depois de a pessoa a escrever.
   */
  scope?: 'file' | 'share' | 'zip' | 'request' | 'export';
  space?: string;
  path?: string;
  /** Id do link público (scope "share"). */
  link?: number;
  /** Id do pedido de ficheiros com password (scope "request"). */
  request?: number;
  /** ZIP (scope "zip"): os caminhos pedidos e a pasta partilhada, se houver. */
  paths?: string[];
  share?: number;
  /** Pasta de um disco juntada pelo admin (scope "zip"). */
  external?: number;
}

declare module '@fastify/jwt' {
  interface FastifyJWT {
    payload: TokenPayload;
    user: TokenPayload;
  }
}

declare module 'fastify' {
  interface FastifyContextConfig {
    /** A rota aceita um link assinado (?access=...) em vez do cabeçalho Authorization. */
    allowFileLink?: boolean;
    /** A rota é a da exportação da conta (aceita o link assinado de scope "export"). */
    accountExport?: boolean;
  }
  interface FastifyRequest {
    /** Preenchido pelo guard `authenticate`. */
    currentUser: AuthUser | null;
  }
}
