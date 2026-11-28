import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { loadConfig, type AppConfig } from '../../src/config/config.ts';
import { SettingsFile } from '../../src/config/settings-file.ts';
import { createContainer, type Container } from '../../src/container.ts';
import { SetupService } from '../../src/modules/setup/setup.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';

export const SETUP_CODE = 'ABCD-2345';
export const JWT_SECRET = 'segredo-de-teste-com-pelo-menos-32-caracteres';

export interface SetupEnv {
  /** Pasta temporária onde tudo vive (apagada no close). */
  root: string;
  configDir: string;
  settings: SettingsFile;
  env: Record<string, string | undefined>;
  setup: SetupService;
  /** Containers abertos pelo assistente (fechados no close). */
  containers: Container[];
  /** Caminho de uma pasta que ainda não existe, dentro de [root]. */
  newDir(name?: string): string;
  close(): void;
}

/** Um SetupService real, com pastas temporárias e bcrypt rápido. */
export function createSetupEnv(options: { container?: Container; code?: string } = {}): SetupEnv {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-setup-'));
  const configDir = path.join(root, 'config');
  const settings = new SettingsFile(configDir);
  const env = { BCRYPT_ROUNDS: '4', LOG_LEVEL: 'silent', CONFIG_DIR: configDir };
  const containers: Container[] = [];
  const setup = new SetupService({
    env,
    settings,
    saved: { jwtSecret: JWT_SECRET },
    container: options.container,
    code: options.code ?? SETUP_CODE,
    createContainer: (config: AppConfig) => {
      const c = createContainer(config);
      containers.push(c);
      return c;
    },
  });
  return {
    root,
    configDir,
    settings,
    env,
    setup,
    containers,
    newDir: (name = 'cloud') => path.join(root, name),
    close() {
      for (const c of containers) {
        try {
          c.close();
        } catch {
          // já fechado
        }
      }
      fs.rmSync(root, { recursive: true, force: true });
    },
  };
}

/** Prepara uma cloud já usada (marcador + uma conta) em [dir], como numa reinstalação. */
export async function seedExistingCloud(dir: string): Promise<void> {
  new StorageLayout(dir, true).initialize();
  const config = loadConfig(
    { STORAGE_DIR: dir, BCRYPT_ROUNDS: '4', LOG_LEVEL: 'silent' },
    { jwtSecret: JWT_SECRET },
  );
  const container = createContainer(config);
  try {
    await container.usersService.create('antigo', 'password-de-teste', 'admin');
  } finally {
    container.close();
  }
}
