import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import type { AccessSettings } from '../modules/access/access.service.ts';
import type { UpdatesSettings } from '../modules/updates/updates.service.ts';

/** What the server stores on its own (no need to write anything in a .env). */
export interface SavedSettings {
  /** Storage folder chosen in the setup wizard (or when switching disks). */
  storageDir?: string;
  /** Token secret, generated the first time the server starts. */
  jwtSecret?: string;
  /** After a disk switch: where the old (intact) copy is and when the switch happened. */
  previousStorageDir?: string | null;
  migratedAt?: string | null;
  /** Remote access (Tailscale, public domain, HTTPS port). */
  access?: Partial<AccessSettings>;
  /** Server updates (install automatically overnight or just notify). */
  updates?: Partial<UpdatesSettings>;
}

/**
 * `<CONFIG_DIR>/settings.json`: settings the server manages itself, OUTSIDE the storage
 * (this is where it records where the storage lives). Environment variables take precedence:
 * a .env or Docker setup stays in control. Atomic writes (temporary file + rename).
 */
export class SettingsFile {
  readonly dir: string;
  readonly file: string;

  constructor(dir: string) {
    this.dir = dir;
    this.file = path.join(dir, 'settings.json');
  }

  read(): SavedSettings {
    try {
      const data = JSON.parse(fs.readFileSync(this.file, 'utf8')) as SavedSettings;
      return typeof data === 'object' && data !== null ? data : {};
    } catch {
      return {};
    }
  }

  save(changes: SavedSettings): SavedSettings {
    const next = { ...this.read(), ...changes };
    fs.mkdirSync(this.dir, { recursive: true });
    const tmp = `${this.file}.tmp`;
    // 0o600: only the server user can read it (it holds the token secret).
    fs.writeFileSync(tmp, `${JSON.stringify(next, null, 2)}\n`, { mode: 0o600 });
    fs.renameSync(tmp, this.file);
    return next;
  }

  /** The token secret; creates a random one (48 bytes) if it doesn't exist yet. */
  ensureJwtSecret(): string {
    const saved = this.read().jwtSecret;
    if (saved && saved.length >= 32) return saved;
    return this.save({ jwtSecret: crypto.randomBytes(48).toString('hex') }).jwtSecret!;
  }
}
