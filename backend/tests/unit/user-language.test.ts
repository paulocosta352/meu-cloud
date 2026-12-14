import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { runMigrations } from '../../src/database/migrations.ts';
import { UsersRepository } from '../../src/modules/users/users.repository.ts';
import { API, createTestApp, DEFAULT_PASSWORD, type TestContext } from '../helpers/test-app.ts';

describe('migração 17: língua das contas', () => {
  let db: DatabaseSync;
  beforeEach(() => {
    db = new DatabaseSync(':memory:');
    runMigrations(db);
  });
  afterEach(() => db.close());

  it('a tabela users passa a ter a coluna language', () => {
    const cols = db.prepare('PRAGMA table_info(users)').all() as {
      name: string;
      notnull: number;
    }[];
    const col = cols.find((c) => c.name === 'language');
    expect(col).toBeDefined();
    expect(col!.notnull).toBe(0);
  });

  it('contas já existentes antes da migração ficam com língua nula', () => {
    const old = new DatabaseSync(':memory:');
    runMigrations(old);
    old.exec('PRAGMA user_version = 16');
    old.exec('ALTER TABLE users DROP COLUMN legal_accepted_at');
    old.exec('ALTER TABLE users DROP COLUMN legal_version');
    old.exec('ALTER TABLE users DROP COLUMN language');
    old
      .prepare(
        "INSERT INTO users (username, password_hash, role, created_at) VALUES ('velho', 'h', 'user', '2026-01-01')",
      )
      .run();
    runMigrations(old);
    const row = old.prepare("SELECT language FROM users WHERE username = 'velho'").get() as {
      language: string | null;
    };
    expect(row.language).toBeNull();
    old.close();
  });

  it('a versão final da base de dados é pelo menos 17', () => {
    const row = db.prepare('PRAGMA user_version').get() as { user_version: number };
    expect(row.user_version).toBeGreaterThanOrEqual(17);
  });
});

describe('UsersRepository.setLanguage', () => {
  let db: DatabaseSync;
  let repo: UsersRepository;
  const add = (username: string) =>
    repo.insert({ username, email: null, passwordHash: 'h', role: 'user' });

  beforeEach(() => {
    db = new DatabaseSync(':memory:');
    runMigrations(db);
    repo = new UsersRepository(db);
  });
  afterEach(() => db.close());

  it('uma conta nova não tem língua', () => {
    expect(add('ana').language).toBeNull();
  });

  it('guarda a língua e lê-a de volta', () => {
    const ana = add('ana');
    repo.setLanguage(ana.id, 'en');
    expect(repo.findById(ana.id)!.language).toBe('en');
  });

  it('mudar a língua substitui a anterior', () => {
    const ana = add('ana');
    repo.setLanguage(ana.id, 'en');
    repo.setLanguage(ana.id, 'pt');
    expect(repo.findById(ana.id)!.language).toBe('pt');
  });

  it('só afeta a conta indicada', () => {
    const ana = add('ana');
    const rui = add('rui');
    repo.setLanguage(ana.id, 'en');
    expect(repo.findById(rui.id)!.language).toBeNull();
  });

  it('um id inexistente não lança erro nem cria nada', () => {
    expect(() => repo.setLanguage(999, 'en')).not.toThrow();
    expect(repo.list()).toHaveLength(0);
  });
});

describe('língua do utilizador nos emails', () => {
  let t: TestContext;
  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(() => t.close());

  const login = (username: string, lang?: string) =>
    t.app.inject({
      method: 'POST',
      url: `${API}/auth/login`,
      headers: lang ? { 'accept-language': lang } : {},
      payload: { username, password: DEFAULT_PASSWORD },
    });
  const langOf = (username: string) =>
    t.container.usersRepository.findByUsername(username)?.language;
  /** Deixa o envio em segundo plano terminar. */
  const flush = () => new Promise((r) => setTimeout(r, 10));

  describe('login', () => {
    it('guarda a língua do Accept-Language', async () => {
      await t.createUser('ana');
      expect((await login('ana', 'en-GB,en;q=0.9')).statusCode).toBe(200);
      expect(langOf('ana')).toBe('en');
    });

    it('sem Accept-Language guarda a língua por defeito (pt)', async () => {
      await t.createUser('ana');
      await login('ana');
      expect(langOf('ana')).toBe('pt');
    });

    it('um novo login com outra língua atualiza a guardada', async () => {
      await t.createUser('ana');
      await login('ana', 'en');
      await login('ana', 'pt-PT');
      expect(langOf('ana')).toBe('pt');
    });

    it('uma língua desconhecida cai na língua por defeito', async () => {
      await t.createUser('ana');
      await login('ana', 'de-DE,de;q=0.9');
      expect(langOf('ana')).toBe('pt');
    });

    it('um login falhado não altera a língua', async () => {
      await t.createUser('ana');
      await login('ana', 'en');
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/login`,
        headers: { 'accept-language': 'pt' },
        payload: { username: 'ana', password: 'errada-errada' },
      });
      expect(res.statusCode).toBe(401);
      expect(langOf('ana')).toBe('en');
    });
  });

  describe('requestPasswordReset', () => {
    beforeEach(async () => {
      await t.createUser('ana');
      t.container.usersService.setEmail('ana', 'ana@x.pt');
    });

    it('em inglês usa o template email.reset.* em inglês', async () => {
      await t.container.authService.requestPasswordReset('ana', 'en');
      await flush();
      const mail = t.mailer.sent[0]!;
      expect(mail.subject).toBe('Meu Cloud — code to reset your password');
      expect(mail.text).toContain('Hi ana');
      expect(mail.text).toMatch(/\b\d{6}\b/);
    });

    it('em português usa o template em português', async () => {
      await t.container.authService.requestPasswordReset('ana', 'pt');
      await flush();
      const mail = t.mailer.sent[0]!;
      expect(mail.subject).toBe('Meu Cloud — código para recuperar a password');
      expect(mail.text).toContain('Olá ana');
    });

    it('sem língua indicada usa o português', async () => {
      await t.container.authService.requestPasswordReset('ana');
      await flush();
      expect(t.mailer.sent[0]!.subject).toContain('recuperar');
    });

    it('pela rota, o Accept-Language escolhe a língua do email', async () => {
      const res = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/forgot-password`,
        headers: { 'accept-language': 'en' },
        payload: { login: 'ana' },
      });
      expect(res.statusCode).toBe(202);
      await flush();
      expect(t.mailer.sent[0]!.subject).toContain('code to reset');
    });
  });

  describe('aviso de saúde dos discos', () => {
    it('cada admin recebe na língua guardada da sua conta', async () => {
      const en = await t.createUser('admin-en', 'admin');
      const pt = await t.createUser('admin-pt', 'admin');
      const none = await t.createUser('admin-sem', 'admin');
      t.container.usersService.setEmail('admin-en', 'en@x.pt');
      t.container.usersService.setEmail('admin-pt', 'pt@x.pt');
      t.container.usersService.setEmail('admin-sem', 'sem@x.pt');
      t.container.usersRepository.setLanguage(en.user.id, 'en');
      t.container.usersRepository.setLanguage(pt.user.id, 'pt');
      expect(none.user.id).toBeGreaterThan(0);

      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await t.container.healthService.check();

      const by = (to: string) => t.mailer.sent.find((m) => m.to === to)!;
      expect(by('en@x.pt').subject).toBe('meu-cloud: disk problem');
      expect(by('en@x.pt').text).toContain('The disk health check found this:');
      expect(by('pt@x.pt').subject).toBe('meu-cloud: problema nos discos');
      expect(by('pt@x.pt').text).toContain('A verificação da saúde dos discos');
      // Sem língua guardada: português.
      expect(by('sem@x.pt').subject).toBe('meu-cloud: problema nos discos');
    });

    it('uma língua inválida guardada na base de dados cai no português', async () => {
      const a = await t.createUser('admin', 'admin');
      t.container.usersService.setEmail('admin', 'a@x.pt');
      t.container.usersRepository.setLanguage(a.user.id, 'klingon');
      t.probes.poolList = [{ name: 'tank', state: 'FAULTED', capacityPercent: 10 }];
      await t.container.healthService.check();
      expect(t.mailer.sent[0]!.subject).toBe('meu-cloud: problema nos discos');
    });
  });
});
