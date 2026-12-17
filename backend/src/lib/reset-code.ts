import crypto from 'node:crypto';

/** 6-digit recovery code, easy to type on a phone. */
export function generateResetCode(): string {
  return String(crypto.randomInt(0, 1_000_000)).padStart(6, '0');
}

/** Hash stored in the database; the code itself only exists in the email. */
export function hashResetCode(code: string): string {
  return crypto.createHash('sha256').update(code.replace(/\D/g, '')).digest('hex');
}

/** Compares hashes in constant time (doesn't reveal how many characters matched). */
export function sameHash(a: string, b: string): boolean {
  const bufA = Buffer.from(a);
  const bufB = Buffer.from(b);
  return bufA.length === bufB.length && crypto.timingSafeEqual(bufA, bufB);
}
