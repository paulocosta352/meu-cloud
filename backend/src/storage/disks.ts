import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

/** Nome da pasta que o assistente cria no disco escolhido. */
export const DEFAULT_FOLDER = 'MeuCloud';

/** Um sítio onde se pode guardar a cloud. */
export interface Disk {
  /** Raiz do disco ou ponto de montagem: "D:\", "/mnt/dados", "/Volumes/Externo". */
  mount: string;
  /** Onde a cloud fica se este disco for escolhido (`<mount>/MeuCloud`). */
  suggestedPath: string;
  totalBytes: number;
  freeBytes: number;
  /** Disco do sistema operativo: funciona, mas é melhor um disco só para os dados. */
  isSystem: boolean;
  /** Disco de rede (NFS/SMB): funciona, mas depende da rede. */
  isNetwork: boolean;
  /** O que o assistente sugere (o maior disco que não é o do sistema). */
  recommended: boolean;
}

/** Sistemas de ficheiros "a sério" (os outros são virtuais: proc, tmpfs, overlay...). */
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
/** Pontos de montagem do sistema que nunca servem para dados. */
const SKIP_MOUNTS = /^\/(boot|efi|snap|proc|sys|dev|run|var\/lib\/docker|var\/snap)(\/|$)/;

type Candidate = { mount: string; isNetwork: boolean };

/** Lê /proc/mounts (Linux) e fica com os discos onde se pode escrever. */
export function parseProcMounts(text: string): Candidate[] {
  const out: Candidate[] = [];
  for (const line of text.split('\n')) {
    const [, rawMount, type] = line.split(' ');
    if (!rawMount || !type) continue;
    // Espaços nos nomes vêm como \040.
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
    // Letras de disco que existem (C:\, D:\, ...). Unidades de rede mapeadas também aparecem.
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
 * Onde a cloud fica num disco. No macOS (10.15+) a raiz "/" é o volume do sistema, só de
 * leitura: no disco do sistema a pasta vai para /Users/Shared, que fica no volume de dados.
 */
export function suggestedPathFor(platform: NodeJS.Platform, mount: string): string {
  if (platform === 'darwin' && mount === '/')
    return path.posix.join('/Users/Shared', DEFAULT_FOLDER);
  return path.join(mount, DEFAULT_FOLDER);
}

/** Disco onde está o sistema (a pasta pessoal do utilizador do servidor fica nele). */
function systemMount(platform: NodeJS.Platform, mounts: string[]): string {
  const home = os.homedir();
  if (platform === 'win32') return `${home.slice(0, 2).toUpperCase()}\\`;
  // O ponto de montagem mais comprido que contém a pasta pessoal.
  return (
    mounts
      .filter((m) => home === m || home.startsWith(m.endsWith('/') ? m : `${m}/`))
      .sort((a, b) => b.length - a.length)[0] ?? '/'
  );
}

/**
 * Discos onde o servidor pode guardar a cloud, com o espaço de cada um e qual é o
 * recomendado. Funciona em Windows, Linux (incluindo ZFS e pastas de rede montadas)
 * e macOS, sem programas externos.
 */
export async function listDisks(platform: NodeJS.Platform = process.platform): Promise<Disk[]> {
  const seen = new Set<string>();
  const disks: Disk[] = [];
  for (const c of await candidates(platform)) {
    const stats = await fsp.statfs(c.mount).catch(() => null);
    if (!stats || stats.blocks === 0) continue;
    const totalBytes = stats.blocks * stats.bsize;
    // O mesmo disco montado em dois sítios (bind mounts): fica só o primeiro.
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

/** Recomenda o disco local com mais espaço livre que não é o do sistema (se houver). */
export function markRecommended(disks: Disk[]): void {
  const pool = disks.filter((d) => !d.isSystem && !d.isNetwork);
  const options = pool.length > 0 ? pool : disks;
  const best = options.reduce<Disk | undefined>(
    (a, d) => (!a || d.freeBytes > a.freeBytes ? d : a),
    undefined,
  );
  for (const d of disks) d.recommended = d === best;
}

/** A pasta existe? (usado para avisar se já lá estiver uma cloud). */
export function exists(dir: string): boolean {
  return fs.existsSync(dir);
}
