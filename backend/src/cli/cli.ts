/**
 * Ferramenta de administração pela linha de comandos.
 * Funciona com o servidor ligado ou desligado.
 *
 *   npm run cli -- init-storage
 *   npm run cli -- create-admin <nome>
 *   npm run cli -- invite [--admin] [--days N]
 *   npm run cli -- list-users
 *   npm run cli -- reset-password <nome>
 *   npm run cli -- set-email <nome> <email>
 *   npm run cli -- backup-list <destino.json>
 *   npm run cli -- backup-restore <destino.json> <pasta> [--snapshot ID]
 */
import { stdin, stdout } from 'node:process';
import readline from 'node:readline/promises';
import { ConfigError, loadConfig } from '../config/config.ts';
import { createContainer } from '../container.ts';
import { AppError } from '../errors/app-error.ts';
import { StorageLayout } from '../storage/storage-layout.ts';
import { listBackups, readTargetFile, restoreBackup } from './backup-restore.ts';

const USAGE = `Uso: npm run cli -- <comando>

  init-storage               Prepara a pasta de armazenamento (primeira vez)
  create-admin <nome>        Cria um administrador (pede a password)
  invite [--admin] [--days N] Gera um código de convite (por defeito: user, 7 dias)
  list-users                 Lista os utilizadores
  list-invites               Lista os convites
  reset-password <nome>      Define uma nova password (pede a password)
  set-email <nome> <email>   Define o email da conta (para recuperar a password)
  test-email <email>         Envia um email de teste (verifica a configuração SMTP)

  Servidor perdido? Restaurar o backup (pede a password do backup):
  backup-list <destino.json>                       Lista os backups do destino
  backup-restore <destino.json> <pasta> [--snapshot ID]
                             Restaura tudo para <pasta>/storage (+ <pasta>/discos)
  (destino.json: ver docs/backup.md)`;

/** Pede a password sem a mostrar no ecrã (nem guardar no histórico do terminal). */
async function askPassword(prompt: string): Promise<string> {
  if (process.env.CLI_PASSWORD) return process.env.CLI_PASSWORD; // para scripts
  const rl = readline.createInterface({ input: stdin, output: stdout, terminal: true });
  const rlInternal = rl as unknown as { _writeToOutput: (s: string) => void };
  let muted = false;
  rlInternal._writeToOutput = (s: string) => {
    stdout.write(muted ? '' : s);
  };
  const question = rl.question(prompt);
  muted = true;
  const answer = await question;
  rl.close();
  stdout.write('\n');
  return answer;
}

async function askNewPassword(): Promise<string> {
  const first = await askPassword('Password: ');
  if (process.env.CLI_PASSWORD) return first;
  const second = await askPassword('Repetir password: ');
  if (first !== second) throw new Error('As passwords não coincidem');
  return first;
}

function flagValue(args: string[], flag: string): string | undefined {
  const i = args.indexOf(flag);
  return i >= 0 ? args[i + 1] : undefined;
}

async function main(): Promise<void> {
  const [command, ...args] = process.argv.slice(2);

  // O restauro corre numa máquina nova: não precisa de configuração nem de armazenamento.
  if (command === 'backup-list' || command === 'backup-restore') {
    if (!args[0] || (command === 'backup-restore' && !args[1])) throw new Error(USAGE);
    const spec = readTargetFile(args[0]);
    const password = await askPassword('Password do backup: ');
    if (command === 'backup-list') {
      for (const id of await listBackups(spec, password)) console.log(id);
      return;
    }
    console.log('A restaurar…');
    const { snapshot, files } = await restoreBackup(
      spec,
      password,
      args[1]!,
      flagValue(args, '--snapshot'),
      (line) => console.log(line),
    );
    console.log(`Backup ${snapshot} restaurado: ${files} ficheiros e pastas em ${args[1]}`);
    console.log('Aponta STORAGE_DIR para a pasta "storage" e arranca o servidor.');
    return;
  }

  const config = loadConfig();

  // init-storage tem de correr ANTES de criar o contentor (que exige o disco preparado).
  if (command === 'init-storage') {
    const layout = new StorageLayout(config.storageDir, config.requireStorageMarker);
    layout.initialize();
    console.log(`Armazenamento preparado em ${layout.root}`);
    return;
  }

  const container = createContainer(config);
  const { usersService, invitesService } = container;

  try {
    switch (command) {
      case 'create-admin': {
        if (!args[0]) throw new Error('Indica o nome: create-admin <nome>');
        const user = await usersService.create(args[0], await askNewPassword(), 'admin');
        console.log(`Administrador criado: ${user.username} (id ${user.id})`);
        break;
      }
      case 'invite': {
        const days = Number(flagValue(args, '--days') ?? 7);
        const invite = invitesService.create(null, {
          role: args.includes('--admin') ? 'admin' : 'user',
          expiresInDays: days,
        });
        console.log(`\n  Código de convite:  ${invite.code}`);
        console.log(`  Tipo: ${invite.role}   Válido até: ${invite.expiresAt}`);
        console.log('  (Guarda-o agora: o código não volta a ser mostrado.)\n');
        break;
      }
      case 'list-users': {
        const users = usersService.list();
        if (users.length === 0) console.log('Ainda não há utilizadores.');
        console.table(users);
        break;
      }
      case 'list-invites': {
        console.table(invitesService.list());
        break;
      }
      case 'test-email': {
        if (!args[0]) throw new Error('Uso: test-email <email>');
        if (!config.smtp) {
          console.log('SMTP não configurado (SMTP_HOST vazio): o email vai só para o ecrã.');
        }
        await container.mailer.send({
          to: args[0],
          subject: 'Meu Cloud — email de teste',
          text: 'Se recebeste este email, o envio do servidor Meu Cloud está a funcionar.',
        });
        console.log(`Email de teste enviado para ${args[0]}.`);
        break;
      }
      case 'set-email': {
        if (!args[0] || !args[1]) throw new Error('Uso: set-email <nome> <email>');
        const user = usersService.setEmail(args[0], args[1]);
        console.log(`Email de ${user.username} definido: ${user.email}`);
        break;
      }
      case 'reset-password': {
        if (!args[0]) throw new Error('Indica o nome: reset-password <nome>');
        await usersService.resetPassword(args[0], await askNewPassword());
        console.log(`Password de ${args[0]} alterada. As sessões antigas foram terminadas.`);
        break;
      }
      default:
        console.log(USAGE);
        process.exitCode = command ? 1 : 0;
    }
  } finally {
    container.close();
  }
}

main().catch((err: unknown) => {
  if (err instanceof AppError && err.details) {
    console.error(`Erro: ${err.message}`, JSON.stringify(err.details));
  } else if (err instanceof Error || err instanceof ConfigError) {
    console.error(`Erro: ${err.message}`);
  } else {
    console.error(err);
  }
  process.exit(1);
});
