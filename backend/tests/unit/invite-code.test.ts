import { describe, expect, it } from 'vitest';
import {
  generateInviteCode,
  hashInviteCode,
  normalizeInviteCode,
} from '../../src/lib/invite-code.ts';

describe('códigos de convite', () => {
  it('têm o formato XXXX-XXXX-XXXX sem caracteres ambíguos', () => {
    for (let i = 0; i < 50; i++) {
      const code = generateInviteCode();
      expect(code).toMatch(/^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$/);
    }
  });

  it('são diferentes entre si', () => {
    const codes = new Set(Array.from({ length: 200 }, generateInviteCode));
    expect(codes.size).toBe(200);
  });

  it('aceitam minúsculas, espaços e sem hífens', () => {
    expect(normalizeInviteCode(' k7rm-2xqp 9hta ')).toBe('K7RM2XQP9HTA');
    expect(hashInviteCode('k7rm2xqp9hta')).toBe(hashInviteCode('K7RM-2XQP-9HTA'));
  });

  it('o hash não contém o código', () => {
    const code = generateInviteCode();
    expect(hashInviteCode(code)).not.toContain(normalizeInviteCode(code));
    expect(hashInviteCode(code)).toMatch(/^[0-9a-f]{64}$/);
  });
});
