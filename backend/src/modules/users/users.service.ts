import path from 'node:path';
import fsp from 'node:fs/promises';
import { AppError, type FieldIssue } from '../../errors/app-error.ts';
import {
  PASSWORD_MAX_LENGTH,
  PASSWORD_MIN_LENGTH,
  USERNAME_PATTERN,
  type PasswordHasher,
} from '../../lib/password-hasher.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { UsersRepository } from './users.repository.ts';
import { ROLES, toPublicUser, type PublicUser, type Role, type User } from './users.types.ts';

const usernameRegex = new RegExp(USERNAME_PATTERN);

// Validação simples e prática: algo@algo.algo, sem espaços. A prova real de que o email
// existe é o código de recuperação chegar lá.
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
export const EMAIL_MAX_LENGTH = 254;

export function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

/** Lança VALIDATION_ERROR se o email não for válido. */
export function validateEmail(email: string): void {
  if (!EMAIL_REGEX.test(email) || email.length > EMAIL_MAX_LENGTH) {
    throw new AppError('VALIDATION_ERROR', {
      details: [{ field: 'email', key: 'validation.email' } satisfies FieldIssue],
    });
  }
}

export function normalizeUsername(username: string): string {
  return username.trim().toLowerCase();
}

/** Valida as regras de nome e password. Lança VALIDATION_ERROR com os detalhes. */
export function validateCredentials(username: string, password: string): void {
  const details: FieldIssue[] = [];
  if (!usernameRegex.test(username)) {
    details.push({
      field: 'username',
      key: 'validation.username',
    });
  }
  if (password.length < PASSWORD_MIN_LENGTH || password.length > PASSWORD_MAX_LENGTH) {
    details.push({
      field: 'password',
      key: 'validation.password',
      params: { min: PASSWORD_MIN_LENGTH, max: PASSWORD_MAX_LENGTH },
    });
  }
  if (details.length > 0) throw new AppError('VALIDATION_ERROR', { details });
}

/** Regras de negócio sobre utilizadores (gestão pelo admin e pelo CLI). */
export class UsersService {
  private readonly users: UsersRepository;
  private readonly hasher: PasswordHasher;
  private readonly layout: StorageLayout;

  constructor(users: UsersRepository, hasher: PasswordHasher, layout: StorageLayout) {
    this.users = users;
    this.hasher = hasher;
    this.layout = layout;
  }

  list(): PublicUser[] {
    return this.users.list().map(toPublicUser);
  }

  /** Cria um utilizador diretamente (usado pelo CLI para criar o primeiro admin). */
  async create(rawUsername: string, password: string, role: Role = 'user'): Promise<User> {
    const username = normalizeUsername(rawUsername);
    validateCredentials(username, password);
    if (!ROLES.includes(role)) throw new AppError('VALIDATION_ERROR', { key: 'error.invalidRole' });
    if (this.users.findByUsername(username)) throw new AppError('USERNAME_TAKEN');

    const passwordHash = await this.hasher.hash(password);
    return this.users.insert({ username, passwordHash, role });
  }

  /** Define uma nova password (CLI: recuperação de conta). Termina as sessões ativas. */
  async resetPassword(rawUsername: string, newPassword: string): Promise<void> {
    const user = this.users.findByUsername(normalizeUsername(rawUsername));
    if (!user) throw new AppError('USER_NOT_FOUND');
    validateCredentials(user.username, newPassword);
    this.users.updatePassword(user.id, await this.hasher.hash(newPassword));
  }

  /** Define o email de um utilizador (CLI: contas criadas antes de haver email). */
  setEmail(rawUsername: string, rawEmail: string): User {
    const user = this.users.findByUsername(normalizeUsername(rawUsername));
    if (!user) throw new AppError('USER_NOT_FOUND');
    const email = normalizeEmail(rawEmail);
    validateEmail(email);
    const owner = this.users.findByEmail(email);
    if (owner && owner.id !== user.id) throw new AppError('EMAIL_TAKEN');
    return this.users.updateEmail(user.id, email)!;
  }

  /**
   * Remove um utilizador. Por defeito os ficheiros pessoais ficam no disco
   * (podem ser recuperados); com `deleteFiles` são apagados de vez.
   */
  /**
   * Apaga a PRÓPRIA conta: o registo (os favoritos, links, partilhas e o Lixo pessoal vão
   * atrás, por ON DELETE CASCADE) e os ficheiros pessoais, de vez. O que pôs no espaço
   * partilhado fica, porque é de todos. O último admin não se pode apagar: o servidor
   * ficava sem ninguém para gerir contas e convites.
   */
  async deleteOwnAccount(userId: number): Promise<void> {
    const user = this.users.findById(userId);
    if (!user) throw new AppError('UNAUTHENTICATED');
    if (user.role === 'admin' && this.users.list().filter((u) => u.role === 'admin').length <= 1) {
      throw new AppError('LAST_ADMIN');
    }
    this.users.delete(userId);
    await fsp.rm(this.layout.userDir(userId), { recursive: true, force: true });
    await fsp.rm(path.join(this.layout.root, 'vaults', String(userId)), {
      recursive: true,
      force: true,
    });
  }

  async delete(actorId: number, targetId: number, deleteFiles: boolean): Promise<void> {
    if (actorId === targetId) throw new AppError('CANNOT_DELETE_SELF');
    if (!this.users.delete(targetId)) throw new AppError('USER_NOT_FOUND');
    if (deleteFiles) {
      await fsp.rm(this.layout.userDir(targetId), { recursive: true, force: true });
    }
  }
}
