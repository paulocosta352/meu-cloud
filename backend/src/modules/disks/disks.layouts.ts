import type { PhysicalDisk } from './disks.inventory.ts';

/** Como juntar os discos. */
export type PoolLayout = 'single' | 'mirror' | 'parity' | 'parity2';

/** Os tipos possíveis para [count] discos neste sistema. */
export function availableLayouts(platform: NodeJS.Platform, count: number): PoolLayout[] {
  const out: PoolLayout[] = [];
  if (count === 1) out.push('single');
  if (count >= 2) out.push('mirror');
  // Paridade: ZFS (RAIDZ) no Linux, Storage Spaces no Windows. O AppleRAID não tem.
  if (count >= 3 && (platform === 'linux' || platform === 'win32')) out.push('parity');
  if (count >= 4 && platform === 'linux') out.push('parity2');
  return out;
}

/** Espaço útil (aproximado: conta com o disco mais pequeno) e quantos discos podem avariar. */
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
      // Storage Spaces faz espelho de 2 cópias (o espaço espalha-se pelos discos todos).
      if (platform === 'win32') return { usableBytes: Math.floor((min * n) / 2), tolerates: 1 };
      return { usableBytes: min, tolerates: n - 1 };
    case 'parity':
      return { usableBytes: min * (n - 1), tolerates: 1 };
    case 'parity2':
      return { usableBytes: min * (n - 2), tolerates: 2 };
  }
}

/** Nome do conjunto: minúsculas e números (serve em ZFS, Windows e macOS). */
export const POOL_NAME_RE = /^[a-z][a-z0-9]{2,23}$/;
const RESERVED = /^(mirror|raidz\d?|draid|spare|log|cache|special|dedup)/;

export function validPoolName(name: string): boolean {
  return POOL_NAME_RE.test(name) && !RESERVED.test(name);
}

/** Um comando a correr, com uma descrição para o registo que o admin vê. */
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

/** Onde o conjunto fica montado (antes de existir; no Windows a letra só se sabe no fim). */
export function mountFor(platform: NodeJS.Platform, name: string): string | null {
  if (platform === 'linux') return `/srv/${name}`;
  if (platform === 'darwin') return `/Volumes/${name}`;
  return null;
}

/**
 * Os comandos que criam o conjunto, por ordem. [wipe] = discos com dados que o admin
 * confirmou que se podem apagar.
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

/** O comando como se escreveria num terminal (para o admin ver antes de confirmar). */
export function describeStep(step: Step): string {
  const quote = (a: string) => (/[\s'"$;|]/.test(a) ? `"${a.replaceAll('"', '\\"')}"` : a);
  return [step.cmd, ...step.args.map(quote)].join(' ');
}
