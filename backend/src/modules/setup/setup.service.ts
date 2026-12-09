import { LEGAL_VERSION } from '../../legal/vendor.ts';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { loadConfig, type AppConfig } from '../../config/config.ts';
import type { SavedSettings, SettingsFile } from '../../config/settings-file.ts';
import type { Container } from '../../container.ts';
import { AppError } from '../../errors/app-error.ts';
import { MARKER_FILENAME, StorageLayout } from '../../storage/storage-layout.ts';
import type { User } from '../users/users.types.ts';

/** Sem letras e números que se confundem (0/O, 1/I/L): fácil de ler e escrever. */
const CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/** Código de uso único, ex.: "K7QP-2M9X" (31^8 ≈ 850 mil milhões de combinações). */
export function generateSetupCode(): string {
  const chars = Array.from(
    { length: 8 },
    () => CODE_ALPHABET[crypto.randomInt(CODE_ALPHABET.length)],
  );
  return `${chars.slice(0, 4).join('')}-${chars.slice(4).join('')}`;
}

/** Sem traço nem espaços e em maiúsculas: "k7qp 2m9x" vale o mesmo que "K7QP-2M9X". */
const normalizeCode = (code: string) => code.replace(/[\s-]/g, '').toUpperCase();

export interface SetupDeps {
  env: Record<string, string | undefined>;
  settings: SettingsFile;
  /** Definições já conhecidas (o segredo dos tokens vem daqui). */
  saved: SavedSettings;
  /** Armazenamento já escolhido (só falta o administrador). */
  container?: Container;
  createContainer: (config: AppConfig) => Container;
  code?: string;
}

/**
 * Assistente inicial: escolher onde ficam os ficheiros e criar o administrador.
 *
 * Só funciona com o código que o servidor mostra na sua janela (e só enquanto o assistente
 * está aberto). Quem não tem acesso ao servidor não o vê, por isso não consegue configurá-lo
 * nem tornar-se administrador, mesmo que chegue à página primeiro.
 */
export class SetupService {
  readonly code: string;
  private readonly deps: SetupDeps;
  private current: Container | undefined;

  constructor(deps: SetupDeps) {
    this.deps = deps;
    this.code = deps.code ?? generateSetupCode();
    this.current = deps.container;
  }

  /** O contentor da app, depois de escolhido o armazenamento. */
  get container(): Container | undefined {
    return this.current;
  }

  get needsStorage(): boolean {
    return this.current === undefined;
  }

  get needsAdmin(): boolean {
    return this.current === undefined || this.current.usersRepository.count() === 0;
  }

  get done(): boolean {
    return !this.needsStorage && !this.needsAdmin;
  }

  /** Compara em tempo constante (não revela quantos caracteres estão certos). */
  checkCode(code: string | undefined): void {
    const a = Buffer.from(normalizeCode(code ?? ''));
    const b = Buffer.from(normalizeCode(this.code));
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
      throw new AppError('SETUP_CODE_INVALID');
    }
  }

  /**
   * Usa [dir] para guardar a cloud. Se já lá estiver uma cloud (reinstalação), continua a
   * usá-la; senão a pasta tem de estar vazia ou não existir. Grava a escolha em settings.json.
   */
  async chooseStorage(dir: string): Promise<{ path: string; existing: boolean }> {
    if (!this.needsStorage) throw new AppError('SETUP_DONE');
    if (!path.isAbsolute(dir)) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storagePathRelative' });
    }
    const root = path.resolve(dir);
    const existing = fs.existsSync(path.join(root, MARKER_FILENAME));
    if (!existing && fs.existsSync(root) && fs.readdirSync(root).length > 0) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageNotEmpty' });
    }
    try {
      fs.mkdirSync(root, { recursive: true });
      const probe = path.join(root, `.write-test-${process.pid}`);
      fs.writeFileSync(probe, 'ok');
      fs.rmSync(probe);
    } catch {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageNotWritable' });
    }
    if (!existing) new StorageLayout(root, true).initialize();

    const saved = this.deps.settings.save({ storageDir: root });
    // STORAGE_DIR no ambiente ganharia ao que se escolheu: aqui manda a escolha.
    const config = loadConfig(
      { ...this.deps.env, STORAGE_DIR: undefined },
      { ...saved, jwtSecret: this.deps.saved.jwtSecret },
    );
    this.current = this.deps.createContainer(config);
    return { path: root, existing };
  }

  /** Cria o primeiro administrador (só quando ainda não há nenhuma conta). */
  async createAdmin(username: string, password: string, email?: string): Promise<User> {
    const container = this.current;
    if (!container || !this.needsAdmin) throw new AppError('SETUP_DONE');
    const user = await container.usersService.create(username, password, 'admin');
    container.usersRepository.acceptLegal(user.id, LEGAL_VERSION);
    return email?.trim() ? container.usersService.setEmail(user.username, email) : user;
  }
}
