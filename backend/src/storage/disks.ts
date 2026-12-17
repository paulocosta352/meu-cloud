import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

/** Name of the folder the wizard creates on the chosen disk. */
export const DEFAULT_FOLDER = 'MeuCloud';

/** A place where the cloud can be stored. */
export interface Disk {
  /** Disk root or mount point: "D:\", "/mnt/dados", "/Volumes/Externo". */
  mount: string;
  /** Where the cloud goes if this disk is chosen (`<mount>/MeuCloud`). */
  suggestedPath: string;
  totalBytes: number;
  freeBytes: number;
  /** Operating system disk: it works, but a dedicated data disk is better. */
  isSystem: boolean;
  /** Network disk (NFS/SMB): it works, but depends on the network. */
  isNetwork: boolean;
  /** What the wizard suggests (the largest disk that isn't the system disk). */
  recommended: boolean;
}

/** "Real" file systems (the others are virtual: proc, tmpfs, overlay...). */
const LOCAL_FS = new Set([
  'ext2',
  'ext3',
  'ext4',
  'xfs',
  'btrfs',
  'zfs',
  'f2fs',
  'jfs',
  'reiserfs',
  'ntfs',
  'ntfs3',
  'fuseblk',
  'exfat',
  'vfat',
  'hfsplus',
  'apfs',
]);
const NETWORK_FS = new Set(['nfs', 'nfs4', 'cifs', 'smb3', 'smbfs', '9p']);
/** System mount points that are never suitable for data. */
const SKIP_MOUNTS = /^\/(boot|efi|snap|proc|sys|dev|run|var\/lib\/docker|var\/snap)(\/|$)/;

type Candidate = { mount: string; isNetwork: boolean };

/** Reads /proc/mounts (Linux) and keeps the writable disks. */
export function parseProcMounts(text: string): Candidate[] {
  const out: Candidate[] = [];
  for (const line of text.split('\n')) {
    const [, rawMount, type] = line.split(' ');
    if (!rawMount || !type) continue;
    // Spaces in names come through as \040.
    const mount = rawMount.replace(/\\040/g, ' ');
    if (SKIP_MOUNTS.test(mount)) continue;
    if (LOCAL_FS.has(type) || NETWORK_FS.has(type)) {
      out.push({ mount, isNetwork: NETWORK_FS.has(type) });
    }
  }
  return out;
}

async function candidates(platform: NodeJS.Platform): Promise<Candidate[]> {
  if (platform === 'win32') {
    // Drive letters that exist (C:\, D:\, ...). Mapped network drives show up too.
    return [...'CDEFGHIJKLMNOPQRSTUVWXYZ'].map((l) => ({ mount: `${l}:\\`, isNetwork: false }));
  }
  if (platform === 'darwin') {
    const volumes = await fsp.readdir('/Volumes').catch(() => [] as string[]);
    return [
      { mount: '/', isNetwork: false },
      ...volumes.map((v) => ({ mount: path.join('/Volumes', v), isNetwork: false })),
    ];
  }
  const text = await fsp.readFile('/proc/mounts', 'utf8').catch(() => '');
  const found = parseProcMounts(text);
  return found.length > 0 ? found : [{ mount: '/', isNetwork: false }];
}

/**
 * Where the cloud folder goes on a disk. On macOS (10.15+) the root "/" is the read-only
 * system volume, so on the system disk the folder goes to /Users/Shared, on the data volume.
 */
export function suggestedPathFor(platform: NodeJS.Platform, mount: string): string {
  if (platform === 'darwin' && mount === '/')
    return path.posix.join('/Users/Shared', DEFAULT_FOLDER);
  return path.join(mount, DEFAULT_FOLDER);
}

/** Disk the system lives on (the server user's home folder is on it). */
function systemMount(platform: NodeJS.Platform, mounts: string[]): string {
  const home = os.homedir();
  if (platform === 'win32') return `${home.slice(0, 2).toUpperCase()}\\`;
  // The longest mount point containing the home folder.
  return (
    mounts
      .filter((m) => home === m || home.startsWith(m.endsWith('/') ? m : `${m}/`))
      .sort((a, b) => b.length - a.length)[0] ?? '/'
  );
}

/**
 * Disks where the server can store the cloud, with each one's space and which is
 * recommended. Works on Windows, Linux (including ZFS and mounted network shares)
 * and macOS, without external programs.
 */
export async function listDisks(platform: NodeJS.Platform = process.platform): Promise<Disk[]> {
  const seen = new Set<string>();
  const disks: Disk[] = [];
  for (const c of await candidates(platform)) {
    const stats = await fsp.statfs(c.mount).catch(() => null);
    if (!stats || stats.blocks === 0) continue;
    const totalBytes = stats.blocks * stats.bsize;
    // The same disk mounted in two places (bind mounts): keep only the first.
    const id = `${totalBytes}:${stats.bfree}`;
    if (seen.has(id)) continue;
    seen.add(id);
    disks.push({
      mount: c.mount,
      suggestedPath: suggestedPathFor(platform, c.mount),
      totalBytes,
      freeBytes: stats.bavail * stats.bsize,
      isSystem: false,
      isNetwork: c.isNetwork,
      recommended: false,
    });
  }
  const system = systemMount(
    platform,
    disks.map((d) => d.mount),
  );
  for (const d of disks) d.isSystem = d.mount.toUpperCase() === system.toUpperCase();
  markRecommended(disks);
  return disks;
}

/** Recommends the local disk with the most free space that isn't the system disk (if any). */
export function markRecommended(disks: Disk[]): void {
  const pool = disks.filter((d) => !d.isSystem && !d.isNetwork);
  const options = pool.length > 0 ? pool : disks;
  const best = options.reduce<Disk | undefined>(
    (a, d) => (!a || d.freeBytes > a.freeBytes ? d : a),
    undefined,
  );
  for (const d of disks) d.recommended = d === best;
}

/** Does the folder exist? (used to warn if a cloud is already there). */
export function exists(dir: string): boolean {
  return fs.existsSync(dir);
}
