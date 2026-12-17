import type { PhysicalDisk } from './disks.inventory.ts';

/** How to combine the disks. */
export type PoolLayout = 'single' | 'mirror' | 'parity' | 'parity2';

/** The possible layouts for [count] disks on this system. */
export function availableLayouts(platform: NodeJS.Platform, count: number): PoolLayout[] {
  const out: PoolLayout[] = [];
  if (count === 1) out.push('single');
  if (count >= 2) out.push('mirror');
  // Parity: ZFS (RAIDZ) on Linux, Storage Spaces on Windows. AppleRAID doesn't support it.
  if (count >= 3 && (platform === 'linux' || platform === 'win32')) out.push('parity');
  if (count >= 4 && platform === 'linux') out.push('parity2');
  return out;
}

/** Usable space (approximate: based on the smallest disk) and how many disks can fail. */
export function capacity(
  platform: NodeJS.Platform,
  layout: PoolLayout,
  sizes: number[],
): { usableBytes: number; tolerates: number } {
  const n = sizes.length;
  const min = Math.min(...sizes);
  switch (layout) {
    case 'single':
      return { usableBytes: sizes[0] ?? 0, tolerates: 0 };
    case 'mirror':
      // Storage Spaces does a 2-copy mirror (space is spread across all disks).
      if (platform === 'win32') return { usableBytes: Math.floor((min * n) / 2), tolerates: 1 };
      return { usableBytes: min, tolerates: n - 1 };
    case 'parity':
      return { usableBytes: min * (n - 1), tolerates: 1 };
    case 'parity2':
      return { usableBytes: min * (n - 2), tolerates: 2 };
  }
}

/** Pool name: lowercase letters and digits (valid on ZFS, Windows and macOS). */
export const POOL_NAME_RE = /^[a-z][a-z0-9]{2,23}$/;
const RESERVED = /^(mirror|raidz\d?|draid|spare|log|cache|special|dedup)/;

export function validPoolName(name: string): boolean {
  return POOL_NAME_RE.test(name) && !RESERVED.test(name);
}

/** A command to run, with a description for the log the admin sees. */
export interface Step {
  label: string;
  cmd: string;
  args: string[];
}

const ps = (label: string, script: string): Step => ({
  label,
  cmd: 'powershell.exe',
  args: ['-NoProfile', '-NonInteractive', '-Command', script],
});

/** Where the pool gets mounted (before it exists; on Windows the letter is only known at the end). */
export function mountFor(platform: NodeJS.Platform, name: string): string | null {
  if (platform === 'linux') return `/srv/${name}`;
  if (platform === 'darwin') return `/Volumes/${name}`;
  return null;
}

/**
 * The commands that create the pool, in order. [wipe] = disks with data the admin
 * confirmed can be erased.
 */
export function createSteps(
  platform: NodeJS.Platform,
  layout: PoolLayout,
  disks: PhysicalDisk[],
  name: string,
): Step[] {
  const steps: Step[] = [];
  if (platform === 'linux') {
    for (const d of disks.filter((x) => x.hasData)) {
      steps.push({ label: `Apagar ${d.model} (${d.id})`, cmd: 'wipefs', args: ['-a', d.id] });
    }
    const vdev = { single: [], mirror: ['mirror'], parity: ['raidz1'], parity2: ['raidz2'] }[
      layout
    ];
    steps.push({
      label: `Criar o pool ZFS "${name}"`,
      cmd: 'zpool',
      args: [
        'create',
        '-f',
        '-o',
        'ashift=12',
        '-O',
        'compression=lz4',
        '-O',
        'atime=off',
        '-O',
        'xattr=sa',
        '-m',
        mountFor(platform, name)!,
        name,
        ...vdev,
        ...disks.map((d) => d.stableId),
      ],
    });
    return steps;
  }
  if (platform === 'win32') {
    for (const d of disks.filter((x) => x.hasData)) {
      steps.push(
        ps(
          `Apagar ${d.model} (disco ${d.id})`,
          `Clear-Disk -Number ${Number(d.id)} -RemoveData -RemoveOEM -Confirm:$false`,
        ),
      );
    }
    const format = `New-Partition -AssignDriveLetter -UseMaximumSize | Format-Volume -FileSystem NTFS -NewFileSystemLabel '${name}' -Confirm:$false | Out-Null`;
    if (layout === 'single') {
      const d = disks[0]!;
      steps.push(
        ps(
          `Preparar ${d.model} (disco ${d.id})`,
          `Initialize-Disk -Number ${Number(d.id)} -PartitionStyle GPT -PassThru | ${format}`,
        ),
      );
    } else {
      const ids = disks.map((d) => `'${Number(d.id)}'`).join(',');
      const resiliency = layout === 'mirror' ? 'Mirror' : 'Parity';
      steps.push(
        ps(
          `Criar o espaço de armazenamento "${name}"`,
          `$d = Get-PhysicalDisk | Where-Object { $_.DeviceId -in @(${ids}) }; ` +
            `New-StoragePool -FriendlyName '${name}' -StorageSubSystemFriendlyName 'Windows Storage*' -PhysicalDisks $d | Out-Null; ` +
            `New-VirtualDisk -StoragePoolFriendlyName '${name}' -FriendlyName '${name}' -ResiliencySettingName ${resiliency} -UseMaximumSize -ProvisioningType Fixed | ` +
            `Get-Disk | Initialize-Disk -PartitionStyle GPT -PassThru | ${format}`,
        ),
      );
    }
    return steps;
  }
  if (platform === 'darwin') {
    if (layout === 'single') {
      const d = disks[0]!;
      steps.push({
        label: `Apagar e formatar ${d.model} (${d.id})`,
        cmd: 'diskutil',
        args: ['eraseDisk', 'APFS', name, 'GPT', d.id],
      });
    } else {
      steps.push({
        label: `Criar o espelho AppleRAID "${name}"`,
        cmd: 'diskutil',
        args: ['appleRAID', 'create', 'mirror', name, 'JHFS+', ...disks.map((d) => d.id)],
      });
    }
    return steps;
  }
  return steps;
}

/** The command as it would be typed in a terminal (for the admin to see before confirming). */
export function describeStep(step: Step): string {
  const quote = (a: string) => (/[\s'"$;|]/.test(a) ? `"${a.replaceAll('"', '\\"')}"` : a);
  return [step.cmd, ...step.args.map(quote)].join(' ');
}
