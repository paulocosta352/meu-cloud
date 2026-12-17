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
/** Consecutive wrong passwords (from any IP) before the account is locked for a while. */
/** Consecutive failures from the same IP on an account before that IP is blocked for it. */
export const LOGIN_MAX_FAILURES = 10;
/**
 * Failures on an account, across all IPs, before locking it for everyone. Deliberately
 * high: it stops attacks from many IPs without letting 10 attempts by a stranger
 * lock out the account owner.
 */
export const LOGIN_ACCOUNT_MAX_FAILURES = 100;
export const LOGIN_LOCK_MINUTES = 15;
const LOGIN_FAILURES_CAP = 10_000;

/** Failure counters with a time window and bounded size (in memory only). */
class FailureCounter {
  private readonly entries = new Map<string, { count: number; since: number }>();
  private readonly windowMs: number;

  constructor(windowMs: number) {
    this.windowMs = windowMs;
  }

  /** Seconds left until unlock, or 0 if not locked. */
  lockedFor(key: string, max: number, now: number): number {
    const entry = this.entries.get(key);
    if (!entry) return 0;
    if (now - entry.since >= this.windowMs) {
      this.entries.delete(key);
      return 0;
    }
    return entry.count >= max ? Math.ceil((entry.since + this.windowMs - now) / 1000) : 0;
  }

  add(key: string, now: number): void {
    const entry = this.entries.get(key) ?? { count: 0, since: now };
    entry.count++;
    this.entries.set(key, entry);
    if (this.entries.size <= LOGIN_FAILURES_CAP) return;
    // Expired entries first; only then the oldest. That way an attacker can't
    // flush an account's counter by inventing thousands of usernames.
    for (const [k, e] of this.entries) {
      if (now - e.since >= this.windowMs) this.entries.delete(k);
    }
    while (this.entries.size > LOGIN_FAILURES_CAP) {
      const oldest = this.entries.keys().next().value;
      if (oldest === undefined) break;
      this.entries.delete(oldest);
    }
  }

  delete(key: string): void {
    this.entries.delete(key);
  }

  /** Deletes every key starting with [prefix]. */
  deletePrefix(prefix: string): void {
    for (const k of this.entries.keys()) if (k.startsWith(prefix)) this.entries.delete(k);
  }
}

export interface AuthServiceDeps {
  db: Database;
  users: UsersRepository;
  invites: InvitesRepository;
  resets: PasswordResetsRepository;
  hasher: PasswordHasher;
  mailer: Mailer;
  now?: () => Date;
  /** Called if sending an email fails (the HTTP request has already responded). */
  onMailError?: (err: unknown) => void;
}

/** Registration, login, password recovery and own-account management. */
export class AuthService {
  private readonly db: Database;
  private readonly users: UsersRepository;
  private readonly invites: InvitesRepository;
  private readonly resets: PasswordResetsRepository;
  private readonly hasher: PasswordHasher;
  private readonly mailer: Mailer;
  private readonly now: () => Date;
  private readonly onMailError: (err: unknown) => void;
  /** Login failures by username (in memory: a restart clears them, which is acceptable). */
  private readonly clientFailures = new FailureCounter(LOGIN_LOCK_MINUTES * 60_000);
  private readonly accountFailures = new FailureCounter(LOGIN_LOCK_MINUTES * 60_000);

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

  /** Creates an account using an invite code. */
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

    // Hashing is slow (on purpose): do it BEFORE the transaction so it isn't blocked.
    const passwordHash = await this.hasher.hash(input.password);
    const codeHash = hashInviteCode(input.inviteCode);

    // All or nothing: verify invite + create user + consume the invite.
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

  async login(rawUsername: string, password: string, ip = 'unknown'): Promise<User> {
    const username = normalizeUsername(rawUsername);
    // Two counters: per account+IP (blocks guessers without locking out the owner)
    // and per account (stops attacks from many IPs). Nonexistent usernames count too, so
    // we don't reveal which ones exist.
    const now = this.now().getTime();
    const clientKey = `${username}|${ip}`;
    const wait = Math.max(
      this.clientFailures.lockedFor(clientKey, LOGIN_MAX_FAILURES, now),
      this.accountFailures.lockedFor(username, LOGIN_ACCOUNT_MAX_FAILURES, now),
    );
    if (wait > 0) throw new AppError('RATE_LIMITED', { details: { retryAfterSeconds: wait } });

    const user = this.users.findByUsername(username);
    const ok = await this.hasher.verify(password, user?.passwordHash);
    if (!ok || !user) {
      this.clientFailures.add(clientKey, now);
      this.accountFailures.add(username, now);
      throw new AppError('INVALID_CREDENTIALS');
    }
    this.clientFailures.delete(clientKey);
    return user;
  }

  /** After recovering the password by email, the account is no longer locked. */
  private clearLoginFailures(username: string): void {
    this.clientFailures.deletePrefix(`${username}|`);
    this.accountFailures.delete(username);
  }

  /**
   * "Forgot my password": sends a 6-digit code to the account's email.
   * Accepts the username or the email. ALWAYS responds the same way (even if the
   * account doesn't exist or has no email), so it doesn't reveal which accounts exist.
   */
  async requestPasswordReset(login: string, lang: Language = DEFAULT_LANGUAGE): Promise<void> {
    const user = this.findByLogin(login);
    if (!user?.email) return;

    const code = generateResetCode();
    const expiresAt = new Date(this.now().getTime() + RESET_CODE_MINUTES * 60 * 1000).toISOString();
    this.resets.replace({ userId: user.id, codeHash: hashResetCode(code), expiresAt });

    // Sent in the background: the HTTP response takes the same time whether the account exists or not
    // (waiting for SMTP would reveal, by timing, that the user exists).
    void this.mailer
      .send({
        to: user.email,
        // In the requester's language (the app sends its own).
        subject: t(lang, 'email.reset.subject'),
        text: t(lang, 'email.reset.body', {
          username: user.username,
          code,
          minutes: RESET_CODE_MINUTES,
        }),
      })
      .catch((err: unknown) => this.onMailError(err));
  }

  /** Sets a new password with the code received by email. Ends the other sessions. */
  async resetPassword(input: { login: string; code: string; newPassword: string }): Promise<User> {
    const user = this.findByLogin(input.login);
    const reset = user ? this.resets.findActive(user.id) : undefined;
    const now = this.now().toISOString();

    if (!user || !reset || reset.expiresAt <= now || reset.attempts >= RESET_MAX_ATTEMPTS) {
      throw new AppError('RESET_CODE_INVALID');
    }
    if (!sameHash(hashResetCode(input.code), reset.codeHash)) {
      // Attempt limit: 6 digits are easy to guess without this protection.
      this.resets.addAttempt(reset.id);
      throw new AppError('RESET_CODE_INVALID');
    }

    validateCredentials(user.username, input.newPassword);
    const passwordHash = await this.hasher.hash(input.newPassword);
    const updated = transaction(this.db, () => {
      this.resets.markUsed(reset.id, now);
      return this.users.updatePassword(user.id, passwordHash)!;
    });
    this.clearLoginFailures(user.username);
    return updated;
  }

  /** Changes the password. Returns the updated user (with a new token_version). */
  async changePassword(
    userId: number,
    currentPassword: string,
    newPassword: string,
  ): Promise<User> {
    const user = await this.verifyCurrentPassword(userId, currentPassword);
    validateCredentials(user.username, newPassword);
    return this.users.updatePassword(user.id, await this.hasher.hash(newPassword))!;
  }

  /** Changes the account's own email (requires the current password). */
  async changeEmail(userId: number, currentPassword: string, rawEmail: string): Promise<User> {
    const user = await this.verifyCurrentPassword(userId, currentPassword);
    const email = normalizeEmail(rawEmail);
    validateEmail(email);
    const owner = this.users.findByEmail(email);
    if (owner && owner.id !== user.id) throw new AppError('EMAIL_TAKEN');
    return this.users.updateEmail(user.id, email)!;
  }

  /**
   * Confirms a token's owner is still valid: exists and the token_version matches
   * (if the password changed or the user was removed, old tokens stop working).
   */
  resolveTokenUser(userId: number, tokenVersion: number): User | undefined {
    const user = this.users.findById(userId);
    return user && user.tokenVersion === tokenVersion ? user : undefined;
  }

  /** Looks up by email (if it contains "@") or by username. */
  private findByLogin(login: string): User | undefined {
    return login.includes('@')
      ? this.users.findByEmail(normalizeEmail(login))
      : this.users.findByUsername(normalizeUsername(login));
  }

  /** Confirms the signed-in user's password (e.g. before deleting the account). */
  async verifyCurrentPassword(userId: number, password: string): Promise<User> {
    const user = this.users.findById(userId);
    if (!user) throw new AppError('UNAUTHENTICATED');
    if (!(await this.hasher.verify(password, user.passwordHash))) {
      throw new AppError('INVALID_CURRENT_PASSWORD');
    }
    return user;
  }
}
