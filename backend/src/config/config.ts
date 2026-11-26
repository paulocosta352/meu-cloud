import path from 'node:path';

/** Configuração da aplicação, já validada e com os tipos certos. */
export interface AppConfig {
  port: number;
  host: string;
  /** Pasta raiz do armazenamento (em produção: o volume redundante do DAS). */
  storageDir: string;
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

type Env = Record<string, string | undefined>;

function required(env: Env, key: string): string {
  const value = env[key]?.trim();
  if (!value) throw new ConfigError(`Falta a variável ${key} (ver .env.example)`);
  return value;
}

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

/** Lê e valida a configuração a partir das variáveis de ambiente. */
export function loadConfig(env: Env = process.env): AppConfig {
  const storageDir = path.resolve(required(env, 'STORAGE_DIR'));

  const jwtSecret = required(env, 'JWT_SECRET');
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
  };
}
