import { GameDiskService } from './modules/gamedisk/gamedisk.service.ts';
import { DisksService } from './modules/disks/disks.service.ts';
import type { Runner as DisksRunner } from './modules/disks/disks.inventory.ts';
import { AccessService } from './modules/access/access.service.ts';
import {
  DEFAULT_DOWNLOAD_DIR,
  UpdatesService,
  type UpdatesServiceOptions,
} from './modules/updates/updates.service.ts';
import { BackupService, type BackupDeps } from './modules/backup/backup.service.ts';
import { HealthService } from './modules/health/health.service.ts';
import { systemProbes, type HealthProbes } from './modules/health/health.probes.ts';
import { NetworkMonitor } from './modules/network/network.service.ts';
import { VAULT_MAX_BLOB_BYTES, VaultService } from './modules/vault/vault.service.ts';
import { ContentSearchService } from './modules/content/content.service.ts';
import { TesseractOcr } from './modules/content/ocr.ts';
import { PhotosService } from './modules/photos/photos.service.ts';
import { FileRequestsService } from './modules/requests/requests.service.ts';
import { VersionsService } from './modules/versions/versions.service.ts';
import { AnalysisService } from './modules/analysis/analysis.service.ts';
import { ExternalFoldersService } from './modules/external/external.service.ts';
import { SettingsFile } from './config/settings-file.ts';
import { MigrationService } from './modules/storage/migration.service.ts';
import type { AppConfig } from './config/config.ts';
import { openDatabase, type Database } from './database/database.ts';
import { LogMailer, SmtpMailer, type Mailer } from './lib/mailer.ts';
import { PasswordHasher } from './lib/password-hasher.ts';
import { AuthService } from './modules/auth/auth.service.ts';
import { PasswordResetsRepository } from './modules/auth/password-resets.repository.ts';
import { FilesService } from './modules/files/files.service.ts';
import { ThumbnailService } from './modules/files/thumbnail.service.ts';
import { InvitesRepository } from './modules/invites/invites.repository.ts';
import { InvitesService } from './modules/invites/invites.service.ts';
import { LinksRepository } from './modules/links/links.repository.ts';
import { LinksService } from './modules/links/links.service.ts';
import { SharesRepository } from './modules/shares/shares.repository.ts';
import { SharesService } from './modules/shares/shares.service.ts';
import { FavoritesService } from './modules/favorites/favorites.service.ts';
import { QuotaService } from './modules/storage/quota.service.ts';
import { SettingsRepository } from './modules/storage/settings.repository.ts';
import { TrashRepository } from './modules/trash/trash.repository.ts';
import { UploadsRepository } from './modules/uploads/uploads.repository.ts';
import { UploadsService } from './modules/uploads/uploads.service.ts';
import { TrashService } from './modules/trash/trash.service.ts';
import { UsersRepository } from './modules/users/users.repository.ts';
import { UsersService } from './modules/users/users.service.ts';
import path from 'node:path';
import { StorageLayout } from './storage/storage-layout.ts';
import { UsageTracker } from './storage/usage-tracker.ts';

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
  mailer: Mailer;
  usersRepository: UsersRepository;
  invitesRepository: InvitesRepository;
  usersService: UsersService;
  invitesService: InvitesService;
  authService: AuthService;
  filesService: FilesService;
  usageTracker: UsageTracker;
  quotaService: QuotaService;
  trashService: TrashService;
  thumbnailService: ThumbnailService;
  uploadsService: UploadsService;
  linksService: LinksService;
  sharesService: SharesService;
  favoritesService: FavoritesService;
  migrationService: MigrationService;
  externalFoldersService: ExternalFoldersService;
  analysisService: AnalysisService;
  versionsService: VersionsService;
  fileRequestsService: FileRequestsService;
  photosService: PhotosService;
  contentSearchService: ContentSearchService;
  vaultService: VaultService;
  networkMonitor: NetworkMonitor;
  healthService: HealthService;
  backupService: BackupService;
  accessService: AccessService;
  disksService: DisksService;
  gameDiskService: GameDiskService;
  updatesService: UpdatesService;
  close(): void;
}

export function createContainer(
  config: AppConfig,
  overrides: {
    mailer?: Mailer;
    healthProbes?: HealthProbes;
    /** Testes: limite pequeno do cofre (para testar o "grande demais" sem 4 GB). */
    vaultMaxBytes?: number;
    /** Testes: discos a fingir (NUNCA correr comandos de discos a sério nos testes). */
    disks?: {
      runner?: DisksRunner;
      platform?: NodeJS.Platform;
      privileged?: () => Promise<boolean>;
      byIdDir?: string;
    };
    /** Testes: disco de jogos a fingir (NUNCA correr targetcli/zfs a sério nos testes). */
    gameDisk?: {
      runner?: DisksRunner;
      platform?: NodeJS.Platform;
      privileged?: () => Promise<boolean>;
      saveConfigFile?: string;
      configfs?: string;
    };
    /** Testes: Tailscale e Let's Encrypt a fingir. */
    access?: Pick<ConstructorParameters<typeof AccessService>[0], 'tailscale' | 'acme'>;
    /** Testes: scrypt mais leve e destinos inventados. */
    backup?: Pick<BackupDeps, 'kdf' | 'makeTarget'>;
    /** Testes: manifesto, rede e instalador a fingir (NUNCA instalar a sério nos testes). */
    updates?: Partial<Omit<UpdatesServiceOptions, 'settings'>>;
  } = {},
): Container {
  const layout = new StorageLayout(config.storageDir, config.requireStorageMarker);
  // Verificar o disco ANTES de abrir a BD: se o DAS não estiver montado, não queremos
  // criar uma base de dados nova e vazia na pasta de montagem.
  layout.assertAvailable();
  const db = openDatabase(config.databaseFile);
  const hasher = new PasswordHasher(config.bcryptRounds);

  const usersRepository = new UsersRepository(db);
  const invitesRepository = new InvitesRepository(db);
  const usageTracker = new UsageTracker(layout);
  const externals = new ExternalFoldersService(db, layout);
  const versions = new VersionsService(db, layout, {
    keep: config.versionsKeep,
    days: config.versionsDays,
  });
  const filesService = new FilesService(layout, usageTracker);
  const quotaService = new QuotaService(usersRepository, new SettingsRepository(db), usageTracker);
  // Sem SMTP configurado, os emails vão para os logs (útil em desenvolvimento).
  const mailer =
    overrides.mailer ??
    (config.smtp ? new SmtpMailer(config.smtp, config.mailFrom) : new LogMailer());

  const migrationService = new MigrationService({
    layout,
    db,
    databaseFile: config.databaseFile,
    settings: new SettingsFile(config.configDir),
    storageFixedByEnv: config.storageFromEnv,
  });
  const backupService = new BackupService({
    db,
    layout,
    externals,
    databaseFile: config.databaseFile,
    serverSecret: config.jwtSecret,
    onRestored: () => usageTracker.invalidate(),
    // A mudar de disco, os backups automáticos esperam.
    paused: () => migrationService.readOnly,
    ...overrides.backup,
  });

  return {
    config,
    db,
    layout,
    hasher,
    mailer,
    usersRepository,
    invitesRepository,
    usersService: new UsersService(usersRepository, hasher, layout),
    invitesService: new InvitesService(invitesRepository),
    authService: new AuthService({
      db,
      users: usersRepository,
      invites: invitesRepository,
      resets: new PasswordResetsRepository(db),
      hasher,
      mailer,
    }),
    filesService,
    usageTracker,
    thumbnailService: new ThumbnailService(
      path.join(layout.systemDir, 'thumbnails'),
      config.ffmpegPath,
    ),
    trashService: new TrashService(
      layout,
      new TrashRepository(db),
      usageTracker,
      config.trashRetentionHours * 3_600_000,
    ),
    quotaService,
    uploadsService: new UploadsService({
      layout,
      repo: new UploadsRepository(db),
      files: filesService,
      quotas: quotaService,
      tracker: usageTracker,
      maxFileBytes: config.maxFileSizeBytes,
      externalBase: (id) => externals.baseOf(id),
      versions,
    }),
    linksService: new LinksService({
      repo: new LinksRepository(db),
      files: filesService,
      layout,
      hasher,
      secret: config.jwtSecret,
    }),
    sharesService: new SharesService({
      repo: new SharesRepository(db),
      users: usersRepository,
      files: filesService,
      layout,
    }),
    favoritesService: new FavoritesService(db, filesService),
    externalFoldersService: externals,
    analysisService: new AnalysisService(layout),
    versionsService: versions,
    photosService: new PhotosService(db, layout),
    contentSearchService: new ContentSearchService(
      db,
      layout,
      new TesseractOcr(config.tesseractPath),
    ),
    networkMonitor: new NetworkMonitor(),
    healthService: new HealthService({
      db,
      layout,
      externals,
      users: usersRepository,
      mailer,
      // Os testes dão leituras inventadas (não leem os discos da máquina).
      probes: overrides.healthProbes ?? systemProbes(),
      extraProblems: () => backupService.problems(),
    }),
    vaultService: new VaultService(
      db,
      layout,
      overrides.vaultMaxBytes ?? VAULT_MAX_BLOB_BYTES,
      quotaService,
    ),
    fileRequestsService: new FileRequestsService({
      db,
      layout,
      hasher,
      secret: config.jwtSecret,
    }),
    migrationService,
    backupService,
    disksService: new DisksService({
      users: usersRepository,
      hasher,
      migration: migrationService,
      ...overrides.disks,
    }),
    gameDiskService: new GameDiskService({
      users: usersRepository,
      hasher,
      ...overrides.gameDisk,
    }),
    accessService: new AccessService({
      settings: new SettingsFile(config.configDir),
      certDir: path.join(config.configDir, 'certs'),
      ...overrides.access,
    }),
    updatesService: new UpdatesService({
      settings: new SettingsFile(config.configDir),
      downloadDir: DEFAULT_DOWNLOAD_DIR(config.configDir),
      ...overrides.updates,
    }),
    close: () => db.close(),
  };
}
