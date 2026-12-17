import fs from 'node:fs';
import type { FastifyServerOptions } from 'fastify';
import { buildApp } from './app.ts';
import {
  ConfigError,
  configDirOf,
  loadConfig,
  serverBasics,
  StorageNotConfiguredError,
  type AppConfig,
} from './config/config.ts';
import { SettingsFile } from './config/settings-file.ts';
import { createContainer, type Container } from './container.ts';
import { AppError } from './errors/app-error.ts';
import { SetupService } from './modules/setup/setup.service.ts';
import { writeSetupCode } from './modules/setup/setup-code-file.ts';
import { buildSetupApp } from './setup-app.ts';

/** JSON logs to the terminal and, if LOG_FILE is set, to a file as well. */
function loggerOptions(level: string, logFile?: string): FastifyServerOptions['logger'] {
  if (!logFile) return { level };
  return {
    level,
    transport: {
      targets: [
        { target: 'pino/file', level, options: { destination: 1 } },
        { target: 'pino/file', level, options: { destination: logFile, mkdir: true } },
      ],
    },
  };
}

/** Opens the storage; if the disk isn't there, explains and exits. */
function openContainer(config: AppConfig): Container {
  try {
    return createContainer(config);
  } catch (err) {
    if (err instanceof AppError && err.code === 'STORAGE_UNAVAILABLE') {
      console.error(
        `\nArmazenamento indisponível em ${config.storageDir}\n` +
          'O disco pode não estar ligado ou montado (ver docs/storage.md).\n' +
          'Liga-o e arranca o servidor outra vez.\n',
      );
      process.exit(1);
    }
    throw err;
  }
}

/** Shows the setup code prominently in the server window. */
function printSetupCode(code: string, port: number): void {
  const lines = [
    'MEU CLOUD — CONFIGURAÇÃO INICIAL',
    '',
    `Abre no browser:  http://<este-computador>:${port}`,
    `Código:           ${code}`,
  ];
  const width = Math.max(...lines.map((l) => l.length)) + 4;
  const bar = '═'.repeat(width);
  console.log(`\n╔${bar}╗`);
  for (const l of lines) console.log(`║  ${l.padEnd(width - 2)}║`);
  console.log(`╚${bar}╝\n`);
}

/**
 * Setup wizard: runs until storage is chosen and the administrator is created.
 * Returns the container ready for the full app.
 */
async function runSetup(
  env: NodeJS.ProcessEnv,
  settings: SettingsFile,
  jwtSecret: string,
  container: Container | undefined,
): Promise<Container> {
  const basics = serverBasics(env);
  const setup = new SetupService({
    env,
    settings,
    saved: { jwtSecret },
    container,
    createContainer: openContainer,
  });
  let finish!: () => void;
  const finished = new Promise<void>((resolve) => (finish = resolve));
  const app = await buildSetupApp(setup, {
    jwtSecret,
    webDir: basics.webDir,
    onDone: () => finish(),
    logger: loggerOptions(basics.logLevel),
  });
  await app.listen({ port: basics.port, host: basics.host });
  printSetupCode(setup.code, basics.port);
  // Installed as a service there's no window: the code is also written to a file only the
  // administrator can read (the installer shows it), deleted when the wizard ends.
  const codeFile = writeSetupCode(settings.dir, setup.code, basics.port);
  await finished;
  fs.rmSync(codeFile, { force: true });
  await app.close();
  return setup.container!;
}

async function main(): Promise<void> {
  const env = process.env;
  const settings = new SettingsFile(configDirOf(env));
  // Without JWT_SECRET in the environment, the server generates one and stores it (no .env needed).
  const jwtSecret = env.JWT_SECRET?.trim() || settings.ensureJwtSecret();

  let container: Container | undefined;
  try {
    container = openContainer(loadConfig(env, { ...settings.read(), jwtSecret }));
  } catch (err) {
    if (!(err instanceof StorageNotConfiguredError)) throw err;
  }
  // First run (no disk chosen or no administrator): the wizard in the browser.
  if (!container || container.usersRepository.count() === 0) {
    container = await runSetup(env, settings, jwtSecret, container);
  }
  let running = await startApp(container);

  // After a disk switch: close everything and reopen from the new disk, without
  // stopping the process (the app only notices a brief pause).
  const reopen = async (): Promise<void> => {
    await running.app.close();
    running.container.close();
    const next = openContainer(loadConfig(env, { ...settings.read(), jwtSecret }));
    running = await startApp(next);
    next.migrationService.onSwitch = reopen;
  };
  container.migrationService.onSwitch = reopen;

  // Graceful shutdown (Ctrl+C or systemd stop): finishes requests and closes the DB.
  for (const signal of ['SIGINT', 'SIGTERM'] as const) {
    process.once(signal, async () => {
      running.app.log.info(`Recebido ${signal}, a desligar...`);
      await running.app.close();
      running.container.close();
      process.exit(0);
    });
  }
}

/** Builds the full app and starts listening. */
async function startApp(container: Container) {
  const { config } = container;
  const app = await buildApp(container, { logger: loggerOptions(config.logLevel, config.logFile) });
  await app.listen({ port: config.port, host: config.host });
  app.log.info(`Armazenamento: ${config.storageDir}`);
  // HTTPS (Tailscale / public domain), if the admin enabled it on the "Access" screen.
  await container.accessService.start((req, res) => app.routing(req, res));
  return { app, container };
}

main().catch((err: unknown) => {
  if (err instanceof ConfigError) console.error(`Erro de configuração: ${err.message}`);
  else console.error(err);
  process.exit(1);
});
