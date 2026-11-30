import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import type { Database } from '../../database/database.ts';
import { AppError } from '../../errors/app-error.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { ExternalFoldersService } from '../external/external.service.ts';
import type { Problem } from '../health/health.service.ts';
import { openSecret, sealSecret, secretsKey } from './backup.crypto.ts';
import {
  BackupRepo,
  backupFile,
  restoreFile,
  snapshotIdFor,
  walk,
  WrongPasswordError,
  type Snapshot,
  type SnapshotEntry,
} from './backup.engine.ts';
import {
  createTarget,
  SftpTarget,
  type BackupTarget,
  type FolderSettings,
  type S3Secrets,
  type S3Settings,
  type SftpSecrets,
  type SftpSettings,
  type TargetKind,
} from './backup.targets.ts';

/** Quantos backups se guardam por defeito (os mais recentes). */
export const DEFAULT_KEEP = 30;
/** Sem um backup bem-sucedido há mais do que isto (com horário definido): alerta. */
const STALE_MS = 48 * 3_600_000;

type Settings = FolderSettings | S3Settings | SftpSettings;
type Secrets = Partial<S3Secrets & SftpSecrets>;

interface StoredSecrets {
  password: string;
  target: Secrets;
}

interface TargetRow {
  id: number;
  name: string;
  kind: TargetKind;
  settings: string;
  secrets: string;
  schedule_hour: number | null;
  keep: number;
  created_at: string;
  last_run_at: string | null;
  last_success_at: string | null;
  last_error: string | null;
}

/** Um destino como a app o vê (sem segredos). */
export interface TargetView {
  id: number;
  name: string;
  kind: TargetKind;
  settings: Settings;
  /** Hora do dia (0–23) do backup automático; `null` = só à mão. */
  scheduleHour: number | null;
  keep: number;
  createdAt: string;
  lastRunAt: string | null;
  lastSuccessAt: string | null;
  lastError: string | null;
  snapshots: number;
  lastSnapshot: SnapshotSummary | null;
}

export interface SnapshotSummary {
  id: string;
  createdAt: string;
  files: number;
  bytes: number;
}

export interface NewTarget {
  name: string;
  kind: TargetKind;
  settings: Settings;
  secrets: Secrets;
  password: string;
  scheduleHour: number | null;
  keep: number;
}

/** O kit de recuperação de um destino (ver `BackupService.recoveryKit`). */
export interface RecoveryKit {
  app: 'meu-cloud';
  type: 'backup-recovery-kit';
  version: 1;
  name: string;
  createdAt: string;
  instrucoes: string[];
  instructions: string[];
  kind: TargetKind;
  settings: Settings;
  secrets?: Record<string, string>;
}

const KIT_INSTRUCTIONS_PT = [
  'Kit de recuperação do backup do meu-cloud. Guarda-o FORA do servidor (ex.: gestor de passwords, pen USB noutra casa).',
  'Tem as chaves de acesso ao destino, mas NÃO a password do backup: guarda-a noutro sítio. Sem ela não se recupera nada.',
  'Se o servidor se perder: instala o meu-cloud numa máquina nova (sem configurar) e, na pasta backend, corre:',
  '  node src/cli/cli.ts backup-list este-ficheiro.json',
  '  node src/cli/cli.ts backup-restore este-ficheiro.json /srv/restauro',
  'Depois aponta STORAGE_DIR para /srv/restauro/storage e arranca o servidor. Na app, remove o destino antigo e junta-o outra vez com a mesma password.',
  'Guia completo: docs/backup.md, secção "Servidor perdido: restaurar tudo".',
];

const KIT_INSTRUCTIONS_EN = [
  'meu-cloud backup recovery kit. Keep it OFF the server (e.g. password manager, USB stick at another house).',
  'It holds the access keys for the destination but NOT the backup password: keep that somewhere else. Without it nothing can be recovered.',
  'If the server is lost: install meu-cloud on a new machine (do not set it up) and, in the backend folder, run:',
  '  node src/cli/cli.ts backup-list this-file.json',
  '  node src/cli/cli.ts backup-restore this-file.json /srv/restore',
  'Then point STORAGE_DIR at /srv/restore/storage and start the server. In the app, remove the old destination and add it again with the same password.',
  'Full guide: docs/backup.md, section "Servidor perdido: restaurar tudo".',
];

/** O que está a acontecer agora (só uma coisa de cada vez). */
export interface JobStatus {
  targetId: number;
  kind: 'backup' | 'restore';
  phase: 'connecting' | 'scanning' | 'uploading' | 'database' | 'finishing' | 'restoring';
  startedAt: string;
  filesTotal: number;
  filesDone: number;
  bytesTotal: number;
  bytesDone: number;
  /** Bytes que foram mesmo enviados (os blocos que o destino ainda não tinha). */
  bytesUploaded: number;
}

/** Como acabou o último trabalho (para a app mostrar depois de o acompanhar). */
export interface JobResult {
  targetId: number;
  kind: JobStatus['kind'];
  finishedAt: string;
  ok: boolean;
  error: string | null;
  /** Restauro: quantos ficheiros em cada caso. */
  restore?: { restored: number; unchanged: number; renamed: number; skipped: number };
}

export interface BrowseItem {
  name: string;
  path: string;
  folder: boolean;
  size: number;
}

/** Erros das bibliotecas (S3, SFTP, disco) numa frase curta para mostrar ao admin. */
function describe(err: unknown): string {
  const e = err as { message?: string; code?: string; name?: string };
  return (e.message || e.code || e.name || String(err)).slice(0, 300);
}

export interface BackupDeps {
  db: Database;
  layout: StorageLayout;
  externals: ExternalFoldersService;
  databaseFile: string;
  serverSecret: string;
  /** Depois de restaurar: as contas de espaço têm de ser refeitas. */
  onRestored?: () => void;
  /** Ex.: a mudar de disco — os backups automáticos esperam. */
  paused?: () => boolean;
  log?: (err: unknown) => void;
  /** Para testes: scrypt mais leve. */
  kdf?: { N: number; r: number; p: number };
  /** Para testes: destinos inventados. */
  makeTarget?: (kind: TargetKind, settings: Settings, secrets: Secrets) => BackupTarget;
}

/**
 * Backup do servidor para fora: os ficheiros de toda a gente, a base de dados e as pastas dos
 * discos, encriptados com a password do backup antes de saírem do servidor. Incremental (só
 * vai o que mudou), com vários destinos (nuvem S3, pasta ou disco, SFTP), horário diário e
 * restauro de ficheiros ou pastas pela app.
 */
export class BackupService {
  private readonly deps: BackupDeps;
  private readonly key: Buffer;
  private job: JobStatus | null = null;
  private lastResult: JobResult | null = null;

  constructor(deps: BackupDeps) {
    this.deps = deps;
    this.key = secretsKey(deps.serverSecret);
  }

  get status(): JobStatus | null {
    return this.job ? { ...this.job } : null;
  }

  get last(): JobResult | null {
    return this.lastResult;
  }

  private finish(
    targetId: number,
    kind: JobStatus['kind'],
    err: unknown,
    extra: Partial<JobResult> = {},
  ) {
    this.lastResult = {
      targetId,
      kind,
      finishedAt: new Date().toISOString(),
      ok: err == null,
      error: err == null ? null : describe(err),
      ...extra,
    };
  }

  // ------------------------------------------------------------ destinos

  private row(id: number): TargetRow {
    const row = this.deps.db.prepare('SELECT * FROM backup_targets WHERE id = ?').get(id) as
      TargetRow | undefined;
    if (!row) throw new AppError('BACKUP_NOT_FOUND');
    return row;
  }

  private view(r: TargetRow): TargetView {
    const last = this.deps.db
      .prepare(
        'SELECT name AS id, created_at AS createdAt, files, bytes FROM backup_snapshots WHERE target_id = ? ORDER BY name DESC LIMIT 1',
      )
      .get(r.id) as SnapshotSummary | undefined;
    const count = this.deps.db
      .prepare('SELECT COUNT(*) AS n FROM backup_snapshots WHERE target_id = ?')
      .get(r.id) as { n: number };
    return {
      id: r.id,
      name: r.name,
      kind: r.kind,
      settings: JSON.parse(r.settings) as Settings,
      scheduleHour: r.schedule_hour,
      keep: r.keep,
      createdAt: r.created_at,
      lastRunAt: r.last_run_at,
      lastSuccessAt: r.last_success_at,
      lastError: r.last_error,
      snapshots: count.n,
      lastSnapshot: last ?? null,
    };
  }

  list(): TargetView[] {
    return (
      this.deps.db
        .prepare('SELECT * FROM backup_targets ORDER BY id')
        .all() as unknown as TargetRow[]
    ).map((r) => this.view(r));
  }

  get(id: number): TargetView {
    return this.view(this.row(id));
  }

  private makeTarget(kind: TargetKind, settings: Settings, secrets: Secrets): BackupTarget {
    return (this.deps.makeTarget ?? createTarget)(kind, settings, secrets);
  }

  /** Liga ao destino e abre (ou cria) o backup. Erros de ligação/password viram AppError. */
  private async connect(
    kind: TargetKind,
    settings: Settings,
    secrets: Secrets,
    password: string,
  ): Promise<{ repo: BackupRepo; created: boolean }> {
    if (kind === 'folder') {
      const dir = (settings as FolderSettings).path;
      if (!path.isAbsolute(dir))
        throw new AppError('BACKUP_TARGET_FAILED', { params: { reason: dir } });
      // Um backup dentro do próprio armazenamento não protege de nada.
      const inside = path.relative(this.deps.layout.root, path.resolve(dir));
      if (!inside.startsWith('..') && !path.isAbsolute(inside)) {
        throw new AppError('BACKUP_INSIDE_STORAGE');
      }
    }
    const target = this.makeTarget(kind, settings, secrets);
    try {
      return await BackupRepo.openOrCreate(target, password, this.deps.kdf);
    } catch (err) {
      await target.close().catch(() => undefined);
      if (err instanceof WrongPasswordError) throw new AppError('BACKUP_WRONG_PASSWORD');
      throw new AppError('BACKUP_TARGET_FAILED', { params: { reason: describe(err) } });
    }
  }

  /**
   * Junta um destino. Se lá já houver um backup (ex.: servidor reinstalado), a password tem de
   * ser a dele e os backups antigos aparecem logo.
   */
  async create(input: NewTarget): Promise<{ target: TargetView; existing: boolean }> {
    const settings = { ...input.settings };
    const { repo, created } = await this.connect(
      input.kind,
      settings,
      input.secrets,
      input.password,
    );
    try {
      // SFTP: fixa a chave do servidor vista agora (a seguir, outra chave = recusa).
      if (repo.target instanceof SftpTarget && repo.target.seenHostKey) {
        (settings as SftpSettings).hostKey = repo.target.seenHostKey;
      }
      const secrets: StoredSecrets = { password: input.password, target: input.secrets };
      const result = this.deps.db
        .prepare(
          `INSERT INTO backup_targets (name, kind, settings, secrets, schedule_hour, keep, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
        )
        .run(
          input.name,
          input.kind,
          JSON.stringify(settings),
          sealSecret(this.key, secrets),
          input.scheduleHour,
          input.keep,
          new Date().toISOString(),
        );
      const id = Number(result.lastInsertRowid);
      if (!created) await this.syncSnapshots(id, repo);
      return { target: this.get(id), existing: !created };
    } finally {
      await repo.target.close().catch(() => undefined);
    }
  }

  update(
    id: number,
    changes: { name?: string; scheduleHour?: number | null; keep?: number },
  ): TargetView {
    const r = this.row(id);
    this.deps.db
      .prepare('UPDATE backup_targets SET name = ?, schedule_hour = ?, keep = ? WHERE id = ?')
      .run(
        changes.name ?? r.name,
        changes.scheduleHour === undefined ? r.schedule_hour : changes.scheduleHour,
        changes.keep ?? r.keep,
        id,
      );
    return this.get(id);
  }

  /** Esquece o destino neste servidor. O que está no destino fica lá (não se apaga). */
  remove(id: number): void {
    this.row(id);
    if (this.job?.targetId === id) throw new AppError('BACKUP_BUSY');
    this.deps.db.prepare('DELETE FROM backup_targets WHERE id = ?').run(id);
  }

  /**
   * O "kit de recuperação" de um destino: tudo o que é preciso para restaurar numa máquina nova
   * se este servidor se perder (o destino e as suas chaves de acesso, mais as instruções). É um
   * JSON que o `cli.ts backup-restore` lê diretamente.
   *
   * A password do backup fica de fora de propósito: guardada noutro sítio, quem encontrar o kit
   * consegue chegar ao destino mas não ler nada (está tudo encriptado com ela).
   */
  recoveryKit(id: number): { fileName: string; kit: RecoveryKit } {
    const row = this.row(id);
    let secrets: StoredSecrets;
    try {
      secrets = openSecret<StoredSecrets>(this.key, row.secrets);
    } catch {
      throw new AppError('BACKUP_SECRETS_UNREADABLE');
    }
    const target = Object.fromEntries(
      Object.entries(secrets.target).filter(([, v]) => v !== undefined && v !== ''),
    ) as Record<string, string>;
    const kit: RecoveryKit = {
      app: 'meu-cloud',
      type: 'backup-recovery-kit',
      version: 1,
      name: row.name,
      createdAt: new Date().toISOString(),
      instrucoes: KIT_INSTRUCTIONS_PT,
      instructions: KIT_INSTRUCTIONS_EN,
      kind: row.kind,
      settings: JSON.parse(row.settings) as Settings,
      ...(Object.keys(target).length > 0 ? { secrets: target } : {}),
    };
    const slug = row.name
      .normalize('NFD')
      .replace(/[^\w-]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .toLowerCase();
    return { fileName: `meu-cloud-recuperacao-${slug || row.id}.json`, kit };
  }

  private async openRepo(id: number): Promise<{ row: TargetRow; repo: BackupRepo }> {
    const row = this.row(id);
    let secrets: StoredSecrets;
    try {
      secrets = openSecret<StoredSecrets>(this.key, row.secrets);
    } catch {
      // Servidor restaurado de um backup: o segredo do servidor é outro e estes segredos já
      // não se leem. Remove o destino e junta-o outra vez (com a mesma password).
      throw new AppError('BACKUP_SECRETS_UNREADABLE');
    }
    const { repo } = await this.connect(
      row.kind,
      JSON.parse(row.settings) as Settings,
      secrets.target,
      secrets.password,
    );
    return { row, repo };
  }

  /** Acerta a lista de backups guardada aqui com a do destino. */
  private async syncSnapshots(id: number, repo: BackupRepo): Promise<void> {
    const { db } = this.deps;
    const remote = await repo.listSnapshots();
    const local = new Set(
      (
        db.prepare('SELECT name FROM backup_snapshots WHERE target_id = ?').all(id) as {
          name: string;
        }[]
      ).map((r) => r.name),
    );
    for (const name of local) {
      if (!remote.includes(name)) {
        db.prepare('DELETE FROM backup_snapshots WHERE target_id = ? AND name = ?').run(id, name);
      }
    }
    for (const name of remote) {
      if (local.has(name)) continue;
      const snap = await repo.readSnapshot(name);
      if (!snap) continue;
      this.saveSummary(id, name, snap);
    }
  }

  private saveSummary(id: number, name: string, snap: Snapshot): void {
    const files = snap.entries.filter((e) => !e.d);
    this.deps.db
      .prepare(
        'INSERT OR REPLACE INTO backup_snapshots (target_id, name, created_at, files, bytes) VALUES (?, ?, ?, ?, ?)',
      )
      .run(
        id,
        name,
        snap.createdAt,
        files.length,
        files.reduce((sum, e) => sum + e.s, 0),
      );
  }

  snapshots(id: number): SnapshotSummary[] {
    this.row(id);
    return this.deps.db
      .prepare(
        'SELECT name AS id, created_at AS createdAt, files, bytes FROM backup_snapshots WHERE target_id = ? ORDER BY name DESC',
      )
      .all(id) as unknown as SnapshotSummary[];
  }

  // ------------------------------------------------------------ fazer o backup

  /** Começa um backup em segundo plano. Só um trabalho de cada vez. */
  start(id: number): JobStatus {
    this.row(id);
    if (this.job) throw new AppError('BACKUP_BUSY');
    this.job = this.newJob(id, 'backup');
    void this.runJob(id).then(
      () => this.finish(id, 'backup', null),
      (err: unknown) => {
        this.finish(id, 'backup', err);
        this.deps.log?.(err);
      },
    );
    return this.status!;
  }

  /** Começa um restauro em segundo plano (pode demorar: a app acompanha pelo estado). */
  startRestore(id: number, snapId: string, logical: string): JobStatus {
    this.row(id);
    if (this.job) throw new AppError('BACKUP_BUSY');
    void this.restore(id, snapId, logical).then(
      (restore) => this.finish(id, 'restore', null, { restore }),
      (err: unknown) => {
        this.finish(id, 'restore', err);
        this.deps.log?.(err);
      },
    );
    return this.status!;
  }

  /** Faz o backup já e espera que acabe (horário à mão, testes). */
  async run(id: number): Promise<SnapshotSummary> {
    this.row(id);
    if (this.job) throw new AppError('BACKUP_BUSY');
    this.job = this.newJob(id, 'backup');
    return this.runJob(id);
  }

  private newJob(targetId: number, kind: JobStatus['kind']): JobStatus {
    return {
      targetId,
      kind,
      phase: 'connecting',
      startedAt: new Date().toISOString(),
      filesTotal: 0,
      filesDone: 0,
      bytesTotal: 0,
      bytesDone: 0,
      bytesUploaded: 0,
    };
  }

  private async runJob(id: number): Promise<SnapshotSummary> {
    const job = this.job!;
    const { db } = this.deps;
    const startedAt = new Date();
    db.prepare('UPDATE backup_targets SET last_run_at = ? WHERE id = ?').run(
      startedAt.toISOString(),
      id,
    );
    let repo: BackupRepo | undefined;
    try {
      ({ repo } = await this.openRepo(id));
      await repo.loadKnown();
      const row = this.row(id);
      job.phase = 'scanning';
      const files = await this.scan();
      job.filesTotal = files.length;
      job.bytesTotal = files.reduce((sum, f) => sum + f.size, 0);

      job.phase = 'uploading';
      const cache = new Map(
        (
          db
            .prepare('SELECT path, size, mtime_ms, chunks FROM backup_files WHERE target_id = ?')
            .all(id) as { path: string; size: number; mtime_ms: number; chunks: string }[]
        ).map((r) => [r.path, r]),
      );
      const entries: SnapshotEntry[] = [];
      for (const f of files) {
        if (f.dir) {
          entries.push({ p: f.p, s: 0, m: 0, c: [], d: true });
          job.filesDone++;
          continue;
        }
        const cached = cache.get(f.p);
        let chunks: string[] | null = null;
        // Igual ao último backup (tamanho e data) e os blocos ainda lá estão: não se relê.
        if (cached && cached.size === f.size && cached.mtime_ms === f.mtimeMs) {
          const ids = JSON.parse(cached.chunks) as string[];
          if (ids.every((c) => repo!.hasChunk(c))) chunks = ids;
        }
        if (chunks) {
          job.bytesDone += f.size;
        } else {
          try {
            chunks = await backupFile(repo, f.full, (read, sent) => {
              job.bytesDone += read;
              job.bytesUploaded += sent;
            });
          } catch (err) {
            if ((err as NodeJS.ErrnoException).code === 'ENOENT') {
              job.filesDone++;
              continue; // apagado durante o backup
            }
            throw err;
          }
        }
        entries.push({ p: f.p, s: f.size, m: f.mtimeMs, c: chunks });
        job.filesDone++;
      }

      // A base de dados: uma cópia consistente (VACUUM INTO), mesmo com o servidor a usá-la.
      job.phase = 'database';
      const tmp = path.join(
        os.tmpdir(),
        `meu-cloud-backup-${crypto.randomBytes(6).toString('hex')}.db`,
      );
      try {
        db.exec(`VACUUM INTO '${tmp.replaceAll("'", "''")}'`);
        const st = await fsp.stat(tmp);
        const chunks = await backupFile(repo, tmp, (read, sent) => {
          job.bytesUploaded += sent;
          void read;
        });
        entries.push({
          p: 'database/meu-cloud.db',
          s: st.size,
          m: Math.floor(st.mtimeMs),
          c: chunks,
        });
      } finally {
        await fsp.rm(tmp, { force: true });
      }

      job.phase = 'finishing';
      const snapshot: Snapshot = {
        version: 1,
        createdAt: startedAt.toISOString(),
        externals: Object.fromEntries(
          this.deps.externals.list().map((e) => [String(e.id), { name: e.name, path: e.path }]),
        ),
        entries,
      };
      const snapId = snapshotIdFor(startedAt);
      await repo.writeSnapshot(snapId, snapshot);
      this.saveSummary(id, snapId, snapshot);

      db.exec('BEGIN');
      try {
        db.prepare('DELETE FROM backup_files WHERE target_id = ?').run(id);
        const insert = db.prepare(
          'INSERT INTO backup_files (target_id, path, size, mtime_ms, chunks) VALUES (?, ?, ?, ?, ?)',
        );
        for (const e of entries) {
          if (!e.d && e.p.startsWith('database/') === false) {
            insert.run(id, e.p, e.s, e.m, JSON.stringify(e.c));
          }
        }
        db.exec('COMMIT');
      } catch (err) {
        db.exec('ROLLBACK');
        throw err;
      }

      await repo.prune(row.keep);
      await this.syncSnapshots(id, repo);
      db.prepare(
        'UPDATE backup_targets SET last_success_at = ?, last_error = NULL WHERE id = ?',
      ).run(new Date().toISOString(), id);
      return this.snapshots(id)[0]!;
    } catch (err) {
      const message = describe(err);
      db.prepare('UPDATE backup_targets SET last_error = ? WHERE id = ?').run(message, id);
      throw err;
    } finally {
      await repo?.target.close().catch(() => undefined);
      this.job = null;
    }
  }

  /** Tudo o que entra no backup: o armazenamento (sem o que se refaz sozinho) e as pastas dos discos. */
  private async scan(): Promise<
    { p: string; full: string; dir: boolean; size: number; mtimeMs: number }[]
  > {
    const { layout, databaseFile } = this.deps;
    const dbRel = path.relative(layout.root, databaseFile).split(path.sep).join('/');
    const skip = (rel: string) =>
      rel === 'trash' ||
      rel === 'system/thumbnails' ||
      rel === 'system/uploads' ||
      rel.endsWith('.restauro.tmp') ||
      rel === dbRel ||
      rel === `${dbRel}-wal` ||
      rel === `${dbRel}-shm` ||
      rel === `${dbRel}-journal`;
    const files = (await walk(layout.root, skip)).map((f) => ({ ...f, p: `cloud/${f.rel}` }));
    for (const ext of this.deps.externals.list()) {
      if (!ext.available) continue;
      for (const f of await walk(ext.path, () => false)) {
        files.push({ ...f, p: `external/${ext.id}/${f.rel}` });
      }
    }
    return files;
  }

  // ------------------------------------------------------------ horário

  /**
   * Chamado a cada minuto: corre o backup diário de cada destino à hora marcada (hora local),
   * uma vez por dia. Se o servidor estava desligado à hora certa, corre logo que puder.
   */
  tick(now = new Date()): void {
    if (this.job || this.deps.paused?.()) return;
    for (const r of this.deps.db
      .prepare('SELECT * FROM backup_targets')
      .all() as unknown as TargetRow[]) {
      if (r.schedule_hour == null || now.getHours() < r.schedule_hour) continue;
      const last = r.last_run_at ? new Date(r.last_run_at) : null;
      const today = new Date(now.getFullYear(), now.getMonth(), now.getDate(), r.schedule_hour);
      if (last && last >= today) continue;
      this.start(r.id);
      return; // um de cada vez; o próximo fica para o minuto seguinte
    }
  }

  /** Problemas para a "Saúde dos discos": backup falhado ou sem sucesso há mais de 2 dias. */
  problems(now = Date.now()): Problem[] {
    const out: Problem[] = [];
    for (const r of this.deps.db
      .prepare('SELECT * FROM backup_targets')
      .all() as unknown as TargetRow[]) {
      if (r.last_error) {
        out.push({
          key: `backup:${r.id}:failed`,
          severity: 'warning',
          messageKey: 'health.alert.backupFailed',
          params: { name: r.name },
        });
        continue;
      }
      if (r.schedule_hour == null) continue;
      const since = Date.parse(r.last_success_at ?? r.created_at);
      if (now - since > STALE_MS) {
        out.push({
          key: `backup:${r.id}:stale`,
          severity: 'warning',
          messageKey: 'health.alert.backupStale',
          params: { name: r.name, days: Math.floor((now - since) / 86_400_000) },
        });
      }
    }
    return out;
  }

  // ------------------------------------------------------------ ver e restaurar

  private async loadSnapshot(
    id: number,
    snapId: string,
  ): Promise<{ repo: BackupRepo; snap: Snapshot }> {
    const { repo } = await this.openRepo(id);
    try {
      const snap = await repo.readSnapshot(snapId);
      if (!snap) throw new AppError('BACKUP_SNAPSHOT_NOT_FOUND');
      return { repo, snap };
    } catch (err) {
      await repo.target.close().catch(() => undefined);
      throw err;
    }
  }

  /** O conteúdo de uma pasta dentro de um backup (como um explorador de ficheiros). */
  async browse(id: number, snapId: string, prefix: string): Promise<BrowseItem[]> {
    const { repo, snap } = await this.loadSnapshot(id, snapId);
    await repo.target.close().catch(() => undefined);
    const base = prefix.replace(/^\/+|\/+$/g, '');
    const items = new Map<string, BrowseItem>();
    for (const e of snap.entries) {
      if (base && !e.p.startsWith(`${base}/`)) continue;
      const rest = base ? e.p.slice(base.length + 1) : e.p;
      const [name, ...deeper] = rest.split('/');
      if (!name) continue;
      const full = base ? `${base}/${name}` : name;
      const folder = deeper.length > 0 || e.d === true;
      const item = items.get(full) ?? { name, path: full, folder, size: 0 };
      item.size += e.s;
      items.set(full, item);
    }
    // Nomes mais simpáticos no topo: o id de uma pasta dos discos passa a ser o nome dela.
    if (base === 'external') {
      for (const item of items.values()) item.name = snap.externals[item.name]?.name ?? item.name;
    }
    return [...items.values()].sort(
      (a, b) => Number(b.folder) - Number(a.folder) || a.name.localeCompare(b.name),
    );
  }

  /** Onde fica, neste servidor, um caminho do backup. `null` = não se restaura pela app. */
  private realPath(logical: string): string | null {
    const [top, ...rest] = logical.split('/');
    if (top === 'cloud') return path.join(this.deps.layout.root, ...rest);
    if (top === 'external') {
      const [extId, ...inside] = rest;
      try {
        return path.join(this.deps.externals.baseOf(Number(extId)), ...inside);
      } catch {
        return null; // essa pasta já não está ligada a este servidor
      }
    }
    return null; // a base de dados só se restaura pela linha de comandos
  }

  /**
   * Restaura um ficheiro ou pasta para o sítio onde estava. Os ficheiros que ainda lá estão
   * iguais ficam; os que estão diferentes não são tocados: o do backup fica ao lado, com
   * "(restaurado)" no nome. Nada é apagado nem substituído.
   */
  async restore(
    id: number,
    snapId: string,
    logical: string,
  ): Promise<{ restored: number; unchanged: number; renamed: number; skipped: number }> {
    if (this.job) throw new AppError('BACKUP_BUSY');
    this.job = this.newJob(id, 'restore');
    const job = this.job;
    const result = { restored: 0, unchanged: 0, renamed: 0, skipped: 0 };
    let repo: BackupRepo | undefined;
    try {
      const loaded = await this.loadSnapshot(id, snapId);
      repo = loaded.repo;
      const want = logical.replace(/^\/+|\/+$/g, '');
      const chosen = loaded.snap.entries.filter((e) => e.p === want || e.p.startsWith(`${want}/`));
      if (chosen.length === 0) throw new AppError('BACKUP_SNAPSHOT_NOT_FOUND');
      job.phase = 'restoring';
      job.filesTotal = chosen.length;
      job.bytesTotal = chosen.reduce((sum, e) => sum + e.s, 0);
      for (const e of chosen) {
        const to = this.realPath(e.p);
        if (!to || (!e.p.startsWith('cloud/') && !e.p.startsWith('external/'))) {
          result.skipped++;
        } else if (e.d) {
          await fsp.mkdir(to, { recursive: true });
        } else {
          const st = await fsp.stat(to).catch(() => null);
          if (st && st.size === e.s && Math.floor(st.mtimeMs) === e.m) {
            result.unchanged++;
          } else if (st) {
            const ext = path.extname(to);
            const date = loaded.snap.createdAt.slice(0, 10);
            await restoreFile(
              repo,
              e,
              `${to.slice(0, to.length - ext.length)} (restaurado ${date})${ext}`,
            );
            result.renamed++;
          } else {
            await restoreFile(repo, e, to);
            result.restored++;
          }
        }
        job.filesDone++;
        job.bytesDone += e.s;
      }
      this.deps.onRestored?.();
      return result;
    } finally {
      await repo?.target.close().catch(() => undefined);
      this.job = null;
    }
  }

  /**
   * Confirma que o último backup se consegue restaurar: todos os blocos existem no destino e
   * uma amostra deles desencripta bem (a encriptação deteta qualquer byte estragado).
   */
  async verify(
    id: number,
    sample = 8,
  ): Promise<{
    snapshot: string;
    chunks: number;
    missing: number;
    checked: number;
    damaged: number;
  }> {
    if (this.job) throw new AppError('BACKUP_BUSY');
    const { repo } = await this.openRepo(id);
    try {
      const all = await repo.listSnapshots();
      const latest = all.at(-1);
      if (!latest) throw new AppError('BACKUP_SNAPSHOT_NOT_FOUND');
      const snap = (await repo.readSnapshot(latest))!;
      const known = await repo.loadKnown();
      const used = [...new Set(snap.entries.flatMap((e) => e.c))];
      const missing = used.filter((c) => !known.has(c)).length;
      const present = used.filter((c) => known.has(c));
      // Amostra ao acaso (Fisher–Yates parcial).
      for (let i = 0; i < Math.min(sample, present.length); i++) {
        const j = i + crypto.randomInt(present.length - i);
        [present[i], present[j]] = [present[j]!, present[i]!];
      }
      let damaged = 0;
      const checked = present.slice(0, sample);
      for (const c of checked) {
        try {
          await repo.readChunk(c);
        } catch {
          damaged++;
        }
      }
      return { snapshot: latest, chunks: used.length, missing, checked: checked.length, damaged };
    } finally {
      await repo.target.close().catch(() => undefined);
    }
  }
}

/** Para o CLI: restaurar TUDO para uma pasta nova (servidor perdido). */
export async function restoreAll(
  repo: BackupRepo,
  snap: Snapshot,
  to: string,
  onFile?: (logical: string) => void,
): Promise<number> {
  let count = 0;
  for (const e of snap.entries) {
    const [top, ...rest] = e.p.split('/');
    let dest: string;
    if (top === 'cloud') dest = path.join(to, 'storage', ...rest);
    else if (top === 'database') dest = path.join(to, 'storage', 'system', 'meu-cloud.db');
    else if (top === 'external') {
      const [extId, ...inside] = rest;
      const name = snap.externals[extId!]?.name ?? extId!;
      dest = path.join(to, 'discos', `${extId}-${name.replace(/[\\/:*?"<>|]/g, '_')}`, ...inside);
    } else continue;
    if (e.d) fs.mkdirSync(dest, { recursive: true });
    else await restoreFile(repo, e, dest);
    onFile?.(e.p);
    count++;
  }
  return count;
}
