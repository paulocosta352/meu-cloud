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
/** Parâmetros do scrypt leves, só para os testes do backup. */
export const LIGHT_KDF = { N: 1024, r: 8, p: 1 } as const;

export interface TestUser {
  user: User;
  token: string;
  /** Cabeçalhos prontos a usar: { authorization: 'Bearer ...' } */
  auth: { authorization: string };
}

export interface TestContext {
  app: FastifyInstance;
  container: Container;
  storageDir: string;
  /** Emails "enviados" durante o teste. */
  mailer: FakeMailer;
  /** Discos e pools "lidos" pela saúde dos discos (inventados; mudar à vontade). */
  probes: FakeHealthProbes;
  createUser(username: string, role?: Role, password?: string): Promise<TestUser>;
  close(): Promise<void>;
}

/**
 * Cria uma app isolada para um teste: pasta de armazenamento temporária e
 * base de dados em memória. Nada toca nos teus ficheiros reais.
 */
export async function createTestApp(
  overrides: Partial<AppConfig> = {},
  options: {
    backup?: Pick<BackupDeps, 'kdf' | 'makeTarget'>;
    /** Tailscale e Let's Encrypt a fingir; por defeito: Tailscale "não instalada". */
    access?: { tailscale?: Tailscale; acme?: AcmeIssuer };
    /** Limite do cofre (por defeito o de produção, 4 GB). */
    vaultMaxBytes?: number;
    /** Discos a fingir; por defeito qualquer comando falha e o servidor não é admin. */
    disks?: {
      runner?: DisksRunner;
      platform?: NodeJS.Platform;
      privileged?: () => Promise<boolean>;
      byIdDir?: string;
    };
    /** Disco de jogos a fingir; por defeito qualquer comando falha e o servidor não é admin. */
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
    healthCheckMinutes: 0, // sem verificações automáticas nos testes
    bcryptRounds: 4, // rápido nos testes; em produção é 12
    smtp: undefined,
    mailFrom: 'Meu Cloud <teste@meu-cloud.local>',
    webDir: path.join(storageDir, 'sem-interface-web'), // os testes da API não servem o site
    ffmpegPath: undefined, // sem miniaturas de vídeo nos testes
    tesseractPath: 'meu-cloud-sem-tesseract', // sem OCR nos testes
    ...overrides,
  };

  new StorageLayout(storageDir, true).initialize();
  const mailer = new FakeMailer();
  const probes = new FakeHealthProbes();
  const container = createContainer(config, {
    mailer,
    healthProbes: probes,
    // scrypt leve: com o valor de produção cada teste de backup demoraria segundos.
    backup: { kdf: LIGHT_KDF, ...options.backup },
    // Nenhum teste corre o `tailscale` verdadeiro nem fala com a Let's Encrypt.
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
    // SEGURANÇA: nenhum teste corre comandos de discos verdadeiros (lsblk, zpool, diskutil,
    // Clear-Disk...). Por defeito qualquer comando falha.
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
    // SEGURANÇA: o disco de jogos também nunca corre targetcli/zfs verdadeiros nos testes.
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

/** Mailer de teste: guarda os emails em memória em vez de os enviar. */
export class FakeMailer implements Mailer {
  readonly sent: EmailMessage[] = [];

  async send(message: EmailMessage): Promise<void> {
    this.sent.push(message);
  }
}

/** Leituras dos discos inventadas: os testes nunca leem os discos da máquina. */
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
