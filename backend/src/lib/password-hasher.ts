import bcrypt from 'bcryptjs';

/** Username and password rules (used by the HTTP schemas and the services). */
export const USERNAME_PATTERN = '^[a-z0-9_-]{3,32}$';
export const PASSWORD_MIN_LENGTH = 8;
export const PASSWORD_MAX_LENGTH = 72; // bcrypt limit

/** Generates and verifies password hashes (bcrypt). */
export class PasswordHasher {
  private readonly rounds: number;
  /** "Dummy" hash to compare against when the user doesn't exist (same response time). */
  private readonly dummyHash: string;

  constructor(rounds: number) {
    this.rounds = rounds;
    this.dummyHash = bcrypt.hashSync('dummy-password', rounds);
  }

  hash(password: string): Promise<string> {
    return bcrypt.hash(password, this.rounds);
  }

  /**
   * Compares a password with a hash. If `hash` is undefined (nonexistent user),
   * it still compares against a dummy hash: that way an attacker can't tell which
   * usernames exist just from how long the response takes.
   */
  async verify(password: string, hash: string | undefined): Promise<boolean> {
    const ok = await bcrypt.compare(password, hash ?? this.dummyHash);
    return ok && hash !== undefined;
  }
}
