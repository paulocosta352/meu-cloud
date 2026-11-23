import type { AppConfig } from './config/config.ts';
import { openDatabase, type Database } from './database/database.ts';
import { PasswordHasher } from './lib/password-hasher.ts';
import { AuthService } from './modules/auth/auth.service.ts';
import { FilesService } from './modules/files/files.service.ts';
import { InvitesRepository } from './modules/invites/invites.repository.ts';
import { InvitesService } from './modules/invites/invites.service.ts';
import { UsersRepository } from './modules/users/users.repository.ts';
import { UsersService } from './modules/users/users.service.ts';
import { StorageLayout } from './storage/storage-layout.ts';

/**
 * "Contentor" de dependências: cria todas as peças da aplicação e liga-as entre si.
 * Cada classe recebe aquilo de que precisa no construtor (injeção de dependências),
 * o que torna fácil testá-las isoladamente e trocar peças no futuro.
 * É partilhado pelo servidor HTTP e pelo CLI.
 */
export interface Container {
  config: AppConfig;
  db: Database;
  layout: StorageLayout;
  hasher: PasswordHasher;
  usersRepository: UsersRepository;
  invitesRepository: InvitesRepository;
  usersService: UsersService;
  invitesService: InvitesService;
  authService: AuthService;
  filesService: FilesService;
  close(): void;
}

export function createContainer(config: AppConfig): Container {
  const layout = new StorageLayout(config.storageDir, config.requireStorageMarker);
  // Verificar o disco ANTES de abrir a BD: se o DAS não estiver montado, não queremos
  // criar uma base de dados nova e vazia na pasta de montagem.
  layout.assertAvailable();
  const db = openDatabase(config.databaseFile);
  const hasher = new PasswordHasher(config.bcryptRounds);

  const usersRepository = new UsersRepository(db);
  const invitesRepository = new InvitesRepository(db);

  return {
    config,
    db,
    layout,
    hasher,
    usersRepository,
    invitesRepository,
    usersService: new UsersService(usersRepository, hasher, layout),
    invitesService: new InvitesService(invitesRepository),
    authService: new AuthService(db, usersRepository, invitesRepository, hasher),
    filesService: new FilesService(layout),
    close: () => db.close(),
  };
}
