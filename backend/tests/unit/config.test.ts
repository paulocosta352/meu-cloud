import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { ConfigError, loadConfig } from '../../src/config/config.ts';

const minimal = {
  STORAGE_DIR: './storage',
  JWT_SECRET: 'x'.repeat(32),
};

describe('loadConfig', () => {
  it('aplica valores por defeito', () => {
    const config = loadConfig(minimal);
    expect(config.port).toBe(3000);
    expect(config.host).toBe('0.0.0.0');
    expect(config.storageDir).toBe(path.resolve('./storage'));
    expect(config.databaseFile).toBe(path.resolve('./storage/system/meu-cloud.db'));
    expect(config.maxFileSizeBytes).toBe(10240 * 1024 * 1024);
    expect(config.requireStorageMarker).toBe(true);
    expect(config.bcryptRounds).toBe(12);
    expect(config.logFile).toBeUndefined();
  });

  it('lê os valores definidos', () => {
    const config = loadConfig({
      ...minimal,
      PORT: '8080',
      MAX_FILE_SIZE_MB: '2',
      REQUIRE_STORAGE_MARKER: 'false',
      DATABASE_FILE: './outra.db',
    });
    expect(config.port).toBe(8080);
    expect(config.maxFileSizeBytes).toBe(2 * 1024 * 1024);
    expect(config.requireStorageMarker).toBe(false);
    expect(config.databaseFile).toBe(path.resolve('./outra.db'));
  });

  describe('TRASH_RETENTION_HOURS', () => {
    it('por defeito o Lixo guarda 2 horas', () => {
      expect(loadConfig(minimal).trashRetentionHours).toBe(2);
    });

    it('lê o valor definido', () => {
      expect(loadConfig({ ...minimal, TRASH_RETENTION_HOURS: '720' }).trashRetentionHours).toBe(
        720,
      );
    });

    it('valor vazio usa o defeito', () => {
      expect(loadConfig({ ...minimal, TRASH_RETENTION_HOURS: ' ' }).trashRetentionHours).toBe(2);
    });

    it.each(['0', '-3', '1.5', 'muito'])('"%s" é recusado', (value) => {
      expect(() => loadConfig({ ...minimal, TRASH_RETENTION_HOURS: value })).toThrow(ConfigError);
    });
  });

  describe('HEALTH_CHECK_MINUTES', () => {
    it('por defeito verifica de 15 em 15 minutos', () => {
      expect(loadConfig(minimal).healthCheckMinutes).toBe(15);
    });

    it('lê o valor definido', () => {
      expect(loadConfig({ ...minimal, HEALTH_CHECK_MINUTES: '5' }).healthCheckMinutes).toBe(5);
    });

    it('0 é válido (desliga a verificação automática)', () => {
      expect(loadConfig({ ...minimal, HEALTH_CHECK_MINUTES: '0' }).healthCheckMinutes).toBe(0);
    });

    it('valor vazio usa o defeito', () => {
      expect(loadConfig({ ...minimal, HEALTH_CHECK_MINUTES: ' ' }).healthCheckMinutes).toBe(15);
    });

    it.each(['-1', '1.5', 'muitas'])('"%s" é recusado', (value) => {
      expect(() => loadConfig({ ...minimal, HEALTH_CHECK_MINUTES: value })).toThrow(
        /HEALTH_CHECK_MINUTES/,
      );
    });
  });

  describe('VERSIONS_KEEP e VERSIONS_DAYS', () => {
    it('os defeitos são 10 versões durante 30 dias', () => {
      const config = loadConfig(minimal);
      expect(config.versionsKeep).toBe(10);
      expect(config.versionsDays).toBe(30);
    });

    it('lê os valores definidos', () => {
      const config = loadConfig({ ...minimal, VERSIONS_KEEP: '3', VERSIONS_DAYS: '90' });
      expect(config.versionsKeep).toBe(3);
      expect(config.versionsDays).toBe(90);
    });

    it('VERSIONS_KEEP=0 é válido (desliga as versões)', () => {
      expect(loadConfig({ ...minimal, VERSIONS_KEEP: '0' }).versionsKeep).toBe(0);
    });

    it('valores vazios usam os defeitos', () => {
      const config = loadConfig({ ...minimal, VERSIONS_KEEP: ' ', VERSIONS_DAYS: ' ' });
      expect(config.versionsKeep).toBe(10);
      expect(config.versionsDays).toBe(30);
    });

    it.each(['-1', '1.5', 'muitas'])('VERSIONS_KEEP "%s" é recusado', (value) => {
      expect(() => loadConfig({ ...minimal, VERSIONS_KEEP: value })).toThrow(ConfigError);
    });

    it.each(['0', '-3', '1.5', 'muitos'])('VERSIONS_DAYS "%s" é recusado', (value) => {
      expect(() => loadConfig({ ...minimal, VERSIONS_DAYS: value })).toThrow(ConfigError);
    });
  });

  it('webDir por defeito aponta para ../frontend/build/web', () => {
    expect(loadConfig(minimal).webDir).toBe(path.resolve('../frontend/build/web'));
  });

  it('WEB_DIR define a pasta da interface web (espaços à volta ignorados)', () => {
    expect(loadConfig({ ...minimal, WEB_DIR: '  ./site  ' }).webDir).toBe(path.resolve('./site'));
  });

  it('WEB_DIR só com espaços usa o valor por defeito', () => {
    expect(loadConfig({ ...minimal, WEB_DIR: '   ' }).webDir).toBe(
      path.resolve('../frontend/build/web'),
    );
  });

  it('sem SMTP_HOST não há SMTP e usa o remetente por defeito', () => {
    const config = loadConfig(minimal);
    expect(config.smtp).toBeUndefined();
    expect(config.mailFrom).toBe('Meu Cloud <no-reply@meu-cloud.local>');
  });

  it('com SMTP_HOST aplica a porta 587 e STARTTLS por defeito', () => {
    const config = loadConfig({ ...minimal, SMTP_HOST: ' smtp.exemplo.pt ' });
    expect(config.smtp).toEqual({
      host: 'smtp.exemplo.pt',
      port: 587,
      secure: false,
      user: undefined,
      pass: undefined,
    });
  });

  it('lê as definições SMTP e o remetente', () => {
    const config = loadConfig({
      ...minimal,
      SMTP_HOST: 'smtp.exemplo.pt',
      SMTP_PORT: '465',
      SMTP_SECURE: 'true',
      SMTP_USER: 'cloud',
      SMTP_PASS: 'segredo',
      MAIL_FROM: 'Cloud <cloud@exemplo.pt>',
    });
    expect(config.smtp).toEqual({
      host: 'smtp.exemplo.pt',
      port: 465,
      secure: true,
      user: 'cloud',
      pass: 'segredo',
    });
    expect(config.mailFrom).toBe('Cloud <cloud@exemplo.pt>');
  });

  it('SMTP_HOST só com espaços é o mesmo que não definido', () => {
    expect(loadConfig({ ...minimal, SMTP_HOST: '   ' }).smtp).toBeUndefined();
  });

  it.each([
    [{ JWT_SECRET: 'x'.repeat(32) }, /STORAGE_DIR/],
    [{ STORAGE_DIR: './s' }, /JWT_SECRET/],
    [{ ...minimal, JWT_SECRET: 'curto' }, /32 caracteres/],
    [{ ...minimal, PORT: 'abc' }, /PORT/],
    [{ ...minimal, REQUIRE_STORAGE_MARKER: 'talvez' }, /REQUIRE_STORAGE_MARKER/],
    [{ ...minimal, LOG_LEVEL: 'verbose' }, /LOG_LEVEL/],
    [{ ...minimal, SMTP_HOST: 'smtp.x', SMTP_PORT: 'abc' }, /SMTP_PORT/],
    [{ ...minimal, SMTP_HOST: 'smtp.x', SMTP_SECURE: 'talvez' }, /SMTP_SECURE/],
  ])('rejeita configuração inválida (%#)', (env, message) => {
    expect(() => loadConfig(env)).toThrow(ConfigError);
    expect(() => loadConfig(env)).toThrow(message);
  });
});
