import fs from 'node:fs';
import fsp from 'node:fs/promises';
import type { Database } from '../../database/database.ts';
import {
  DEFAULT_LANGUAGE,
  LANGUAGES,
  t,
  type Language,
  type MessageKey,
  type MessageParams,
} from '../../i18n/i18n.ts';
import type { Mailer } from '../../lib/mailer.ts';
import type { StorageLayout } from '../../storage/storage-layout.ts';
import type { ExternalFoldersService } from '../external/external.service.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import type {
  DiskHealth,
  DiskSource,
  HealthProbes,
  HealthStatus,
  PoolHealth,
} from './health.probes.ts';

/** Thresholds that trigger alerts. */
export const LIMITS = {
  spaceWarningPercent: 10, // less than 10% free: warning
  spaceCriticalPercent: 5, // less than 5% free: critical
  poolWarningPercent: 80, // ZFS slows down above 80% full
  poolCriticalPercent: 90,
  wearWarningPercent: 90,
  hotCelsius: 60,
} as const;

/** Space on a disk where meu-cloud stores data (storage or a disk folder). */
export interface SpaceHealth {
  name: string;
  path: string;
  totalBytes: number;
  freeBytes: number;
  status: HealthStatus;
}

/** A problem found during a check. `key` identifies it across checks. */
export interface Problem {
  key: string;
  severity: 'warning' | 'critical';
  messageKey: MessageKey;
  params: MessageParams;
}

export interface HealthAlert {
  id: number;
  key: string;
  severity: 'warning' | 'critical';
  message: string;
  firstSeen: string;
  lastSeen: string;
  resolvedAt: string | null;
}

/** What the last check saw. */
export interface HealthSnapshot {
  checkedAt: string;
  source: DiskSource;
  storageAvailable: boolean;
  disks: DiskHealth[];
  pools: PoolHealth[];
  space: SpaceHealth[];
}

interface AlertRow {
  id: number;
  key: string;
  severity: 'warning' | 'critical';
  message_key: string;
  params: string;
  first_seen: string;
  last_seen: string;
  resolved_at: string | null;
}

/** "12.3 GB": human-readable sizes for messages. */
export function formatBytes(bytes: number): string {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes;
  let unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  return `${unit === 0 ? value : value.toFixed(1)} ${units[unit]}`;
}

const RANK: Record<HealthStatus, number> = { unknown: 0, ok: 1, warning: 2, critical: 3 };

/** The worse of two states. */
export function worst(a: HealthStatus, b: HealthStatus): HealthStatus {
  return RANK[a] >= RANK[b] ? a : b;
}

/** Free-space status, by threshold. */
export function spaceStatus(totalBytes: number, freeBytes: number): HealthStatus {
  if (totalBytes <= 0) return 'unknown';
  const percent = (freeBytes / totalBytes) * 100;
  if (percent < LIMITS.spaceCriticalPercent) return 'critical';
  if (percent < LIMITS.spaceWarningPercent) return 'warning';
  return 'ok';
}

/** The problems from a check (pure function: easy to test). */
export function findProblems(snapshot: Omit<HealthSnapshot, 'checkedAt'>): Problem[] {
  const problems: Problem[] = [];
  if (!snapshot.storageAvailable) {
    problems.push({
      key: 'storage',
      severity: 'critical',
      messageKey: 'health.alert.storageUnavailable',
      params: {},
    });
  }
  for (const s of snapshot.space) {
    if (s.status !== 'warning' && s.status !== 'critical') continue;
    problems.push({
      key: `space:${s.path}`,
      severity: s.status,
      messageKey: 'health.alert.spaceLow',
      params: {
        name: s.name,
        free: formatBytes(s.freeBytes),
        percent: Math.floor((s.freeBytes / s.totalBytes) * 100),
      },
    });
  }
  for (const d of snapshot.disks) {
    const name = d.name;
    const id = d.serial ?? d.id;
    if (d.status === 'critical') {
      problems.push({
        key: `disk:${id}:failing`,
        severity: 'critical',
        messageKey: 'health.alert.diskFailing',
        params: { name },
      });
    } else if (d.status === 'warning') {
      problems.push({
        key: `disk:${id}:warning`,
        severity: 'warning',
        messageKey: 'health.alert.diskWarning',
        params: { name },
      });
    }
    if ((d.badSectors ?? 0) > 0) {
      problems.push({
        key: `disk:${id}:sectors`,
        severity: 'warning',
        messageKey: 'health.alert.diskSectors',
        params: { name, count: d.badSectors! },
      });
    }
    if ((d.wearPercent ?? 0) >= LIMITS.wearWarningPercent) {
      problems.push({
        key: `disk:${id}:wear`,
        severity: 'warning',
        messageKey: 'health.alert.diskWear',
        params: { name, percent: d.wearPercent! },
      });
    }
    if ((d.temperatureC ?? 0) >= LIMITS.hotCelsius) {
      problems.push({
        key: `disk:${id}:hot`,
        severity: 'warning',
        messageKey: 'health.alert.diskHot',
        params: { name, celsius: d.temperatureC! },
      });
    }
  }
  for (const p of snapshot.pools) {
    if (p.state !== 'ONLINE') {
      problems.push({
        key: `pool:${p.name}:state`,
        severity: 'critical',
        messageKey: 'health.alert.poolState',
        params: { name: p.name, state: p.state },
      });
    }
    if (p.capacityPercent >= LIMITS.poolWarningPercent) {
      problems.push({
        key: `pool:${p.name}:full`,
        severity: p.capacityPercent >= LIMITS.poolCriticalPercent ? 'critical' : 'warning',
        messageKey: 'health.alert.poolFull',
        params: { name: p.name, percent: p.capacityPercent },
      });
    }
  }
  return problems;
}

interface HealthDeps {
  db: Database;
  layout: StorageLayout;
  externals: ExternalFoldersService;
  users: UsersRepository;
  mailer: Mailer;
  probes: HealthProbes;
  /** Extra problems to include (e.g. failed backups). */
  extraProblems?: () => Problem[];
  log?: (err: unknown) => void;
}

/**
 * Disk health: periodically reads the disks (SMART), the ZFS pools and free space,
 * stores problems as alerts (one per problem, while it lasts) and notifies admins by
 * email when a new problem appears or a warning becomes critical.
 */
export class HealthService {
  private last: HealthSnapshot | null = null;
  private running: Promise<HealthSnapshot> | null = null;

  private readonly deps: HealthDeps;

  constructor(deps: HealthDeps) {
    this.deps = deps;
  }

  /** The last check (or `null` if none has run yet). */
  get snapshot(): HealthSnapshot | null {
    return this.last;
  }

  /** Checks now. If a check is already running, waits for it. */
  check(): Promise<HealthSnapshot> {
    this.running ??= this.runCheck().finally(() => {
      this.running = null;
    });
    return this.running;
  }

  private async runCheck(): Promise<HealthSnapshot> {
    const { layout, probes } = this.deps;
    const storageAvailable = layout.isAvailable();
    const [{ source, disks }, pools, space] = await Promise.all([
      probes.disks(),
      probes.pools(),
      this.readSpace(storageAvailable),
    ]);
    const base = { source, storageAvailable, disks, pools, space };
    const problems = [...findProblems(base), ...(this.deps.extraProblems?.() ?? [])];
    // Each disk's status also reflects problems the disk didn't flag itself
    // (e.g. bad sectors while SMART still says "PASSED").
    for (const d of disks) {
      const id = d.serial ?? d.id;
      for (const p of problems) {
        if (p.key.startsWith(`disk:${id}:`)) d.status = worst(d.status, p.severity);
      }
    }
    const snapshot: HealthSnapshot = { checkedAt: new Date().toISOString(), ...base };
    const fresh = this.record(problems, snapshot.checkedAt);
    this.last = snapshot;
    if (fresh.length > 0) await this.notify(fresh);
    return snapshot;
  }

  /** Space on the storage disk and on the disks of attached folders (each disk once). */
  private async readSpace(storageAvailable: boolean): Promise<SpaceHealth[]> {
    const targets: { name: string; path: string }[] = [];
    if (storageAvailable) targets.push({ name: 'meu-cloud', path: this.deps.layout.root });
    for (const f of this.deps.externals.list()) {
      if (f.available) targets.push({ name: f.name, path: f.path });
    }
    const seen = new Set<number>();
    const space: SpaceHealth[] = [];
    for (const target of targets) {
      try {
        const dev = fs.statSync(target.path).dev;
        if (seen.has(dev)) continue;
        seen.add(dev);
        const stats = await fsp.statfs(target.path);
        const totalBytes = stats.blocks * stats.bsize;
        const freeBytes = stats.bavail * stats.bsize;
        space.push({
          ...target,
          totalBytes,
          freeBytes,
          status: spaceStatus(totalBytes, freeBytes),
        });
      } catch {
        // Folder that disappeared in the meantime: the attached folder already shows "unavailable".
      }
    }
    return space;
  }

  /**
   * Stores the problems: new ones become active, ongoing ones get their date updated, those that
   * disappeared are resolved. Returns the ones worth an email (new or worsened).
   */
  private record(problems: Problem[], now: string): Problem[] {
    const { db } = this.deps;
    const active = new Map(
      (
        db
          .prepare('SELECT * FROM health_alerts WHERE resolved_at IS NULL')
          .all() as unknown as AlertRow[]
      ).map((r) => [r.key, r]),
    );
    const fresh: Problem[] = [];
    db.exec('BEGIN');
    try {
      for (const p of problems) {
        const existing = active.get(p.key);
        active.delete(p.key);
        if (!existing) {
          db.prepare(
            `INSERT INTO health_alerts (key, severity, message_key, params, first_seen, last_seen)
             VALUES (?, ?, ?, ?, ?, ?)`,
          ).run(p.key, p.severity, p.messageKey, JSON.stringify(p.params), now, now);
          fresh.push(p);
        } else {
          if (existing.severity === 'warning' && p.severity === 'critical') fresh.push(p);
          db.prepare(
            'UPDATE health_alerts SET severity = ?, message_key = ?, params = ?, last_seen = ? WHERE id = ?',
          ).run(p.severity, p.messageKey, JSON.stringify(p.params), now, existing.id);
        }
      }
      for (const gone of active.values()) {
        db.prepare('UPDATE health_alerts SET resolved_at = ? WHERE id = ?').run(now, gone.id);
      }
      db.exec('COMMIT');
    } catch (err) {
      db.exec('ROLLBACK');
      throw err;
    }
    return fresh;
  }

  /** Emails admins who have an email set. A send failure doesn't spoil the check. */
  private async notify(problems: Problem[]): Promise<void> {
    const admins = this.deps.users.list().filter((u) => u.role === 'admin' && u.email);
    for (const admin of admins) {
      // Each admin receives it in their app language.
      const lang: Language = LANGUAGES.includes(admin.language as Language)
        ? (admin.language as Language)
        : DEFAULT_LANGUAGE;
      const lines = problems.map((p) => `- ${t(lang, p.messageKey, p.params)}`);
      const text = [
        t(lang, 'health.email.intro'),
        '',
        ...lines,
        '',
        t(lang, 'health.email.footer'),
      ].join('\n');
      try {
        await this.deps.mailer.send({
          to: admin.email!,
          subject: t(lang, 'health.email.subject'),
          text,
        });
      } catch (err) {
        this.deps.log?.(err);
      }
    }
  }

  /** Active alerts and the 20 most recently resolved, with the message in the requested language. */
  alerts(lang: Language): { active: HealthAlert[]; resolved: HealthAlert[] } {
    const { db } = this.deps;
    const view = (r: AlertRow): HealthAlert => ({
      id: r.id,
      key: r.key,
      severity: r.severity,
      message: t(lang, r.message_key as MessageKey, JSON.parse(r.params) as MessageParams),
      firstSeen: r.first_seen,
      lastSeen: r.last_seen,
      resolvedAt: r.resolved_at,
    });
    const active = db
      .prepare(
        `SELECT * FROM health_alerts WHERE resolved_at IS NULL
         ORDER BY severity = 'critical' DESC, first_seen DESC`,
      )
      .all() as unknown as AlertRow[];
    const resolved = db
      .prepare(
        'SELECT * FROM health_alerts WHERE resolved_at IS NOT NULL ORDER BY resolved_at DESC LIMIT 20',
      )
      .all() as unknown as AlertRow[];
    return { active: active.map(view), resolved: resolved.map(view) };
  }

  /** How many alerts are active (for the warning in the app). */
  counts(): { warning: number; critical: number } {
    const rows = this.deps.db
      .prepare(
        'SELECT severity, COUNT(*) AS n FROM health_alerts WHERE resolved_at IS NULL GROUP BY severity',
      )
      .all() as { severity: 'warning' | 'critical'; n: number }[];
    const counts = { warning: 0, critical: 0 };
    for (const r of rows) counts[r.severity] = r.n;
    return counts;
  }
}
