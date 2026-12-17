import path from 'node:path';
import type { SavedSettings } from './settings-file.ts';

/** Application configuration, already validated and correctly typed. */
export interface AppConfig {
  port: number;
  host: string;
  /** Storage root folder (in production: the DAS redundant volume). */
  storageDir: string;
  /** Folder for the settings the server manages itself (settings.json). */
  configDir: string;
  /** STORAGE_DIR came from the environment (.env, Docker): disk switches must be done there. */
  storageFromEnv: boolean;
  /** SQLite file, or ':memory:' (tests). */
  databaseFile: string;
  jwtSecret: string;
  jwtExpiresIn: string;
  maxFileSizeBytes: number;
  authRateLimitPerMinute: number;
  logLevel: string;
  logFile: string | undefined;
  /** Require the marker file in storage (guards against an unmounted disk). */
  requireStorageMarker: boolean;
  /** bcrypt cost. 12 in production; tests use 4 for speed. */
  bcryptRounds: number;
  /** Hours an item stays in the Trash before being permanently deleted. */
  trashRetentionHours: number;
  /** Versions kept per file (the most recent ones) and for how many days. */
  versionsKeep: number;
  versionsDays: number;
  /** Disk health check interval in minutes (0 = never automatically). */
  healthCheckMinutes: number;
  /** Email delivery. If `host` is not set, emails are only written to the logs. */
  smtp: SmtpConfig | undefined;
  /** Folder with the compiled web UI (Flutter Web). If missing, the site is not served. */
  webDir: string;
  /** Email sender, e.g. "Meu Cloud <cloud@exemplo.pt>". */
  mailFrom: string;
  /**
   * ffmpeg binary for video thumbnails (defaults to "ffmpeg" on the PATH).
   * `undefined` = no video thumbnails (the app shows an icon).
   */
  ffmpegPath: string | undefined;
  /**
   * tesseract binary for image OCR in search (defaults to "tesseract" on the PATH).
   * If not installed, images are only found by name.
   */
  tesseractPath: string;
}

export interface SmtpConfig {
  host: string;
  port: number;
  /** true = TLS from the start (port 465); false = STARTTLS (port 587). */
  secure: boolean;
  user: string | undefined;
  pass: string | undefined;
}

export class ConfigError extends Error {
  override name = 'ConfigError';
}

/** Storage location not chosen yet: the server starts in the setup wizard. */
export class StorageNotConfiguredError extends ConfigError {
  override name = 'StorageNotConfiguredError';
}

/** Port, interface and site: what the setup wizard needs before storage exists. */
export function serverBasics(env: Env = process.env): {
  port: number;
  host: string;
  webDir: string;
  logLevel: string;
} {
  return {
    port: integer(env, 'PORT', 3000, 1),
    host: env.HOST?.trim() || '0.0.0.0',
    webDir: path.resolve(env.WEB_DIR?.trim() || '../frontend/build/web'),
    logLevel: env.LOG_LEVEL?.trim() || 'info',
  };
}

/** Server settings folder (CONFIG_DIR; defaults to ./config). */
export function configDirOf(env: Env = process.env): string {
  return path.resolve(env.CONFIG_DIR?.trim() || 'config');
}

type Env = Record<string, string | undefined>;

function integer(env: Env, key: string, fallback: number, min = 0): number {
  const raw = env[key]?.trim();
  if (!raw) return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < min) {
    throw new ConfigError(`${key} tem de ser um número inteiro >= ${min} (recebido: "${raw}")`);
  }
  return value;
}

function boolean(env: Env, key: string, fallback: boolean): boolean {
  const raw = env[key]?.trim().toLowerCase();
  if (!raw) return fallback;
  if (['true', '1', 'yes'].includes(raw)) return true;
  if (['false', '0', 'no'].includes(raw)) return false;
  throw new ConfigError(`${key} tem de ser true ou false (recebido: "${raw}")`);
}

const LOG_LEVELS = ['fatal', 'error', 'warn', 'info', 'debug', 'trace', 'silent'];

/**
 * Reads and validates the configuration from environment variables and, for anything missing,
 * from the settings saved by the server ([saved]: storage folder, secret).
 */
export function loadConfig(env: Env = process.env, saved: SavedSettings = {}): AppConfig {
  const storageRaw = env.STORAGE_DIR?.trim() || saved.storageDir;
  if (!storageRaw) {
    throw new StorageNotConfiguredError(
      'Falta escolher o armazenamento (assistente inicial ou STORAGE_DIR)',
    );
  }
  const storageDir = path.resolve(storageRaw);

  const jwtSecret = env.JWT_SECRET?.trim() || saved.jwtSecret;
  if (!jwtSecret) throw new ConfigError('Falta a variável JWT_SECRET (ver .env.example)');
  if (jwtSecret.length < 32)
    throw new ConfigError('JWT_SECRET tem de ter pelo menos 32 caracteres');

  const logLevel = env.LOG_LEVEL?.trim() || 'info';
  if (!LOG_LEVELS.includes(logLevel)) {
    throw new ConfigError(`LOG_LEVEL inválido: ${logLevel} (${LOG_LEVELS.join(', ')})`);
  }

  return {
    port: integer(env, 'PORT', 3000, 1),
    host: env.HOST?.trim() || '0.0.0.0',
    storageDir,
    configDir: configDirOf(env),
    storageFromEnv: Boolean(env.STORAGE_DIR?.trim()),
    databaseFile: env.DATABASE_FILE?.trim()
      ? path.resolve(env.DATABASE_FILE.trim())
      : path.join(storageDir, 'system', 'meu-cloud.db'),
    jwtSecret,
    jwtExpiresIn: env.JWT_EXPIRES_IN?.trim() || '30d',
    maxFileSizeBytes: integer(env, 'MAX_FILE_SIZE_MB', 10240, 1) * 1024 * 1024,
    authRateLimitPerMinute: integer(env, 'AUTH_RATE_LIMIT_PER_MINUTE', 5, 1),
    logLevel,
    logFile: env.LOG_FILE?.trim() ? path.resolve(env.LOG_FILE.trim()) : undefined,
    requireStorageMarker: boolean(env, 'REQUIRE_STORAGE_MARKER', true),
    webDir: path.resolve(env.WEB_DIR?.trim() || '../frontend/build/web'),
    bcryptRounds: integer(env, 'BCRYPT_ROUNDS', 12, 4),
    trashRetentionHours: integer(env, 'TRASH_RETENTION_HOURS', 2, 1),
    versionsKeep: integer(env, 'VERSIONS_KEEP', 10, 0),
    versionsDays: integer(env, 'VERSIONS_DAYS', 30, 1),
    healthCheckMinutes: integer(env, 'HEALTH_CHECK_MINUTES', 15, 0),
    smtp: env.SMTP_HOST?.trim()
      ? {
          host: env.SMTP_HOST.trim(),
          port: integer(env, 'SMTP_PORT', 587, 1),
          secure: boolean(env, 'SMTP_SECURE', false),
          user: env.SMTP_USER?.trim() || undefined,
          pass: env.SMTP_PASS || undefined,
        }
      : undefined,
    mailFrom: env.MAIL_FROM?.trim() || 'Meu Cloud <no-reply@meu-cloud.local>',
    ffmpegPath: env.FFMPEG_PATH?.trim() || 'ffmpeg',
    tesseractPath: env.TESSERACT_PATH?.trim() || 'tesseract',
  };
}
