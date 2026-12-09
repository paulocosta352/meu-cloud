import { DEFAULT_LANGUAGE, t, type Language } from '../../i18n/i18n.ts';
import { transaction, type Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import { hashInviteCode } from '../../lib/invite-code.ts';
import type { Mailer } from '../../lib/mailer.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { generateResetCode, hashResetCode, sameHash } from '../../lib/reset-code.ts';
import type { InvitesRepository } from '../invites/invites.repository.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import {
  normalizeEmail,
  normalizeUsername,
  validateCredentials,
  validateEmail,
} from '../users/users.service.ts';
import type { User } from '../users/users.types.ts';
import type { PasswordResetsRepository } from './password-resets.repository.ts';

export const RESET_CODE_MINUTES = 15;
export const RESET_MAX_ATTEMPTS = 5;
/** Passwords erradas seguidas (de qualquer IP) antes de bloquear a conta por um tempo. */
export const LOGIN_MAX_FAILURES = 10;
export const LOGIN_LOCK_MINUTES = 15;

export interface AuthServiceDeps {
  db: Database;
  users: UsersRepository;
  invites: InvitesRepository;
  resets: PasswordResetsRepository;
  hasher: PasswordHasher;
  mailer: Mailer;
  now?: () => Date;
  /** Chamado se o envio de um email falhar (o pedido HTTP já respondeu). */
  onMailError?: (err: unknown) => void;
}

/** Registo, login, recuperação de password e gestão da própria conta. */
export class AuthService {
  private readonly db: Database;
  private readonly users: UsersRepository;
  private readonly invites: InvitesRepository;
  private readonly resets: PasswordResetsRepository;
  private readonly hasher: PasswordHasher;
  private readonly mailer: Mailer;
  private readonly now: () => Date;
  private readonly onMailError: (err: unknown) => void;
  /** Falhas de login por nome (em memória: um reinício limpa, o que é aceitável). */
  private readonly loginFailures = new Map<string, { count: number; since: number }>();

  constructor(deps: AuthServiceDeps) {
    this.onMailError = deps.onMailError ?? ((err) => console.error('Falha ao enviar email:', err));
    this.db = deps.db;
    this.users = deps.users;
    this.invites = deps.invites;
    this.resets = deps.resets;
    this.hasher = deps.hasher;
    this.mailer = deps.mailer;
    this.now = deps.now ?? (() => new Date());
  }

  /** Cria uma conta usando um código de convite. */
  async register(input: {
    inviteCode: string;
    username: string;
    email: string;
    password: string;
  }): Promise<User> {
    const username = normalizeUsername(input.username);
    const email = normalizeEmail(input.email);
    validateCredentials(username, input.password);
    validateEmail(email);

    // O hash é lento (de propósito): faz-se ANTES da transação para não a bloquear.
    const passwordHash = await this.hasher.hash(input.password);
    const codeHash = hashInviteCode(input.inviteCode);

    // Tudo ou nada: verificar convite + criar utilizador + gastar o convite.
    return transaction(this.db, () => {
      const now = this.now().toISOString();
      const invite = this.invites.findUsable(codeHash, now);
      if (!invite) throw new AppError('INVITE_INVALID');
      if (this.users.findByUsername(username)) throw new AppError('USERNAME_TAKEN');
      if (this.users.findByEmail(email)) throw new AppError('EMAIL_TAKEN');

      const user = this.users.insert({ username, email, passwordHash, role: invite.role });
      this.invites.markUsed(invite.id, user.id, now);
      return user;
    });
  }

  async login(rawUsername: string, password: string): Promise<User> {
    const username = normalizeUsername(rawUsername);
    // Contra quem tenta adivinhar a password a partir de muitos IPs (o limite por IP
    // não chega). Conta também nomes que não existem, para não revelar quais existem.
    const now = this.now().getTime();
    const lockMs = LOGIN_LOCK_MINUTES * 60_000;
    const failures = this.loginFailures.get(username);
    if (failures && now - failures.since >= lockMs) this.loginFailures.delete(username);
    else if (failures && failures.count >= LOGIN_MAX_FAILURES) {
      throw new AppError('RATE_LIMITED', {
        details: { retryAfterSeconds: Math.ceil((failures.since + lockMs - now) / 1000) },
      });
    }

    const user = this.users.findByUsername(username);
    const ok = await this.hasher.verify(password, user?.passwordHash);
    if (!ok || !user) {
      const entry = this.loginFailures.get(username) ?? { count: 0, since: now };
      entry.count++;
      this.loginFailures.set(username, entry);
      // Não deixar o mapa crescer sem fim (nomes inventados por um atacante).
      if (this.loginFailures.size > 10_000) {
        const oldest = this.loginFailures.keys().next().value;
        if (oldest !== undefined) this.loginFailures.delete(oldest);
      }
      throw new AppError('INVALID_CREDENTIALS');
    }
    this.loginFailures.delete(username);
    return user;
  }

  /**
   * "Esqueci-me da password": envia um código de 6 dígitos para o email da conta.
   * Aceita o nome de utilizador ou o email. Responde SEMPRE da mesma forma (mesmo que a
   * conta não exista ou não tenha email), para não revelar que contas existem.
   */
  async requestPasswordReset(login: string, lang: Language = DEFAULT_LANGUAGE): Promise<void> {
    const user = this.findByLogin(login);
    if (!user?.email) return;

    const code = generateResetCode();
    const expiresAt = new Date(this.now().getTime() + RESET_CODE_MINUTES * 60 * 1000).toISOString();
    this.resets.replace({ userId: user.id, codeHash: hashResetCode(code), expiresAt });

    // Envio em segundo plano: a resposta HTTP demora o mesmo quer a conta exista quer não
    // (esperar pelo SMTP revelaria, pelo tempo, que o utilizador existe).
    void this.mailer
      .send({
        to: user.email,
        // Na língua de quem pede (a app manda a dela).
        subject: t(lang, 'email.reset.subject'),
        text: t(lang, 'email.reset.body', {
          username: user.username,
          code,
          minutes: RESET_CODE_MINUTES,
        }),
      })
      .catch((err: unknown) => this.onMailError(err));
  }

  /** Define uma nova password com o código recebido por email. Termina as outras sessões. */
  async resetPassword(input: { login: string; code: string; newPassword: string }): Promise<User> {
    const user = this.findByLogin(input.login);
    const reset = user ? this.resets.findActive(user.id) : undefined;
    const now = this.now().toISOString();

    if (!user || !reset || reset.expiresAt <= now || reset.attempts >= RESET_MAX_ATTEMPTS) {
      throw new AppError('RESET_CODE_INVALID');
    }
    if (!sameHash(hashResetCode(input.code), reset.codeHash)) {
      // Limite de tentativas: 6 dígitos são fáceis de adivinhar sem esta proteção.
      this.resets.addAttempt(reset.id);
      throw new AppError('RESET_CODE_INVALID');
    }

    validateCredentials(user.username, input.newPassword);
    const passwordHash = await this.hasher.hash(input.newPassword);
    return transaction(this.db, () => {
      this.resets.markUsed(reset.id, now);
      return this.users.updatePassword(user.id, passwordHash)!;
    });
  }

  /** Muda a password. Devolve o utilizador atualizado (com nova token_version). */
  async changePassword(
    userId: number,
    currentPassword: string,
    newPassword: string,
  ): Promise<User> {
    const user = await this.verifyCurrentPassword(userId, currentPassword);
    validateCredentials(user.username, newPassword);
    return this.users.updatePassword(user.id, await this.hasher.hash(newPassword))!;
  }

  /** Muda o email da própria conta (exige a password atual). */
  async changeEmail(userId: number, currentPassword: string, rawEmail: string): Promise<User> {
    const user = await this.verifyCurrentPassword(userId, currentPassword);
    const email = normalizeEmail(rawEmail);
    validateEmail(email);
    const owner = this.users.findByEmail(email);
    if (owner && owner.id !== user.id) throw new AppError('EMAIL_TAKEN');
    return this.users.updateEmail(user.id, email)!;
  }

  /**
   * Confirma que o dono de um token ainda é válido: existe e a token_version coincide
   * (se mudou a password ou foi removido, os tokens antigos deixam de servir).
   */
  resolveTokenUser(userId: number, tokenVersion: number): User | undefined {
    const user = this.users.findById(userId);
    return user && user.tokenVersion === tokenVersion ? user : undefined;
  }

  /** Procura por email (se tiver "@") ou por nome de utilizador. */
  private findByLogin(login: string): User | undefined {
    return login.includes('@')
      ? this.users.findByEmail(normalizeEmail(login))
      : this.users.findByUsername(normalizeUsername(login));
  }

  /** Confirma a password de quem está com sessão iniciada (ex.: antes de apagar a conta). */
  async verifyCurrentPassword(userId: number, password: string): Promise<User> {
    const user = this.users.findById(userId);
    if (!user) throw new AppError('UNAUTHENTICATED');
    if (!(await this.hasher.verify(password, user.passwordHash))) {
      throw new AppError('INVALID_CURRENT_PASSWORD');
    }
    return user;
  }
}
