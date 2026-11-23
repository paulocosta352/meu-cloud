import { transaction, type Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import { hashInviteCode } from '../../lib/invite-code.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import type { InvitesRepository } from '../invites/invites.repository.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import { normalizeUsername, validateCredentials } from '../users/users.service.ts';
import type { User } from '../users/users.types.ts';

/** Registo, login e gestão da própria conta. */
export class AuthService {
  private readonly db: Database;
  private readonly users: UsersRepository;
  private readonly invites: InvitesRepository;
  private readonly hasher: PasswordHasher;
  private readonly now: () => Date;

  constructor(
    db: Database,
    users: UsersRepository,
    invites: InvitesRepository,
    hasher: PasswordHasher,
    now: () => Date = () => new Date(),
  ) {
    this.db = db;
    this.users = users;
    this.invites = invites;
    this.hasher = hasher;
    this.now = now;
  }

  /** Cria uma conta usando um código de convite. */
  async register(input: { inviteCode: string; username: string; password: string }): Promise<User> {
    const username = normalizeUsername(input.username);
    validateCredentials(username, input.password);

    // O hash é lento (de propósito): faz-se ANTES da transação para não a bloquear.
    const passwordHash = await this.hasher.hash(input.password);
    const codeHash = hashInviteCode(input.inviteCode);

    // Tudo ou nada: verificar convite + criar utilizador + gastar o convite.
    return transaction(this.db, () => {
      const now = this.now().toISOString();
      const invite = this.invites.findUsable(codeHash, now);
      if (!invite) throw new AppError('INVITE_INVALID');
      if (this.users.findByUsername(username)) throw new AppError('USERNAME_TAKEN');

      const user = this.users.insert({ username, passwordHash, role: invite.role });
      this.invites.markUsed(invite.id, user.id, now);
      return user;
    });
  }

  async login(rawUsername: string, password: string): Promise<User> {
    const user = this.users.findByUsername(normalizeUsername(rawUsername));
    const ok = await this.hasher.verify(password, user?.passwordHash);
    if (!ok || !user) throw new AppError('INVALID_CREDENTIALS');
    return user;
  }

  /** Muda a password. Devolve o utilizador atualizado (com nova token_version). */
  async changePassword(
    userId: number,
    currentPassword: string,
    newPassword: string,
  ): Promise<User> {
    const user = this.users.findById(userId);
    if (!user) throw new AppError('UNAUTHENTICATED');
    if (!(await this.hasher.verify(currentPassword, user.passwordHash))) {
      throw new AppError('INVALID_CURRENT_PASSWORD');
    }
    validateCredentials(user.username, newPassword);
    return this.users.updatePassword(user.id, await this.hasher.hash(newPassword))!;
  }

  /**
   * Confirma que o dono de um token ainda é válido: existe e a token_version coincide
   * (se mudou a password ou foi removido, os tokens antigos deixam de servir).
   */
  resolveTokenUser(userId: number, tokenVersion: number): User | undefined {
    const user = this.users.findById(userId);
    return user && user.tokenVersion === tokenVersion ? user : undefined;
  }
}
