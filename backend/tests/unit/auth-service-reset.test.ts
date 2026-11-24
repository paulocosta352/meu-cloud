import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { openDatabase, type Database } from '../../src/database/database.ts';
import type { Mailer } from '../../src/lib/mailer.ts';
import { PasswordHasher } from '../../src/lib/password-hasher.ts';
import { AuthService, RESET_CODE_MINUTES } from '../../src/modules/auth/auth.service.ts';
import { PasswordResetsRepository } from '../../src/modules/auth/password-resets.repository.ts';
import { InvitesRepository } from '../../src/modules/invites/invites.repository.ts';
import { UsersRepository } from '../../src/modules/users/users.repository.ts';
import { FakeMailer } from '../helpers/test-app.ts';

describe('AuthService: recuperação de password com relógio controlado', () => {
  let db: Database;
  let mailer: FakeMailer;
  let clock: Date;
  let service: AuthService;
  const hasher = new PasswordHasher(4);

  const build = (m: Mailer, onMailError?: (err: unknown) => void) =>
    new AuthService({
      db,
      users: new UsersRepository(db),
      invites: new InvitesRepository(db),
      resets: new PasswordResetsRepository(db),
      hasher,
      mailer: m,
      now: () => clock,
      onMailError,
    });

  const code = () => /\b(\d{6})\b/.exec(mailer.sent.at(-1)!.text)![1]!;
  const advance = (ms: number) => {
    clock = new Date(clock.getTime() + ms);
  };

  beforeEach(async () => {
    db = openDatabase(':memory:');
    new UsersRepository(db).insert({
      username: 'ana',
      email: 'ana@exemplo.pt',
      passwordHash: await hasher.hash('password-antiga'),
      role: 'user',
    });
    mailer = new FakeMailer();
    clock = new Date('2026-01-01T10:00:00.000Z');
    service = build(mailer);
  });
  afterEach(() => db.close());

  it('o código ainda vale um instante antes dos 15 minutos', async () => {
    await service.requestPasswordReset('ana');
    advance(RESET_CODE_MINUTES * 60 * 1000 - 1);
    const user = await service.resetPassword({
      login: 'ana',
      code: code(),
      newPassword: 'nova-pass',
    });
    expect(user.username).toBe('ana');
  });

  it('o código expira aos 15 minutos', async () => {
    await service.requestPasswordReset('ana');
    advance(RESET_CODE_MINUTES * 60 * 1000);
    await expect(
      service.resetPassword({ login: 'ana', code: code(), newPassword: 'nova-pass' }),
    ).rejects.toMatchObject({ code: 'RESET_CODE_INVALID' });
  });

  it('guarda o novo hash e incrementa a token_version', async () => {
    await service.requestPasswordReset('ana');
    const user = await service.resetPassword({
      login: 'ana',
      code: code(),
      newPassword: 'nova-pass',
    });
    expect(user.tokenVersion).toBe(1);
    expect(await hasher.verify('nova-pass', user.passwordHash)).toBe(true);
  });

  it('se o envio do email falhar, o pedido não falha e o erro vai para onMailError', async () => {
    const errors: unknown[] = [];
    const failing: Mailer = { send: () => Promise.reject(new Error('SMTP em baixo')) };
    const s = build(failing, (err) => errors.push(err));
    await expect(s.requestPasswordReset('ana')).resolves.toBeUndefined();
    await new Promise((resolve) => setImmediate(resolve));
    expect(errors).toHaveLength(1);
    expect((errors[0] as Error).message).toBe('SMTP em baixo');
  });
});
