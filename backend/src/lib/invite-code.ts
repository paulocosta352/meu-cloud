import crypto from 'node:crypto';

// Sem 0/O e 1/I/L para não haver confusões ao ditar ou escrever o código.
const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const GROUPS = 3;
const GROUP_SIZE = 4;

/** Gera um código de convite legível, ex.: "K7RM-2XQP-9HTA" (~60 bits de aleatoriedade). */
export function generateInviteCode(): string {
  const groups: string[] = [];
  for (let g = 0; g < GROUPS; g++) {
    let group = '';
    for (let i = 0; i < GROUP_SIZE; i++) group += ALPHABET[crypto.randomInt(ALPHABET.length)];
    groups.push(group);
  }
  return groups.join('-');
}

/** Normaliza o que o utilizador escreveu: maiúsculas, sem espaços nem hífens. */
export function normalizeInviteCode(code: string): string {
  return code.toUpperCase().replace(/[^A-Z0-9]/g, '');
}

/** Hash guardado na base de dados (se a BD for roubada, os códigos não ficam expostos). */
export function hashInviteCode(code: string): string {
  return crypto.createHash('sha256').update(normalizeInviteCode(code)).digest('hex');
}
