import crypto from 'node:crypto';

// No 0/O or 1/I/L, to avoid confusion when reading out or typing the code.
const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const GROUPS = 3;
const GROUP_SIZE = 4;

/** Generates a readable invite code, e.g. "K7RM-2XQP-9HTA" (~60 bits of randomness). */
export function generateInviteCode(): string {
  const groups: string[] = [];
  for (let g = 0; g < GROUPS; g++) {
    let group = '';
    for (let i = 0; i < GROUP_SIZE; i++) group += ALPHABET[crypto.randomInt(ALPHABET.length)];
    groups.push(group);
  }
  return groups.join('-');
}

/** Normalizes what the user typed: uppercase, no spaces or hyphens. */
export function normalizeInviteCode(code: string): string {
  return code.toUpperCase().replace(/[^A-Z0-9]/g, '');
}

/** Hash stored in the database (if the DB is stolen, the codes aren't exposed). */
export function hashInviteCode(code: string): string {
  return crypto.createHash('sha256').update(normalizeInviteCode(code)).digest('hex');
}
