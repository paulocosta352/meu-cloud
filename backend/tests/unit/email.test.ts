import { describe, expect, it } from 'vitest';
import { AppError } from '../../src/errors/app-error.ts';
import {
  EMAIL_MAX_LENGTH,
  normalizeEmail,
  validateEmail,
} from '../../src/modules/users/users.service.ts';

describe('normalizeEmail', () => {
  it('tira espaços e passa a minúsculas', () => {
    expect(normalizeEmail('  Ana@Exemplo.PT ')).toBe('ana@exemplo.pt');
  });
});

describe('validateEmail', () => {
  it.each(['ana@exemplo.pt', 'a.b+c@sub.dominio.com'])('aceita %s', (email) => {
    expect(() => validateEmail(email)).not.toThrow();
  });

  it.each(['', 'ana', 'ana@', '@exemplo.pt', 'ana@exemplo', 'a na@exemplo.pt', 'a@b@c.pt'])(
    'recusa "%s" com VALIDATION_ERROR no campo email',
    (email) => {
      try {
        validateEmail(email);
        expect.fail('devia ter lançado');
      } catch (err) {
        expect(err).toBeInstanceOf(AppError);
        expect((err as AppError).code).toBe('VALIDATION_ERROR');
        expect((err as AppError).detailsIn('pt')).toEqual([
          { field: 'email', message: 'Email inválido' },
        ]);
      }
    },
  );

  it('recusa emails maiores do que o limite', () => {
    const email = `${'a'.repeat(EMAIL_MAX_LENGTH)}@exemplo.pt`;
    expect(() => validateEmail(email)).toThrow(AppError);
  });
});
