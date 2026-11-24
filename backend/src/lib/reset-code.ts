import crypto from 'node:crypto';

/** Código de recuperação de 6 dígitos, fácil de escrever no telemóvel. */
export function generateResetCode(): string {
  return String(crypto.randomInt(0, 1_000_000)).padStart(6, '0');
}

/** Hash guardado na base de dados; o código em si só existe no email. */
export function hashResetCode(code: string): string {
  return crypto.createHash('sha256').update(code.replace(/\D/g, '')).digest('hex');
}

/** Compara hashes em tempo constante (não revela quantos caracteres acertaram). */
export function sameHash(a: string, b: string): boolean {
  const bufA = Buffer.from(a);
  const bufB = Buffer.from(b);
  return bufA.length === bufB.length && crypto.timingSafeEqual(bufA, bufB);
}
