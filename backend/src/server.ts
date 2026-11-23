import type { FastifyServerOptions } from 'fastify';
import { buildApp } from './app.ts';
import { ConfigError, loadConfig, type AppConfig } from './config/config.ts';
import { createContainer } from './container.ts';
import { AppError } from './errors/app-error.ts';

/** Logs em JSON no terminal e, se LOG_FILE estiver definido, também num ficheiro. */
function loggerOptions(config: AppConfig): FastifyServerOptions['logger'] {
  if (!config.logFile) return { level: config.logLevel };
  return {
    level: config.logLevel,
    transport: {
      targets: [
        { target: 'pino/file', level: config.logLevel, options: { destination: 1 } },
        {
          target: 'pino/file',
          level: config.logLevel,
          options: { destination: config.logFile, mkdir: true },
        },
      ],
    },
  };
}

async function main(): Promise<void> {
  const config = loadConfig();

  let container;
  try {
    container = createContainer(config);
  } catch (err) {
    if (err instanceof AppError && err.code === 'STORAGE_UNAVAILABLE') {
      console.error(
        `\nArmazenamento indisponível em ${config.storageDir}\n` +
          'Se é a primeira vez, prepara-o com:  npm run cli -- init-storage\n' +
          'Se já estava preparado, o disco pode não estar montado (ver docs/storage.md).\n',
      );
      process.exit(1);
    }
    throw err;
  }

  const app = await buildApp(container, { logger: loggerOptions(config) });

  // Desligar com elegância (Ctrl+C ou systemd stop): termina pedidos e fecha a BD.
  for (const signal of ['SIGINT', 'SIGTERM'] as const) {
    process.once(signal, async () => {
      app.log.info(`Recebido ${signal}, a desligar...`);
      await app.close();
      container.close();
      process.exit(0);
    });
  }

  await app.listen({ port: config.port, host: config.host });
  app.log.info(`Armazenamento: ${config.storageDir}`);
  if (container.usersRepository.count() === 0) {
    app.log.warn('Ainda não há utilizadores. Cria o admin: npm run cli -- create-admin <nome>');
  }
}

main().catch((err: unknown) => {
  if (err instanceof ConfigError) console.error(`Erro de configuração: ${err.message}`);
  else console.error(err);
  process.exit(1);
});
