import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { AppError } from '../../errors/app-error.ts';
import type { PasswordHasher } from '../../lib/password-hasher.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import { systemRunner, type Runner } from '../disks/disks.inventory.ts';

/** Prefixo dos nomes iSCSI criados pelo meu-cloud (os outros alvos do servidor não se mexem). */
export const IQN_PREFIX = 'iqn.2026-11.pt.meucloud:';
/** Onde o targetcli guarda a configuração (JSON, só root lê). */
export const SAVECONFIG = '/etc/rtslib-fb-target/saveconfig.json';

export const GAME_DISK_NAME_RE = /^[a-z][a-z0-9]{2,23}$/;
/** Nome iSCSI do PC (Windows: "iqn.1991-05.com.microsoft:o-meu-pc"). */
export const INITIATOR_RE =
  /^(iqn\.\d{4}-\d{2}\.[a-z0-9][a-z0-9.-]*(:[\x21-\x7e]+)?|eui\.[0-9a-f]{16})$/;

/** Um disco de jogos. */
export interface GameDisk {
  name: string;
  /** Nome iSCSI do disco (o PC liga-se a este). */
  target: string;
  /** zvol (pool/nome) ou ficheiro. */
  backing: { kind: 'zvol' | 'file'; path: string };
  sizeBytes: number | null;
  /** O único PC autorizado. */
  initiator: string | null;
  chapUser: string | null;
  /** Há um PC ligado agora. */
  connected: boolean;
}

export interface GameDiskOverview {
  platform: NodeJS.Platform;
  /** Linux com o targetcli instalado. */
  supported: boolean;
  /** Porque não é suportado: 'platform' (Windows/macOS) ou 'targetcli' (falta instalar). */
  reason: 'platform' | 'targetcli' | null;
  privileged: boolean;
  disks: GameDisk[];
  /** Conjuntos ZFS onde se pode criar o disco (volume ZFS). */
  pools: string[];
  /** Endereços deste servidor na rede (para o PC se ligar). */
  addresses: string[];
}

interface SaveConfig {
  storage_objects?: { name: string; plugin: string; dev?: string; size?: number }[];
  targets?: {
    wwn: string;
    tpgs?: {
      luns?: { storage_object: string }[];
      node_acls?: { node_wwn: string; chap_userid?: string; chap_password?: string }[];
    }[];
  }[];
}

/** Lê o saveconfig.json do targetcli e fica com os discos de jogos do meu-cloud. */
export function parseSaveConfig(text: string): Omit<GameDisk, 'connected'>[] {
  const cfg = JSON.parse(text) as SaveConfig;
  const objects = new Map(
    (cfg.storage_objects ?? []).map((o) => [`/backstores/${o.plugin}/${o.name}`, o]),
  );
  const disks: Omit<GameDisk, 'connected'>[] = [];
  for (const t of cfg.targets ?? []) {
    if (!t.wwn.startsWith(IQN_PREFIX)) continue;
    const tpg = t.tpgs?.[0];
    const obj = objects.get(tpg?.luns?.[0]?.storage_object ?? '');
    const acl = tpg?.node_acls?.[0];
    const dev = obj?.dev ?? '';
    const zvol = dev.startsWith('/dev/zvol/');
    disks.push({
      name: t.wwn.slice(IQN_PREFIX.length),
      target: t.wwn,
      backing: { kind: zvol ? 'zvol' : 'file', path: zvol ? dev.slice('/dev/zvol/'.length) : dev },
      sizeBytes: obj?.size ?? null,
      initiator: acl?.node_wwn ?? null,
      chapUser: acl?.chap_userid ?? null,
    });
  }
  return disks;
}

/** Password CHAP: o Windows exige 12 a 16 caracteres. Sem letras parecidas (0/O, 1/l). */
export function chapSecret(): string {
  const alphabet = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  return Array.from(crypto.randomBytes(16), (b) => alphabet[b % alphabet.length]).join('');
}

/** Os comandos para criar um disco de jogos (função pura: testável sem tocar em nada). */
export function createSteps(input: {
  name: string;
  sizeGb: number;
  backing: { kind: 'zvol'; pool: string } | { kind: 'file'; dir: string };
  initiator: string;
  secret: string;
}): { cmd: string; args: string[] }[] {
  const { name, sizeGb, initiator, secret } = input;
  const iqn = `${IQN_PREFIX}${name}`;
  const tc = (...args: string[]) => ({ cmd: 'targetcli', args });
  const steps: { cmd: string; args: string[] }[] = [];
  let backstore: string;
  if (input.backing.kind === 'zvol') {
    const vol = `${input.backing.pool}/${name}`;
    steps.push({ cmd: 'zfs', args: ['create', '-V', `${sizeGb}G`, '-o', 'volblocksize=64K', vol] });
    steps.push(tc('/backstores/block', 'create', `name=${name}`, `dev=/dev/zvol/${vol}`));
    backstore = `/backstores/block/${name}`;
  } else {
    const file = path.posix.join(input.backing.dir, `${name}.img`);
    steps.push(
      tc(
        '/backstores/fileio',
        'create',
        `name=${name}`,
        `file_or_dev=${file}`,
        `size=${sizeGb}G`,
        'sparse=true',
      ),
    );
    backstore = `/backstores/fileio/${name}`;
  }
  steps.push(tc('/iscsi', 'create', iqn));
  steps.push(tc(`/iscsi/${iqn}/tpg1/luns`, 'create', backstore));
  steps.push(tc(`/iscsi/${iqn}/tpg1/acls`, 'create', initiator));
  steps.push(
    tc(
      `/iscsi/${iqn}/tpg1/acls/${initiator}`,
      'set',
      'auth',
      `userid=${name}`,
      `password=${secret}`,
    ),
  );
  steps.push(tc(`/iscsi/${iqn}/tpg1`, 'set', 'attribute', 'authentication=1'));
  steps.push(tc('saveconfig'));
  return steps;
}

interface GameDiskDeps {
  users: UsersRepository;
  hasher: PasswordHasher;
  runner?: Runner;
  platform?: NodeJS.Platform;
  privileged?: () => Promise<boolean>;
  saveConfigFile?: string;
  /** Pasta do configfs (para saber se o PC está ligado). */
  configfs?: string;
}

/**
 * Disco de jogos: um disco no servidor que o PC vê como local pela rede (iSCSI), para instalar
 * jogos. Só em Linux (targetcli/LIO). Um PC autorizado por disco, com password CHAP.
 */
export class GameDiskService {
  private readonly deps: GameDiskDeps;
  private readonly runner: Runner;
  private readonly platform: NodeJS.Platform;

  constructor(deps: GameDiskDeps) {
    this.deps = deps;
    this.runner = deps.runner ?? systemRunner;
    this.platform = deps.platform ?? process.platform;
  }

  private async privileged(): Promise<boolean> {
    if (this.deps.privileged) return this.deps.privileged();
    return process.getuid?.() === 0;
  }

  private async hasTargetcli(): Promise<boolean> {
    try {
      await this.runner('targetcli', ['version']);
      return true;
    } catch (err) {
      return (err as NodeJS.ErrnoException).code !== 'ENOENT';
    }
  }

  private readConfig(): Omit<GameDisk, 'connected'>[] {
    try {
      return parseSaveConfig(fs.readFileSync(this.deps.saveConfigFile ?? SAVECONFIG, 'utf8'));
    } catch {
      return [];
    }
  }

  private connected(target: string, initiator: string | null): boolean {
    if (!initiator) return false;
    const info = path.join(
      this.deps.configfs ?? '/sys/kernel/config/target/iscsi',
      target,
      'tpgt_1',
      'acls',
      initiator,
      'info',
    );
    try {
      return !/No active iSCSI Session/i.test(fs.readFileSync(info, 'utf8'));
    } catch {
      return false;
    }
  }

  /** Endereços IPv4 desta máquina (sem o próprio computador). */
  addresses(): string[] {
    return Object.values(os.networkInterfaces())
      .flat()
      .filter((a): a is os.NetworkInterfaceInfo => !!a && a.family === 'IPv4' && !a.internal)
      .map((a) => a.address);
  }

  async overview(): Promise<GameDiskOverview> {
    const base = { platform: this.platform, addresses: this.addresses() };
    if (this.platform !== 'linux') {
      return {
        ...base,
        supported: false,
        reason: 'platform',
        privileged: false,
        disks: [],
        pools: [],
      };
    }
    const [privileged, targetcli, pools] = await Promise.all([
      this.privileged(),
      this.hasTargetcli(),
      this.runner('zpool', ['list', '-H', '-o', 'name']).then(
        ({ stdout }) =>
          stdout
            .split('\n')
            .map((l) => l.trim())
            .filter(Boolean),
        () => [] as string[],
      ),
    ]);
    const disks = this.readConfig().map((d) => ({
      ...d,
      connected: this.connected(d.target, d.initiator),
    }));
    return {
      ...base,
      supported: targetcli,
      reason: targetcli ? null : 'targetcli',
      privileged,
      disks,
      pools,
    };
  }

  private async ready(): Promise<void> {
    if (this.platform !== 'linux') throw new AppError('GAMEDISK_UNSUPPORTED');
    if (!(await this.hasTargetcli())) throw new AppError('GAMEDISK_UNSUPPORTED');
    if (!(await this.privileged())) throw new AppError('DISKS_NOT_PRIVILEGED');
  }

  /** Cria um disco de jogos. Devolve as instruções para o PC (com a password CHAP, só agora). */
  async create(input: {
    name: string;
    sizeGb: number;
    backing: { kind: 'zvol'; pool: string } | { kind: 'file'; dir: string };
    initiator: string;
  }): Promise<{ disk: GameDisk; secret: string; addresses: string[] }> {
    await this.ready();
    const name = input.name.trim();
    if (!GAME_DISK_NAME_RE.test(name)) throw new AppError('DISKS_INVALID_NAME');
    const initiator = input.initiator.trim().toLowerCase();
    if (!INITIATOR_RE.test(initiator)) throw new AppError('GAMEDISK_INVALID_INITIATOR');
    if (input.backing.kind === 'file' && !path.posix.isAbsolute(input.backing.dir)) {
      throw new AppError('GAMEDISK_INVALID_LOCATION');
    }
    if (
      input.backing.kind === 'zvol' &&
      !/^[A-Za-z0-9][A-Za-z0-9_.:/-]*$/.test(input.backing.pool)
    ) {
      throw new AppError('GAMEDISK_INVALID_LOCATION');
    }
    if (this.readConfig().some((d) => d.name === name)) throw new AppError('GAMEDISK_EXISTS');
    if (input.backing.kind === 'file') fs.mkdirSync(input.backing.dir, { recursive: true });
    const secret = chapSecret();
    for (const step of createSteps({ ...input, name, initiator, secret })) {
      try {
        await this.runner(step.cmd, step.args);
      } catch (err) {
        const e = err as { stderr?: string; message?: string };
        throw new AppError('GAMEDISK_FAILED', {
          params: { reason: (e.stderr?.trim() || e.message || String(err)).slice(0, 300) },
        });
      }
    }
    const disk = this.readConfig().find((d) => d.name === name);
    if (!disk) throw new AppError('GAMEDISK_FAILED', { params: { reason: 'saveconfig' } });
    return { disk: { ...disk, connected: false }, secret, addresses: this.addresses() };
  }

  /** Apaga um disco de jogos e TUDO o que lá está (password do admin e nome escrito). */
  async remove(input: {
    name: string;
    confirmName: string;
    password: string;
    userId: number;
  }): Promise<void> {
    await this.ready();
    const disk = this.readConfig().find((d) => d.name === input.name);
    if (!disk) throw new AppError('GAMEDISK_NOT_FOUND');
    if (input.confirmName.trim() !== disk.name) throw new AppError('DISKS_CONFIRM_MISMATCH');
    const user = this.deps.users.findById(input.userId);
    if (!user || !(await this.deps.hasher.verify(input.password, user.passwordHash))) {
      throw new AppError('DISKS_WRONG_PASSWORD');
    }
    if (this.connected(disk.target, disk.initiator)) throw new AppError('GAMEDISK_IN_USE');
    const kind = disk.backing.kind === 'zvol' ? 'block' : 'fileio';
    await this.runner('targetcli', ['/iscsi', 'delete', disk.target]);
    await this.runner('targetcli', [`/backstores/${kind}`, 'delete', disk.name]);
    await this.runner('targetcli', ['saveconfig']);
    if (disk.backing.kind === 'zvol') await this.runner('zfs', ['destroy', disk.backing.path]);
    else fs.rmSync(disk.backing.path, { force: true });
  }
}
