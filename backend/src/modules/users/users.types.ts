import { LEGAL_VERSION } from '../../legal/vendor.ts';

export const ROLES = ['user', 'admin'] as const;
export type Role = (typeof ROLES)[number];

/** User as stored in the database (includes the hash — never send to the client). */
export interface User {
  id: number;
  username: string;
  /** For password recovery. May be missing on old accounts. */
  email: string | null;
  passwordHash: string;
  role: Role;
  tokenVersion: number;
  /** Personal space limit in bytes; `null` = unlimited. */
  quotaBytes: number | null;
  createdAt: string;
  /** This person's app language (pt, en…), stored on sign-in; `null` = not known yet. */
  language: string | null;
  /** License/Terms version they accepted (`null` = none yet). */
  legalVersion: string | null;
}

/** What is safe to show the client. */
export interface PublicUser {
  id: number;
  username: string;
  email: string | null;
  role: Role;
  quotaBytes: number | null;
  createdAt: string;
  /** Have they accepted the current Terms version? (otherwise the app asks before continuing) */
  legalAccepted: boolean;
}

/** The authenticated user in a request. */
export interface AuthUser {
  id: number;
  username: string;
  role: Role;
}

export function toPublicUser(user: User): PublicUser {
  return {
    id: user.id,
    username: user.username,
    email: user.email,
    role: user.role,
    quotaBytes: user.quotaBytes,
    createdAt: user.createdAt,
    legalAccepted: user.legalVersion === LEGAL_VERSION,
  };
}
