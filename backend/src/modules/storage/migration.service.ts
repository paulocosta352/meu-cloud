import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { SettingsFile } from '../../config/settings-file.ts';
import { MARKER_FILENAME, type StorageLayout } from '../../storage/storage-layout.ts';

export type MigrationState = 'idle' | 'copying' | 'verifying' | 'done' | 'failed';

export interface MigrationStatus {
  state: MigrationState;
  from: string | null;
  to: string | null;
  totalBytes: number;
  copiedBytes: number;
  totalFiles: number;
  copiedFiles: number;
  /** File being copied right now (relative to the root). */
  current: string | null;
  /** Error message, if `failed`. */
  error: string | null;
  startedAt: string | null;
  finishedAt: string | null;
  /** Last switch: the old copy stays here until the admin deletes it. */
  previous: { path: string; migratedAt: string | null } | null;
}

/** A file to copy: relative path and size at the start of the copy. */
interface ManifestEntry {
  rel: string;
  size: number;
}

export interface MigrationDeps {
  layout: StorageLayout;
  db: Database;
  /** DB file (only copied if it's INSIDE the storage). */
  databaseFile: string;
  settings: SettingsFile;
  /** STORAGE_DIR in the environment: the environment is in charge, it can't be changed from here. */
  storageFixedByEnv: boolean;
  /** Called at the end with the new folder: the server reopens everything from it. */
  onSwitch?: (newRoot: string) => void | Promise<void>;
}

const IDLE: MigrationStatus = {
  state: 'idle',
  from: null,
  to: null,
  totalBytes: 0,
  copiedBytes: 0,
  totalFiles: 0,
  copiedFiles: 0,
  current: null,
  error: null,
  startedAt: null,
  finishedAt: null,
  previous: null,
};

/**
 * Moves the cloud to another disk: COPIES everything, VERIFIES it and only then switches to the new disk.
 * The old one stays intact (to roll back if needed); the admin deletes it whenever they like.
 *
 * During the copy the cloud is read-only ([readOnly]): browsing and downloading keep
 * working, but nothing changes on the old disk mid-copy.
 */
export class MigrationService {
  private readonly deps: MigrationDeps;
  private status: MigrationStatus = { ...IDLE };
  private cancelled = false;

  constructor(deps: MigrationDeps) {
    this.deps = deps;
  }

  /** Called when the copy succeeds (the server sets it at startup). */
  set onSwitch(fn: MigrationDeps['onSwitch']) {
    this.deps.onSwitch = fn;
  }

  get current(): MigrationStatus {
    const saved = this.deps.settings.read();
    const previous = saved.previousStorageDir
      ? { path: saved.previousStorageDir, migratedAt: saved.migratedAt ?? null }
      : null;
    return { ...this.status, previous };
  }

  /** The cloud is switching disks: no changes accepted. */
  get readOnly(): boolean {
    return this.status.state === 'copying' || this.status.state === 'verifying';
  }

  /** Starts the switch to [dir] (runs in the background; follow with [current]). */
  start(dir: string): MigrationStatus {
    if (this.readOnly) throw new AppError('MIGRATION_RUNNING');
    if (this.deps.storageFixedByEnv) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageFixedByEnv' });
    }
    const to = this.validateTarget(dir);
    const from = this.deps.layout.root;
    this.cancelled = false;
    this.status = {
      ...IDLE,
      state: 'copying',
      from,
      to,
      startedAt: new Date().toISOString(),
    };
    // In the background: the request responds immediately and the app polls for progress.
    void this.run(from, to);
    return this.current;
  }

  /** Stops midway: deletes what was copied and restores everything (the old disk never changed). */
  cancel(): void {
    if (!this.readOnly) throw new AppError('MIGRATION_NOT_RUNNING');
    this.cancelled = true;
  }

  /** Forgets the last switch's result (the old copy isn't deleted, just no longer shown). */
  dismiss(): void {
    if (this.readOnly) return;
    this.status = { ...IDLE };
    this.deps.settings.save({ previousStorageDir: null, migratedAt: null });
  }

  private validateTarget(dir: string): string {
    if (!path.isAbsolute(dir)) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storagePathRelative' });
    }
    const to = path.resolve(dir);
    const from = this.deps.layout.root;
    const inside = (a: string, b: string) => {
      const rel = path.relative(b, a);
      return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
    };
    // Copying into itself (or into a folder that contains it) would never finish.
    if (inside(to, from) || inside(from, to)) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageSameOrInside' });
    }
    if (fs.existsSync(to) && fs.readdirSync(to).length > 0) {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageNotEmpty' });
    }
    try {
      fs.mkdirSync(to, { recursive: true });
      const probe = path.join(to, `.write-test-${process.pid}`);
      fs.writeFileSync(probe, 'ok');
      fs.rmSync(probe);
    } catch {
      throw new AppError('STORAGE_PATH_INVALID', { key: 'error.storageNotWritable' });
    }
    return to;
  }

  /** DB files (copied separately, consistently). */
  private isDatabaseFile(rel: string): boolean {
    const db = path.relative(this.deps.layout.root, this.deps.databaseFile);
    return rel === db || rel === `${db}-wal` || rel === `${db}-shm` || rel === `${db}-journal`;
  }

  private async manifest(root: string): Promise<ManifestEntry[]> {
    const out: ManifestEntry[] = [];
    const walk = async (dir: string): Promise<void> => {
      for (const entry of await fsp.readdir(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) await walk(full);
        else if (entry.isFile()) {
          const rel = path.relative(root, full);
          // The marker is written at the end (only a complete disk has it); the DB is copied separately.
          if (rel === MARKER_FILENAME || this.isDatabaseFile(rel)) continue;
          out.push({ rel, size: (await fsp.stat(full)).size });
        }
      }
    };
    await walk(root);
    return out;
  }

  private async run(from: string, to: string): Promise<void> {
    try {
      const files = await this.manifest(from);
      this.status.totalFiles = files.length;
      this.status.totalBytes = files.reduce((sum, f) => sum + f.size, 0);

      for (const f of files) {
        if (this.cancelled) throw new Cancelled();
        this.status.current = f.rel;
        const target = path.join(to, f.rel);
        await fsp.mkdir(path.dirname(target), { recursive: true });
        // Preserve timestamps: the "recent" list and sorting stay the same.
        await fsp.copyFile(path.join(from, f.rel), target);
        const stat = await fsp.stat(path.join(from, f.rel));
        await fsp.utimes(target, stat.atime, stat.mtime);
        this.status.copiedFiles++;
        this.status.copiedBytes += f.size;
      }
      // Empty folders count too (e.g. a folder created with nothing inside).
      await this.copyEmptyDirs(from, to);

      // The DB: a consistent copy even while it's open (VACUUM INTO).
      const dbRel = path.relative(from, this.deps.databaseFile);
      const dbInside = !dbRel.startsWith('..') && !path.isAbsolute(dbRel);
      if (dbInside) {
        const target = path.join(to, dbRel);
        await fsp.mkdir(path.dirname(target), { recursive: true });
        this.deps.db.exec(`VACUUM INTO '${target.replaceAll("'", "''")}'`);
      }

      this.status.state = 'verifying';
      this.status.current = null;
      for (const f of files) {
        if (this.cancelled) throw new Cancelled();
        const stat = await fsp.stat(path.join(to, f.rel)).catch(() => null);
        if (!stat || stat.size !== f.size) {
          throw new Error(`Cópia incompleta: ${f.rel}`);
        }
      }
      if (dbInside && !fs.existsSync(path.join(to, dbRel))) {
        throw new Error('A base de dados não foi copiada');
      }

      // Only a complete, verified disk receives the marker.
      fs.copyFileSync(path.join(from, MARKER_FILENAME), path.join(to, MARKER_FILENAME));
      this.deps.settings.save({
        storageDir: to,
        previousStorageDir: from,
        migratedAt: new Date().toISOString(),
      });
      this.status.state = 'done';
      this.status.finishedAt = new Date().toISOString();
      await this.deps.onSwitch?.(to);
    } catch (err) {
      if (err instanceof Cancelled) {
        await fsp.rm(to, { recursive: true, force: true }).catch(() => {});
        this.status = { ...IDLE };
        return;
      }
      this.status.state = 'failed';
      this.status.error = err instanceof Error ? err.message : String(err);
      this.status.finishedAt = new Date().toISOString();
    }
  }

  private async copyEmptyDirs(from: string, to: string): Promise<void> {
    const walk = async (dir: string): Promise<void> => {
      for (const entry of await fsp.readdir(dir, { withFileTypes: true })) {
        if (!entry.isDirectory()) continue;
        const full = path.join(dir, entry.name);
        await fsp.mkdir(path.join(to, path.relative(from, full)), { recursive: true });
        await walk(full);
      }
    };
    await walk(from);
  }
}

class Cancelled extends Error {}
