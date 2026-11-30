import path from 'node:path';
import type { SavedSettings } from './settings-file.ts';

/** Configuração da aplicação, já validada e com os tipos certos. */
export interface AppConfig {
  port: number;
  host: string;
  /** Pasta raiz do armazenamento (em produção: o volume redundante do DAS). */
  storageDir: string;
  /** Pasta das definições que o servidor gere sozinho (settings.json). */
  configDir: string;
  /** STORAGE_DIR veio do ambiente (.env, Docker): mudar de disco tem de ser feito lá. */
  storageFromEnv: boolean;
  /** Ficheiro SQLite, ou ':memory:' (testes). */
  databaseFile: string;
  jwtSecret: string;
  jwtExpiresIn: string;
  maxFileSizeBytes: number;
  authRateLimitPerMinute: number;
  logLevel: string;
  logFile: string | undefined;
  /** Exige o ficheiro-marcador no armazenamento (protege contra disco desmontado). */
  requireStorageMarker: boolean;
  /** Custo do bcrypt. 12 em produção; os testes usam 4 para serem rápidos. */
  bcryptRounds: number;
  /** Horas que um item fica no Lixo antes de ser apagado de vez. */
  trashRetentionHours: number;
  /** Versões guardadas de cada ficheiro (as mais recentes) e durante quantos dias. */
  versionsKeep: number;
  versionsDays: number;
  /** De quantos em quantos minutos se verifica a saúde dos discos (0 = nunca, sozinho). */
  healthCheckMinutes: number;
  /** Envio de emails. Se `host` não estiver definido, os emails são só escritos nos logs. */
  smtp: SmtpConfig | undefined;
  /** Pasta com a interface web compilada (Flutter Web). Se não existir, o site não é servido. */
  webDir: string;
  /** Remetente dos emails, ex.: "Meu Cloud <cloud@exemplo.pt>". */
  mailFrom: string;
  /**
   * Programa ffmpeg para as miniaturas de vídeos (por defeito "ffmpeg" no PATH).
   * `undefined` = sem miniaturas de vídeo (a app mostra um ícone).
   */
  ffmpegPath: string | undefined;
  /**
   * Programa tesseract para o OCR das imagens na pesquisa (por defeito "tesseract" no PATH).
   * Se não estiver instalado, as imagens encontram-se só pelo nome.
   */
  tesseractPath: string;
}

export interface SmtpConfig {
  host: string;
  port: number;
  /** true = TLS desde o início (porta 465); false = STARTTLS (porta 587). */
  secure: boolean;
  user: string | undefined;
  pass: string | undefined;
}

export class ConfigError extends Error {
  override name = 'ConfigError';
}

/** Ainda não se escolheu onde guardar os ficheiros: o servidor arranca no assistente. */
export class StorageNotConfiguredError extends ConfigError {
  override name = 'StorageNotConfiguredError';
}

/** Porta, interface e site: o que o assistente inicial precisa antes de haver armazenamento. */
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

/** Pasta das definições do servidor (CONFIG_DIR; por defeito ./config). */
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
 * Lê e valida a configuração a partir das variáveis de ambiente e, para o que não estiver lá,
 * das definições guardadas pelo servidor ([saved]: pasta do armazenamento, segredo).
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
