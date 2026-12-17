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

/** No look-alike letters and digits (0/O, 1/I/L): easy to read and type. */
const CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/** Single-use code, e.g. "K7QP-2M9X" (31^8 ≈ 850 billion combinations). */
export function generateSetupCode(): string {
  const chars = Array.from(
    { length: 8 },
    () => CODE_ALPHABET[crypto.randomInt(CODE_ALPHABET.length)],
  );
  return `${chars.slice(0, 4).join('')}-${chars.slice(4).join('')}`;
}

/** No dash or spaces and uppercase: "k7qp 2m9x" equals "K7QP-2M9X". */
const normalizeCode = (code: string) => code.replace(/[\s-]/g, '').toUpperCase();

export interface SetupDeps {
  env: Record<string, string | undefined>;
  settings: SettingsFile;
  /** Settings already known (the token secret comes from here). */
  saved: SavedSettings;
  /** Storage already chosen (only the administrator is missing). */
  container?: Container;
  createContainer: (config: AppConfig) => Container;
  code?: string;
}

/**
 * Setup wizard: choose where files are stored and create the administrator.
 *
 * Only works with the code the server shows in its window (and only while the wizard
 * is open). Anyone without access to the server can't see it, so they can't configure it
 * or become administrator, even if they reach the page first.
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

  /** The app container, once storage has been chosen. */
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

  /** Constant-time comparison (doesn't reveal how many characters are correct). */
  checkCode(code: string | undefined): void {
    const a = Buffer.from(normalizeCode(code ?? ''));
    const b = Buffer.from(normalizeCode(this.code));
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
      throw new AppError('SETUP_CODE_INVALID');
    }
  }

  /**
   * Uses [dir] to store the cloud. If a cloud is already there (reinstall), keeps
   * using it; otherwise the folder must be empty or not exist. Saves the choice in settings.json.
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
    // STORAGE_DIR in the environment would override the choice: here the choice wins.
    const config = loadConfig(
      { ...this.deps.env, STORAGE_DIR: undefined },
      { ...saved, jwtSecret: this.deps.saved.jwtSecret },
    );
    this.current = this.deps.createContainer(config);
    return { path: root, existing };
  }

  /** Creates the first administrator (only when there are no accounts yet). */
  async createAdmin(username: string, password: string, email?: string): Promise<User> {
    const container = this.current;
    if (!container || !this.needsAdmin) throw new AppError('SETUP_DONE');
    const user = await container.usersService.create(username, password, 'admin');
    container.usersRepository.acceptLegal(user.id, LEGAL_VERSION);
    return email?.trim() ? container.usersService.setEmail(user.username, email) : user;
  }
}
