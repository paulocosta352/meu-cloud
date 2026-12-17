import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../../src/app.ts';
import type { AppConfig } from '../../src/config/config.ts';
import { createContainer, type Container } from '../../src/container.ts';
import { issueToken } from '../../src/http/auth-guards.ts';
import { Tailscale, type AcmeIssuer } from '../../src/modules/access/access.certs.ts';
import type { BackupDeps } from '../../src/modules/backup/backup.service.ts';
import type { EmailMessage, Mailer } from '../../src/lib/mailer.ts';
import type {
  DiskHealth,
  DiskSource,
  HealthProbes,
  PoolHealth,
} from '../../src/modules/health/health.probes.ts';
import type { Role, User } from '../../src/modules/users/users.types.ts';
import type { Runner as DisksRunner } from '../../src/modules/disks/disks.inventory.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';

export const API = '/api/v1';
export const DEFAULT_PASSWORD = 'password-de-teste';
/** Lightweight scrypt parameters, for backup tests only. */
export const LIGHT_KDF = { N: 1024, r: 8, p: 1 } as const;

export interface TestUser {
  user: User;
  token: string;
  /** Ready-to-use headers: { authorization: 'Bearer ...' } */
  auth: { authorization: string };
}

export interface TestContext {
  app: FastifyInstance;
  container: Container;
  storageDir: string;
  /** Emails "sent" during the test. */
  mailer: FakeMailer;
  /** Disks and pools "read" by disk health (made up; change freely). */
  probes: FakeHealthProbes;
  createUser(username: string, role?: Role, password?: string): Promise<TestUser>;
  close(): Promise<void>;
}

/**
 * Creates an isolated app for a test: temporary storage folder and
 * in-memory database. Nothing touches your real files.
 */
export async function createTestApp(
  overrides: Partial<AppConfig> = {},
  options: {
    backup?: Pick<BackupDeps, 'kdf' | 'makeTarget'>;
    /** Fake Tailscale and Let's Encrypt; default: Tailscale "not installed". */
    access?: { tailscale?: Tailscale; acme?: AcmeIssuer };
    /** Vault limit (defaults to the production value, 4 GB). */
    vaultMaxBytes?: number;
    /** Fake disks; by default every command fails and the server is not admin. */
    disks?: {
      runner?: DisksRunner;
      platform?: NodeJS.Platform;
      privileged?: () => Promise<boolean>;
      byIdDir?: string;
    };
    /** Fake game disk; by default every command fails and the server is not admin. */
    gameDisk?: {
      runner?: DisksRunner;
      platform?: NodeJS.Platform;
      privileged?: () => Promise<boolean>;
      saveConfigFile?: string;
      configfs?: string;
    };
  } = {},
): Promise<TestContext> {
  const storageDir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-test-'));
  const config: AppConfig = {
    port: 0,
    host: '127.0.0.1',
    storageDir,
    storageFromEnv: false,
    configDir: path.join(storageDir, '..', `${path.basename(storageDir)}-config`),
    databaseFile: ':memory:',
    jwtSecret: 'segredo-de-teste-com-pelo-menos-32-caracteres',
    jwtExpiresIn: '1h',
    maxFileSizeBytes: 5 * 1024 * 1024,
    authRateLimitPerMinute: 1000,
    logLevel: 'silent',
    logFile: undefined,
    requireStorageMarker: true,
    trashRetentionHours: 2,
    versionsKeep: 10,
    versionsDays: 30,
    healthCheckMinutes: 0, // no automatic checks in tests
    bcryptRounds: 4, // fast in tests; 12 in production
    smtp: undefined,
    mailFrom: 'Meu Cloud <teste@meu-cloud.local>',
    webDir: path.join(storageDir, 'sem-interface-web'), // API tests don't serve the website
    ffmpegPath: undefined, // no video thumbnails in tests
    tesseractPath: 'meu-cloud-sem-tesseract', // no OCR in tests
    ...overrides,
  };

  new StorageLayout(storageDir, true).initialize();
  const mailer = new FakeMailer();
  const probes = new FakeHealthProbes();
  const container = createContainer(config, {
    mailer,
    healthProbes: probes,
    // Lightweight scrypt: with production values each backup test would take seconds.
    backup: { kdf: LIGHT_KDF, ...options.backup },
    // No test runs the real `tailscale` or talks to Let's Encrypt.
    access: {
      tailscale: new Tailscale(async () => {
        throw Object.assign(new Error('tailscale: não existe nos testes'), { code: 'ENOENT' });
      }),
      acme: {
        issue: async () => {
          throw new Error("A Let's Encrypt não existe nos testes");
        },
      },
      ...options.access,
    },
    vaultMaxBytes: options.vaultMaxBytes,
    // SAFETY: no test runs real disk commands (lsblk, zpool, diskutil,
    // Clear-Disk...). By default every command fails.
    disks: {
      runner: async (cmd) => {
        throw Object.assign(new Error(`${cmd}: comandos de discos não correm nos testes`), {
          code: 'ENOENT',
        });
      },
      privileged: async () => false,
      byIdDir: path.join(storageDir, 'sem-by-id'),
      ...options.disks,
    },
    // SAFETY: the game disk never runs real targetcli/zfs in tests either.
    gameDisk: {
      runner: async (cmd) => {
        throw Object.assign(new Error(`${cmd}: não corre nos testes`), { code: 'ENOENT' });
      },
      privileged: async () => false,
      saveConfigFile: path.join(storageDir, 'sem-saveconfig.json'),
      configfs: path.join(storageDir, 'sem-configfs'),
      ...options.gameDisk,
    },
  });
  const app = await buildApp(container);

  return {
    app,
    container,
    storageDir,
    mailer,
    probes,
    async createUser(username, role = 'user', password = DEFAULT_PASSWORD) {
      const user = await container.usersService.create(username, password, role);
      const token = issueToken(app, user);
      return { user, token, auth: { authorization: `Bearer ${token}` } };
    },
    async close() {
      await app.close();
      container.close();
      fs.rmSync(storageDir, { recursive: true, force: true });
    },
  };
}

/** Test mailer: keeps emails in memory instead of sending them. */
export class FakeMailer implements Mailer {
  readonly sent: EmailMessage[] = [];

  async send(message: EmailMessage): Promise<void> {
    this.sent.push(message);
  }
}

/** Made-up disk readings: tests never read the machine's disks. */
export class FakeHealthProbes implements HealthProbes {
  source: DiskSource = null;
  diskList: DiskHealth[] = [];
  poolList: PoolHealth[] = [];

  async disks(): Promise<{ source: DiskSource; disks: DiskHealth[] }> {
    return { source: this.source, disks: this.diskList.map((d) => ({ ...d })) };
  }

  async pools(): Promise<PoolHealth[]> {
    return this.poolList.map((p) => ({ ...p }));
  }
}
