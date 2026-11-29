import { spawn } from 'node:child_process';

/**
 * Corre um programa (com texto opcional na entrada) e devolve o que escreveu. Lança se o
 * programa sair com erro. Interface para os testes nunca tocarem em discos a sério.
 */
export type Runner = (
  cmd: string,
  args: string[],
  input?: string,
) => Promise<{ stdout: string; stderr: string }>;

export const systemRunner: Runner = (cmd, args, input) =>
  new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { windowsHide: true });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d: Buffer) => (stdout += d.toString()));
    child.stderr.on('data', (d: Buffer) => (stderr += d.toString()));
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve({ stdout, stderr });
      else
        reject(
          Object.assign(new Error(stderr.trim() || `${cmd} saiu com ${code}`), {
            stdout,
            stderr,
            code,
          }),
        );
    });
    if (input !== undefined) child.stdin.end(input);
    else child.stdin.end();
  });

/** Uma partição (ou volume) que já existe num disco. */
export interface PartitionInfo {
  name: string;
  sizeBytes: number;
  /** Sistema de ficheiros / tipo (ext4, ntfs, Apple_APFS, zfs_member, ...). */
  type: string | null;
  label: string | null;
  /** Onde está montada ("/", "D:\", "/Volumes/X"); `null` = não montada. */
  mount: string | null;
}

/** Porque é que um disco não se pode usar para um conjunto novo. */
export type DiskBlock = 'system' | 'mounted' | 'pool' | 'unsupported' | null;

/** Um disco físico. */
export interface PhysicalDisk {
  /** Identificador para os comandos: /dev/sdb, número do disco no Windows, disk2 no macOS. */
  id: string;
  /** Caminho estável (Linux: /dev/disk/by-id/...), usado no ZFS. */
  stableId: string;
  model: string;
  serial: string | null;
  sizeBytes: number;
  kind: 'hdd' | 'ssd' | 'nvme' | 'usb' | 'unknown';
  partitions: PartitionInfo[];
  /** Tem partições ou um sistema de ficheiros: apagá-lo perde o que lá está. */
  hasData: boolean;
  /** Se não for `null`, o disco NUNCA se pode escolher. */
  blocked: DiskBlock;
}

/** Identidade de um disco para confirmar que é o mesmo entre o plano e a criação. */
export function diskIdentity(
  d: Pick<PhysicalDisk, 'id' | 'serial' | 'sizeBytes' | 'model'>,
): string {
  return `${d.id}|${d.serial ?? ''}|${d.sizeBytes}|${d.model}`;
}

// ---------------------------------------------------------------- Linux (lsblk)

interface LsblkNode {
  name: string;
  path?: string;
  size: number | string;
  type: string;
  model?: string | null;
  serial?: string | null;
  tran?: string | null;
  rota?: boolean | string | null;
  mountpoint?: string | null;
  fstype?: string | null;
  label?: string | null;
  children?: LsblkNode[];
}

/** Montagens que querem dizer "é o disco do sistema". */
const SYSTEM_MOUNTS = /^(\/|\/boot(\/.*)?|\/usr|\/var|\[SWAP\])$/;

/** `lsblk -J -b -o NAME,PATH,SIZE,TYPE,MODEL,SERIAL,TRAN,ROTA,MOUNTPOINT,FSTYPE,LABEL`. */
export function parseLsblk(text: string, byId: Map<string, string> = new Map()): PhysicalDisk[] {
  const data = JSON.parse(text) as { blockdevices?: LsblkNode[] };
  const disks: PhysicalDisk[] = [];
  for (const node of data.blockdevices ?? []) {
    if (node.type !== 'disk' || /^(zram|loop|ram)/.test(node.name)) continue;
    const path = node.path ?? `/dev/${node.name}`;
    const all: LsblkNode[] = [];
    const visit = (n: LsblkNode) => {
      for (const c of n.children ?? []) {
        all.push(c);
        visit(c);
      }
    };
    visit(node);
    const partitions: PartitionInfo[] = all.map((c) => ({
      name: c.path ?? `/dev/${c.name}`,
      sizeBytes: Number(c.size),
      type: c.fstype ?? null,
      label: c.label ?? null,
      mount: c.mountpoint ?? null,
    }));
    const mounts = [node.mountpoint, ...all.map((c) => c.mountpoint)].filter((m): m is string =>
      Boolean(m),
    );
    const fstypes = [node.fstype, ...all.map((c) => c.fstype)].filter(Boolean);
    let blocked: DiskBlock = null;
    if (mounts.some((m) => SYSTEM_MOUNTS.test(m))) blocked = 'system';
    else if (mounts.length > 0) blocked = 'mounted';
    else if (fstypes.includes('zfs_member') || fstypes.includes('linux_raid_member'))
      blocked = 'pool';
    const rota = node.rota === true || node.rota === '1';
    let kind: PhysicalDisk['kind'] = 'unknown';
    if (node.tran === 'usb') kind = 'usb';
    else if (node.tran === 'nvme' || node.name.startsWith('nvme')) kind = 'nvme';
    else if (node.rota != null) kind = rota ? 'hdd' : 'ssd';
    disks.push({
      id: path,
      stableId: byId.get(path) ?? path,
      model: node.model?.trim() || node.name,
      serial: node.serial?.trim() || null,
      sizeBytes: Number(node.size),
      kind,
      partitions,
      hasData: all.length > 0 || Boolean(node.fstype),
      blocked,
    });
  }
  return disks;
}

// ---------------------------------------------------------------- Windows

/** Lista os discos com as partições (PowerShell, sem programas extra). */
export const WINDOWS_DISKS_SCRIPT = `
$ErrorActionPreference = 'SilentlyContinue'
$phys = @(Get-PhysicalDisk)
@(Get-Disk | ForEach-Object {
  $d = $_
  $p = $phys | Where-Object { $_.DeviceId -eq [string]$d.Number } | Select-Object -First 1
  $parts = @(Get-Partition -DiskNumber $d.Number | ForEach-Object {
    $v = $_ | Get-Volume
    [pscustomobject]@{ Number = $_.PartitionNumber; Size = $_.Size; Letter = [string]$_.DriveLetter;
      Type = [string]$_.Type; FileSystem = [string]$v.FileSystem; Label = [string]$v.FileSystemLabel }
  })
  [pscustomobject]@{ Number = $d.Number; Name = $d.FriendlyName; Serial = [string]$d.SerialNumber;
    Size = $d.Size; Bus = [string]$d.BusType; Media = [string]$p.MediaType; IsBoot = $d.IsBoot;
    IsSystem = $d.IsSystem; CanPool = $p.CanPool; Partitions = $parts }
}) | ConvertTo-Json -Depth 4 -Compress
`;

interface WinDisk {
  Number: number;
  Name?: string;
  Serial?: string;
  Size: number;
  Bus?: string;
  Media?: string;
  IsBoot?: boolean;
  IsSystem?: boolean;
  CanPool?: boolean;
  Partitions?: {
    Number: number;
    Size: number;
    Letter?: string;
    Type?: string;
    FileSystem?: string;
    Label?: string;
  }[];
}

export function parseWindowsDisks(text: string): PhysicalDisk[] {
  const trimmed = text.trim();
  if (!trimmed) return [];
  const raw = JSON.parse(trimmed) as WinDisk | WinDisk[];
  return (Array.isArray(raw) ? raw : [raw]).map((d) => {
    const parts = (d.Partitions ?? []).map((p) => {
      // O PowerShell dá o carácter nulo quando a partição não tem letra.
      const letter = (p.Letter ?? '').replace(/\0/g, '').trim();
      return {
        name: `Partição ${p.Number}`,
        sizeBytes: p.Size,
        type: p.FileSystem || p.Type || null,
        label: p.Label || null,
        mount: letter ? `${letter}:\\` : null,
      };
    });
    let blocked: DiskBlock = null;
    if (d.IsBoot || d.IsSystem) blocked = 'system';
    else if (parts.some((p) => p.mount)) blocked = 'mounted';
    const bus = (d.Bus ?? '').toLowerCase();
    const media = (d.Media ?? '').toLowerCase();
    let kind: PhysicalDisk['kind'] = 'unknown';
    if (bus === 'usb') kind = 'usb';
    else if (bus === 'nvme') kind = 'nvme';
    else if (media === 'ssd') kind = 'ssd';
    else if (media === 'hdd') kind = 'hdd';
    return {
      id: String(d.Number),
      stableId: String(d.Number),
      model: (d.Name ?? '').trim() || `Disco ${d.Number}`,
      serial: d.Serial?.trim() || null,
      sizeBytes: d.Size,
      kind,
      partitions: parts,
      hasData: parts.length > 0,
      blocked,
    };
  });
}

// ---------------------------------------------------------------- macOS (diskutil, em JSON via plutil)

interface MacPart {
  DeviceIdentifier: string;
  Size?: number;
  Content?: string;
  VolumeName?: string;
  MountPoint?: string;
}

interface MacDiskEntry extends MacPart {
  Partitions?: MacPart[];
  APFSVolumes?: MacPart[];
}

interface MacInfo {
  MediaName?: string;
  Internal?: boolean;
  SolidState?: boolean;
  BusProtocol?: string;
  Size?: number;
  TotalSize?: number;
}

/**
 * [list] = `diskutil list -plist physical` (em JSON); [infos] = `diskutil info -plist diskN`
 * (em JSON) de cada disco. Disco interno com APFS = disco do sistema (por cautela).
 */
export function parseMacDisks(list: string, infos: Map<string, string>): PhysicalDisk[] {
  const data = JSON.parse(list) as { AllDisksAndPartitions?: MacDiskEntry[] };
  const disks: PhysicalDisk[] = [];
  for (const entry of data.AllDisksAndPartitions ?? []) {
    const id = entry.DeviceIdentifier;
    const info = JSON.parse(infos.get(id) ?? '{}') as MacInfo;
    const parts = [...(entry.Partitions ?? []), ...(entry.APFSVolumes ?? [])]
      .filter((p) => p.Content !== 'EFI')
      .map((p) => ({
        name: p.DeviceIdentifier,
        sizeBytes: p.Size ?? 0,
        type: p.Content ?? null,
        label: p.VolumeName ?? null,
        mount: p.MountPoint ?? null,
      }));
    const apfs = (entry.Partitions ?? []).some((p) => p.Content === 'Apple_APFS');
    let blocked: DiskBlock = null;
    if (parts.some((p) => p.mount === '/') || (info.Internal && apfs)) blocked = 'system';
    else if (parts.some((p) => p.mount)) blocked = 'mounted';
    else if (parts.some((p) => p.type === 'Apple_RAID')) blocked = 'pool';
    let kind: PhysicalDisk['kind'] = 'unknown';
    if ((info.BusProtocol ?? '').toLowerCase() === 'usb') kind = 'usb';
    else if ((info.BusProtocol ?? '').toLowerCase().includes('pci')) kind = 'nvme';
    else if (info.SolidState != null) kind = info.SolidState ? 'ssd' : 'hdd';
    disks.push({
      id,
      stableId: id,
      model: info.MediaName?.trim() || id,
      serial: null,
      sizeBytes: entry.Size ?? info.TotalSize ?? info.Size ?? 0,
      kind,
      partitions: parts,
      hasData: parts.length > 0,
      blocked,
    });
  }
  return disks;
}
