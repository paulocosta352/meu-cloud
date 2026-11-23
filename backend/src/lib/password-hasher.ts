import bcrypt from 'bcryptjs';

/** Regras de nomes e passwords (usadas pelos schemas HTTP e pelos serviços). */
export const USERNAME_PATTERN = '^[a-z0-9_-]{3,32}$';
export const PASSWORD_MIN_LENGTH = 8;
export const PASSWORD_MAX_LENGTH = 72; // limite do bcrypt

/** Gera e verifica hashes de passwords (bcrypt). */
export class PasswordHasher {
  private readonly rounds: number;
  /** Hash "falso" para comparar quando o utilizador não existe (tempo de resposta igual). */
  private readonly dummyHash: string;

  constructor(rounds: number) {
    this.rounds = rounds;
    this.dummyHash = bcrypt.hashSync('dummy-password', rounds);
  }

  hash(password: string): Promise<string> {
    return bcrypt.hash(password, this.rounds);
  }

  /**
   * Compara uma password com um hash. Se `hash` for undefined (utilizador inexistente),
   * compara na mesma com um hash falso: assim um atacante não consegue descobrir que
   * nomes existem só pelo tempo que a resposta demora.
   */
  async verify(password: string, hash: string | undefined): Promise<boolean> {
    const ok = await bcrypt.compare(password, hash ?? this.dummyHash);
    return ok && hash !== undefined;
  }
}
