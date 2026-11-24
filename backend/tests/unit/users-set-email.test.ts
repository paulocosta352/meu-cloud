import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { createTestApp, type TestContext } from '../helpers/test-app.ts';

describe('UsersService.setEmail', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
    await t.createUser('ana');
    await t.createUser('rui');
  });
  afterEach(() => t.close());

  it('define o email normalizado (nome sem distinguir maiúsculas)', () => {
    const user = t.container.usersService.setEmail('ANA', ' Ana@Exemplo.PT ');
    expect(user.email).toBe('ana@exemplo.pt');
    expect(t.container.usersRepository.findByEmail('ana@exemplo.pt')?.username).toBe('ana');
  });

  it('utilizador inexistente dá USER_NOT_FOUND', () => {
    expect(() => t.container.usersService.setEmail('ninguem', 'a@exemplo.pt')).toThrow(
      expect.objectContaining({ code: 'USER_NOT_FOUND' }),
    );
  });

  it('email inválido dá VALIDATION_ERROR', () => {
    expect(() => t.container.usersService.setEmail('ana', 'invalido')).toThrow(
      expect.objectContaining({ code: 'VALIDATION_ERROR' }),
    );
  });

  it('email de outra conta dá EMAIL_TAKEN', () => {
    t.container.usersService.setEmail('ana', 'ana@exemplo.pt');
    expect(() => t.container.usersService.setEmail('rui', 'ANA@exemplo.pt')).toThrow(
      expect.objectContaining({ code: 'EMAIL_TAKEN' }),
    );
  });

  it('voltar a definir o próprio email é permitido', () => {
    t.container.usersService.setEmail('ana', 'ana@exemplo.pt');
    expect(t.container.usersService.setEmail('ana', 'ana@exemplo.pt').email).toBe('ana@exemplo.pt');
  });
});
