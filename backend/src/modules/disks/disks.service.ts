import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import { DEFAULT_FOLDER } from '../../storage/disks.ts';
import type { MigrationService } from '../storage/migration.service.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import {
  diskIdentity,
  parseLsblk,
  parseMacDisks,
  parseWindowsDisks,
  systemRunner,
  WINDOWS_DISKS_SCRIPT,
  type PhysicalDisk,
  type Runner,
} from './disks.inventory.ts';
import {
  parseWindowsPool,
  parseZpoolStatus,
  parseAppleRaidList,
  replaceSteps,
  windowsPoolScript,
  type PoolDetail,
} from './disks.repair.ts';
import {
  availableLayouts,
  capacity,
  createSteps,
  describeStep,
  mountFor,
  validPoolName,
  type PoolLayout,
  type Step,
} from './disks.layouts.ts';

/** An existing disk pool (ZFS pool, storage space, AppleRAID). */
export interface ExistingPool {
  name: string;
  health: string;
  sizeBytes: number | null;
  mount: string | null;
}

export interface DisksOverview {
  platform: NodeJS.Platform;
  /** The server runs as administrator/root (required to create pools). */
  privileged: boolean;
  /** A tool is missing (e.g. ZFS on Linux). */
  missingTool: string | null;
  disks: PhysicalDisk[];
  pools: ExistingPool[];
}

export interface PoolPlan {
  planId: string;
  name: string;
  layout: PoolLayout;
  disks: PhysicalDisk[];
  usableBytes: number;
  tolerates: number;
  /** The exact commands that will run. */
  commands: string[];
  mount: string | null;
  expiresAt: string;
}

interface StoredPlan extends PoolPlan {
  identities: string[];
  /** Disk replacement: the commands already built (creation builds them when executing). */
  steps?: Step[];
}

export interface PoolJob {
  /** create = new pool; replace = swap a disk. */
  kind: 'create' | 'replace';
  state: 'running' | 'done' | 'error';
  name: string;
  log: { label: string; command: string; ok: boolean; output: string }[];
  /** Where it was mounted (when it succeeded). */
  mount: string | null;
  error: string | null;
}

const PLAN_TTL_MS = 10 * 60_000;

function describe(err: unknown): string {
  const e = err as { stderr?: string; message?: string };
  return (e.stderr?.trim() || e.message || String(err)).slice(0, 1000);
}

interface DisksDeps {
  users: UsersRepository;
  hasher: PasswordHasher;
  migration: MigrationService;
  runner?: Runner;
  platform?: NodeJS.Platform;
  /** For tests: whether the server is admin (otherwise asks the system). */
  privileged?: () => Promise<boolean>;
  /** Linux: /dev/disk/by-id → stable path for each disk. */
  byIdDir?: string;
}

/**
 * Disks and redundancy from the app: lists physical disks and creates pools (single disk, mirror,
 * parity) with the system's own tooling — ZFS on Linux, Storage Spaces on Windows,
 * AppleRAID on macOS.
 *
 * It erases disks, so the rules live here and not just in the app: never the system disk nor
 * disks that are mounted or in other pools; disks with data only if the admin ticks them one by one;
 * a plan with an expiry and each disk's serial number; the admin password and the pool
 * name typed by hand; and the disk must be the SAME one at the moment of erasing.
 */
export class DisksService {
  private readonly deps: DisksDeps;
  private readonly runner: Runner;
  private readonly platform: NodeJS.Platform;
  private readonly plans = new Map<string, StoredPlan>();
  private job: PoolJob | null = null;

  constructor(deps: DisksDeps) {
    this.deps = deps;
    this.runner = deps.runner ?? systemRunner;
    this.platform = deps.platform ?? process.platform;
  }

  get status(): PoolJob | null {
    return this.job ? { ...this.job, log: [...this.job.log] } : null;
  }

  // ------------------------------------------------------------ read

  async privileged(): Promise<boolean> {
    if (this.deps.privileged) return this.deps.privileged();
    if (this.platform === 'win32') {
      try {
        await this.runner('net', ['session']);
        return true;
      } catch {
        return false;
      }
    }
    return process.getuid?.() === 0;
  }

  private byId(): Map<string, string> {
    const map = new Map<string, string>();
    const dir = this.deps.byIdDir ?? '/dev/disk/by-id';
    try {
      for (const name of fs.readdirSync(dir)) {
        // Partitions (-partN) and "wwn-" names are skipped: we want one readable name per disk.
        if (/-part\d+$/.test(name) || name.startsWith('wwn-')) continue;
        const real = fs.realpathSync(path.join(dir, name));
        if (!map.has(real)) map.set(real, path.join(dir, name));
      }
    } catch {
      // no /dev/disk/by-id: use /dev/sdX
    }
    return map;
  }

  /** This machine's physical disks. */
  async inventory(): Promise<PhysicalDisk[]> {
    const run = this.runner;
    switch (this.platform) {
      case 'linux': {
        const { stdout } = await run('lsblk', [
          '-J',
          '-b',
          '-o',
          'NAME,PATH,SIZE,TYPE,MODEL,SERIAL,TRAN,ROTA,MOUNTPOINT,FSTYPE,LABEL',
        ]);
        return parseLsblk(stdout, this.byId());
      }
      case 'win32': {
        const { stdout } = await run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          WINDOWS_DISKS_SCRIPT,
        ]);
        return parseWindowsDisks(stdout);
      }
      case 'darwin': {
        const toJson = async (plist: string) =>
          (await run('plutil', ['-convert', 'json', '-o', '-', '-'], plist)).stdout;
        const list = await toJson((await run('diskutil', ['list', '-plist', 'physical'])).stdout);
        const ids = (JSON.parse(list) as { WholeDisks?: string[] }).WholeDisks ?? [];
        const infos = new Map<string, string>();
        for (const id of ids) {
          infos.set(id, await toJson((await run('diskutil', ['info', '-plist', id])).stdout));
        }
        return parseMacDisks(list, infos);
      }
      default:
        return [];
    }
  }

  /** The existing pools. Failures (missing tool) yield an empty list. */
  async pools(): Promise<ExistingPool[]> {
    const run = this.runner;
    try {
      if (this.platform === 'linux') {
        const { stdout } = await run('zpool', ['list', '-H', '-p', '-o', 'name,size,health']);
        const pools: ExistingPool[] = [];
        for (const line of stdout.split('\n')) {
          const [name, size, health] = line.trim().split('\t');
          if (!name) continue;
          let mount: string | null = null;
          try {
            mount =
              (await run('zfs', ['get', '-H', '-o', 'value', 'mountpoint', name])).stdout.trim() ||
              null;
          } catch {
            mount = null;
          }
          pools.push({ name, health: health ?? '?', sizeBytes: Number(size) || null, mount });
        }
        return pools;
      }
      if (this.platform === 'win32') {
        const { stdout } = await run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "$ErrorActionPreference='SilentlyContinue'; @(Get-VirtualDisk | ForEach-Object { $v = $_ | Get-Disk | Get-Partition | Get-Volume | Where-Object DriveLetter | Select-Object -First 1; [pscustomobject]@{ Name = $_.FriendlyName; Health = [string]$_.HealthStatus; Size = $_.Size; Letter = [string]$v.DriveLetter } }) | ConvertTo-Json -Compress",
        ]);
        const raw = stdout.trim() ? (JSON.parse(stdout) as unknown) : [];
        const list = (Array.isArray(raw) ? raw : [raw]) as {
          Name: string;
          Health: string;
          Size: number;
          Letter?: string;
        }[];
        return list.map((v) => ({
          name: v.Name,
          health: v.Health,
          sizeBytes: v.Size ?? null,
          mount: v.Letter ? `${v.Letter}:\\` : null,
        }));
      }
      if (this.platform === 'darwin') {
        const { stdout } = await run('diskutil', ['appleRAID', 'list']);
        const pools: ExistingPool[] = [];
        let current: ExistingPool | null = null;
        for (const line of stdout.split('\n')) {
          const [key, ...rest] = line.split(':');
          const value = rest.join(':').trim();
          if (key?.trim() === 'Name') {
            current = { name: value, health: '?', sizeBytes: null, mount: `/Volumes/${value}` };
            pools.push(current);
          } else if (current && key?.trim() === 'Status') {
            current.health = value;
          }
        }
        return pools;
      }
    } catch {
      return [];
    }
    return [];
  }

  /** Missing tool for creating pools (ZFS isn't installed by default on Linux). */
  private async missingTool(): Promise<string | null> {
    if (this.platform !== 'linux') return null;
    try {
      await this.runner('zpool', ['version']);
      return null;
    } catch (err) {
      return (err as NodeJS.ErrnoException).code === 'ENOENT' ? 'zfs' : null;
    }
  }

  async overview(): Promise<DisksOverview> {
    const [privileged, missingTool, disks, pools] = await Promise.all([
      this.privileged(),
      this.missingTool(),
      this.inventory(),
      this.pools(),
    ]);
    return { platform: this.platform, privileged, missingTool, disks, pools };
  }

  // ------------------------------------------------------------ plan and create

  /**
   * Validates the selection and returns the plan: usable space, how many disks can fail and the
   * exact commands. Nothing is erased here.
   */
  async plan(input: {
    diskIds: string[];
    layout: PoolLayout;
    name: string;
    /** Disks with data that the admin ticked, one by one, as "may erase". */
    wipe: string[];
  }): Promise<PoolPlan> {
    const name = input.name.trim();
    if (!validPoolName(name)) throw new AppError('DISKS_INVALID_NAME');
    const ids = [...new Set(input.diskIds)];
    if (ids.length === 0) throw new AppError('DISKS_INVALID_CHOICE');
    if (!availableLayouts(this.platform, ids.length).includes(input.layout)) {
      throw new AppError('DISKS_INVALID_CHOICE');
    }
    const all = await this.inventory();
    const chosen = ids.map((id) => all.find((d) => d.id === id));
    if (chosen.some((d) => !d)) throw new AppError('DISKS_CHANGED');
    for (const d of chosen as PhysicalDisk[]) {
      if (d.blocked) throw new AppError('DISKS_NOT_ALLOWED', { params: { disk: d.model } });
      if (d.hasData && !input.wipe.includes(d.id)) {
        throw new AppError('DISKS_HAS_DATA', { params: { disk: d.model } });
      }
    }
    const disks = chosen as PhysicalDisk[];
    const { usableBytes, tolerates } = capacity(
      this.platform,
      input.layout,
      disks.map((d) => d.sizeBytes),
    );
    const steps = createSteps(this.platform, input.layout, disks, name);
    const planId = crypto.randomBytes(16).toString('hex');
    const plan: StoredPlan = {
      planId,
      name,
      layout: input.layout,
      disks,
      usableBytes,
      tolerates,
      commands: steps.map(describeStep),
      mount: mountFor(this.platform, name),
      expiresAt: new Date(Date.now() + PLAN_TTL_MS).toISOString(),
      identities: disks.map(diskIdentity),
    };
    // Only one plan at a time: a new one cancels the previous ones.
    this.plans.clear();
    this.plans.set(planId, plan);
    const { identities: _identities, ...view } = plan;
    void _identities;
    return view;
  }

  /**
   * Creates the pool (erases the disks). Requires a still-valid plan, the name typed by hand, the
   * admin password, and that each disk is still the same (model, serial number, size).
   */
  async create(input: {
    planId: string;
    confirmName: string;
    password: string;
    userId: number;
  }): Promise<PoolJob> {
    if (this.job?.state === 'running') throw new AppError('DISKS_BUSY');
    const plan = this.plans.get(input.planId);
    if (!plan || Date.parse(plan.expiresAt) < Date.now()) throw new AppError('DISKS_PLAN_EXPIRED');
    if (input.confirmName.trim() !== plan.name) throw new AppError('DISKS_CONFIRM_MISMATCH');
    const user = this.deps.users.findById(input.userId);
    if (!user || !(await this.deps.hasher.verify(input.password, user.passwordHash))) {
      throw new AppError('DISKS_WRONG_PASSWORD');
    }
    if (!(await this.privileged())) throw new AppError('DISKS_NOT_PRIVILEGED');
    // Are the disks still the same? (moved to another port, unplugged, mounted in the meantime...)
    const now = await this.inventory();
    for (const [i, identity] of plan.identities.entries()) {
      const disk = now.find((d) => diskIdentity(d) === identity);
      if (!disk) throw new AppError('DISKS_CHANGED');
      if (disk.blocked) throw new AppError('DISKS_NOT_ALLOWED', { params: { disk: disk.model } });
      if (disk.hasData && !plan.disks[i]!.hasData) throw new AppError('DISKS_CHANGED');
    }
    this.plans.delete(plan.planId);
    const steps = plan.steps ?? createSteps(this.platform, plan.layout, plan.disks, plan.name);
    this.job = {
      kind: plan.steps ? 'replace' : 'create',
      state: 'running',
      name: plan.name,
      log: [],
      mount: null,
      error: null,
    };
    void this.execute(this.job, steps, plan.name);
    return this.status!;
  }

  // ------------------------------------------------------------ replace a disk

  /** A pool's disks and any rebuild in progress. */
  async poolDetail(name: string): Promise<PoolDetail> {
    if (!(await this.pools()).some((p) => p.name === name))
      throw new AppError('DISKS_POOL_NOT_FOUND');
    if (this.platform === 'linux') {
      return parseZpoolStatus((await this.runner('zpool', ['status', '-P', name])).stdout);
    }
    if (this.platform === 'win32') {
      const { stdout } = await this.runner('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        windowsPoolScript(name),
      ]);
      return parseWindowsPool(name, stdout);
    }
    if (this.platform === 'darwin') {
      return parseAppleRaidList(
        (await this.runner('diskutil', ['appleRAID', 'list', name])).stdout,
      );
    }
    throw new AppError('DISKS_INVALID_CHOICE');
  }

  /**
   * Plan to replace [member] (failed or not) with a free disk. Uses the same flow as
   * creation: afterwards, `create` with the typed pool name and the password.
   */
  async planReplace(input: {
    pool: string;
    member: string;
    newDiskId: string;
    wipe: boolean;
  }): Promise<PoolPlan> {
    const detail = await this.poolDetail(input.pool);
    const member = detail.members.find((m) => m.id === input.member);
    if (!member) throw new AppError('DISKS_CHANGED');
    const disk = (await this.inventory()).find((d) => d.id === input.newDiskId);
    if (!disk) throw new AppError('DISKS_CHANGED');
    if (disk.blocked) throw new AppError('DISKS_NOT_ALLOWED', { params: { disk: disk.model } });
    if (disk.hasData && !input.wipe)
      throw new AppError('DISKS_HAS_DATA', { params: { disk: disk.model } });
    const setId = 'setId' in detail ? (detail.setId as string | null) : null;
    const steps = replaceSteps(this.platform, input.pool, member, disk, setId);
    if (steps.length === 0) throw new AppError('DISKS_INVALID_CHOICE');
    const planId = crypto.randomBytes(16).toString('hex');
    const plan: StoredPlan = {
      planId,
      name: input.pool,
      layout: 'single',
      disks: [disk],
      usableBytes: 0,
      tolerates: 0,
      commands: steps.map(describeStep),
      mount: null,
      expiresAt: new Date(Date.now() + PLAN_TTL_MS).toISOString(),
      identities: [diskIdentity(disk)],
      steps,
    };
    this.plans.clear();
    this.plans.set(planId, plan);
    const { identities: _identities, steps: _steps, ...view } = plan;
    void _identities;
    void _steps;
    return view;
  }

  private async execute(job: PoolJob, steps: Step[], name: string): Promise<void> {
    for (const step of steps) {
      try {
        const { stdout, stderr } = await this.runner(step.cmd, step.args);
        job.log.push({
          label: step.label,
          command: describeStep(step),
          ok: true,
          output: `${stdout}${stderr}`.trim().slice(0, 2000),
        });
      } catch (err) {
        job.log.push({
          label: step.label,
          command: describeStep(step),
          ok: false,
          output: describe(err),
        });
        job.state = 'error';
        job.error = describe(err);
        return;
      }
    }
    if (job.kind === 'replace') {
      // The rebuild continues on its own in the system: the app follows it via the pool status.
      job.state = 'done';
      return;
    }
    try {
      job.mount = await this.findMount(name);
      job.state = 'done';
    } catch (err) {
      job.state = 'error';
      job.error = describe(err);
    }
  }

  /** Where the new pool ended up (on Windows, the letter the system picked). */
  private async findMount(name: string): Promise<string> {
    const known = mountFor(this.platform, name);
    if (known) return known;
    const { stdout } = await this.runner('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      `(Get-Volume -FileSystemLabel '${name}' | Select-Object -First 1).DriveLetter`,
    ]);
    const letter = stdout.trim();
    if (!/^[A-Z]$/i.test(letter)) throw new Error('não foi possível saber a letra do disco novo');
    return `${letter.toUpperCase()}:\\`;
  }

  dismiss(): void {
    if (this.job?.state !== 'running') this.job = null;
  }

  /** Moves meu-cloud onto the new pool (disk switch: copies and keeps the old one). */
  useForStorage(): ReturnType<MigrationService['start']> {
    const job = this.job;
    if (!job || job.state !== 'done' || !job.mount) throw new AppError('DISKS_PLAN_EXPIRED');
    return this.deps.migration.start(path.join(job.mount, DEFAULT_FOLDER));
  }
}
