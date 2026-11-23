export const ROLES = ['user', 'admin'] as const;
export type Role = (typeof ROLES)[number];

/** Utilizador tal como existe na base de dados (inclui o hash — nunca enviar ao cliente). */
export interface User {
  id: number;
  username: string;
  passwordHash: string;
  role: Role;
  tokenVersion: number;
  createdAt: string;
}

/** O que é seguro mostrar ao cliente. */
export interface PublicUser {
  id: number;
  username: string;
  role: Role;
  createdAt: string;
}

/** O utilizador autenticado num pedido. */
export interface AuthUser {
  id: number;
  username: string;
  role: Role;
}

export function toPublicUser(user: User): PublicUser {
  return { id: user.id, username: user.username, role: user.role, createdAt: user.createdAt };
}
