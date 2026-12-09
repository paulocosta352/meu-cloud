import { LEGAL_VERSION } from '../../legal/vendor.ts';

export const ROLES = ['user', 'admin'] as const;
export type Role = (typeof ROLES)[number];

/** Utilizador tal como existe na base de dados (inclui o hash — nunca enviar ao cliente). */
export interface User {
  id: number;
  username: string;
  /** Para recuperar a password. Pode faltar em contas antigas. */
  email: string | null;
  passwordHash: string;
  role: Role;
  tokenVersion: number;
  /** Limite do espaço pessoal em bytes; `null` = sem limite. */
  quotaBytes: number | null;
  createdAt: string;
  /** Língua da app desta pessoa (pt, en…), guardada ao entrar; `null` = ainda não se sabe. */
  language: string | null;
  /** Versão da Licença/Termos que aceitou (`null` = ainda nenhuma). */
  legalVersion: string | null;
}

/** O que é seguro mostrar ao cliente. */
export interface PublicUser {
  id: number;
  username: string;
  email: string | null;
  role: Role;
  quotaBytes: number | null;
  createdAt: string;
  /** Já aceitou a versão atual dos Termos? (senão a app pede antes de continuar) */
  legalAccepted: boolean;
}

/** O utilizador autenticado num pedido. */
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
