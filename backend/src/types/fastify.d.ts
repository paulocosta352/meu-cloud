// Adds our types to Fastify's and @fastify/jwt's.
import '@fastify/jwt';
import 'fastify';
import type { AuthUser } from '../modules/users/users.types.ts';

/** JWT token payload. */
export interface TokenPayload {
  /** User id (as a string, as the JWT spec requires). */
  sub: string;
  /** The user's token_version when the token was issued. */
  ver: number;
  /**
   * Absent = session token (normal API access).
   * "file" = signed link: grants access to ONE file only (space + path), briefly.
   * "share" = access to a password-protected public link, after the person enters it.
   */
  scope?: 'file' | 'share' | 'zip' | 'request' | 'export';
  space?: string;
  path?: string;
  /** Public link id (scope "share"). */
  link?: number;
  /** Password-protected file request id (scope "request"). */
  request?: number;
  /** ZIP (scope "zip"): the requested paths and the shared folder, if any. */
  paths?: string[];
  share?: number;
  /** Disk folder attached by the admin (scope "zip"). */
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
    /** The route accepts a signed link (?access=...) instead of the Authorization header. */
    allowFileLink?: boolean;
    /** The route is the account export one (accepts a signed link with scope "export"). */
    accountExport?: boolean;
  }
  interface FastifyRequest {
    /** Populated by the `authenticate` guard. */
    currentUser: AuthUser | null;
  }
}
