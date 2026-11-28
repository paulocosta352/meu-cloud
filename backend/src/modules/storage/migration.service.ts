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
  /** Ficheiro a ser copiado agora (relativo à raiz). */
  current: string | null;
  /** Mensagem do erro, se `failed`. */
  error: string | null;
  startedAt: string | null;
  finishedAt: string | null;
  /** Última mudança: a cópia antiga continua aqui até o admin a apagar. */
  previous: { path: string; migratedAt: string | null } | null;
}

/** Um ficheiro a copiar: caminho relativo e tamanho no início da cópia. */
interface ManifestEntry {
  rel: string;
  size: number;
}

export interface MigrationDeps {
  layout: StorageLayout;
  db: Database;
  /** Ficheiro da BD (só se copia se estiver DENTRO do armazenamento). */
  databaseFile: string;
  settings: SettingsFile;
  /** STORAGE_DIR no ambiente: aí quem manda é o ambiente, não se pode mudar daqui. */
  storageFixedByEnv: boolean;
  /** Chamado no fim, com a nova pasta: o servidor reabre tudo a partir dela. */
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
 * Muda a cloud para outro disco: COPIA tudo, VERIFICA e só depois passa a usar o disco novo.
 * O antigo fica intacto (para voltar atrás, se for preciso); o admin apaga-o quando quiser.
 *
 * Durante a cópia a cloud fica só de leitura ([readOnly]): ver e descarregar continua a
 * funcionar, mas nada muda no disco antigo a meio da cópia.
 */
export class MigrationService {
  private readonly deps: MigrationDeps;
  private status: MigrationStatus = { ...IDLE };
  private cancelled = false;

  constructor(deps: MigrationDeps) {
    this.deps = deps;
  }

  /** Chamado quando a cópia acaba bem (o servidor define-o ao arrancar). */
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

  /** A cloud está a mudar de disco: não se aceitam alterações. */
  get readOnly(): boolean {
    return this.status.state === 'copying' || this.status.state === 'verifying';
  }

  /** Começa a mudança para [dir] (corre em segundo plano; acompanhar com [current]). */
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
    // Em segundo plano: o pedido responde já e a app vai perguntando como vai.
    void this.run(from, to);
    return this.current;
  }

  /** Pára a meio: apaga o que já se copiou e volta tudo ao normal (o disco antigo nunca mudou). */
  cancel(): void {
    if (!this.readOnly) throw new AppError('MIGRATION_NOT_RUNNING');
    this.cancelled = true;
  }

  /** Esquece o resultado da última mudança (a cópia antiga não é apagada, só deixa de aparecer). */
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
    // Copiar para dentro de si própria (ou para uma pasta que a contém) nunca acabava.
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

  /** Ficheiros da BD (copiados à parte, de forma consistente). */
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
          // O marcador é escrito no fim (só um disco completo o tem); a BD vai à parte.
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
        // Mantém as datas: a lista de "recentes" e a ordenação continuam iguais.
        await fsp.copyFile(path.join(from, f.rel), target);
        const stat = await fsp.stat(path.join(from, f.rel));
        await fsp.utimes(target, stat.atime, stat.mtime);
        this.status.copiedFiles++;
        this.status.copiedBytes += f.size;
      }
      // Pastas vazias também contam (ex.: uma pasta criada sem nada dentro).
      await this.copyEmptyDirs(from, to);

      // A BD: cópia consistente mesmo com ela aberta (VACUUM INTO).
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

      // Só um disco completo e verificado recebe o marcador.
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
