import type { PhysicalDisk } from './disks.inventory.ts';
import type { Step } from './disks.layouts.ts';

/** A disk inside a pool. */
export interface PoolMember {
  /** How the system identifies it in commands (path, ZFS GUID, UniqueId on Windows). */
  id: string;
  /** For display (e.g. /dev/disk/by-id/ata-WD..., or "estava em /dev/sdb"). */
  name: string;
  /** ONLINE, DEGRADED, FAULTED, UNAVAIL, REMOVED, OFFLINE (ZFS); Healthy/Warning/Unhealthy (Windows). */
  state: string;
  ok: boolean;
}

/** A pool's state: its disks and the rebuild (if in progress). */
export interface PoolDetail {
  name: string;
  state: string;
  members: PoolMember[];
  resilver: { active: boolean; percent: number | null; eta: string | null } | null;
}

const ZFS_VDEV = /^(mirror|raidz\d?|draid\d?|spare|replacing|log|cache|special|dedup)(-\d+)?$/;

/**
 * Parses `zpool status -P <pool>`: the state, the rebuild ("resilver") and the disks (the rows of the
 * "config" table that aren't groups like mirror-0 / raidz1-0).
 */
export function parseZpoolStatus(text: string): PoolDetail {
  const lines = text.split('\n');
  let name = '';
  let state = '?';
  let resilver: PoolDetail['resilver'] = null;
  const members: PoolMember[] = [];
  let inConfig = false;
  let poolRowSeen = false;
  for (const raw of lines) {
    const line = raw.replace(/\r$/, '');
    const t = line.trim();
    if (t.startsWith('pool:')) name = t.slice(5).trim();
    else if (t.startsWith('state:')) state = t.slice(6).trim();
    else if (t.startsWith('scan:') && /resilver in progress/.test(t)) {
      resilver = { active: true, percent: null, eta: null };
    } else if (resilver?.active && /% done/.test(t)) {
      const m = /([\d.]+)% done(?:, (\S+) to go)?/.exec(t);
      if (m) {
        resilver.percent = Number(m[1]);
        resilver.eta = m[2] ?? null;
      }
    } else if (t.startsWith('config:')) inConfig = true;
    else if (t.startsWith('errors:')) inConfig = false;
    else if (inConfig && t && !t.startsWith('NAME')) {
      const [dev, devState = '?'] = t.split(/\s+/);
      if (!dev) continue;
      if (!poolRowSeen && dev === name) {
        poolRowSeen = true;
        continue;
      }
      if (ZFS_VDEV.test(dev)) continue;
      const was = /was (\S+)/.exec(t)?.[1];
      members.push({
        id: dev,
        name: was ? `${dev} (${was})` : dev,
        state: devState,
        ok: devState === 'ONLINE',
      });
    }
  }
  return { name, state, members, resilver };
}

/** Windows script: storage space disks and repair progress. */
export function windowsPoolScript(rawPool: string): string {
  // Inside single quotes in PowerShell, a quote is escaped by doubling it (the name never leaves the string).
  const pool = rawPool.replaceAll("'", "''");
  return (
    `$ErrorActionPreference='SilentlyContinue'; $p = Get-StoragePool -FriendlyName '${pool}'; ` +
    `$v = Get-VirtualDisk -FriendlyName '${pool}'; ` +
    `$j = Get-StorageJob | Where-Object { $_.Name -like '*${pool}*' -and $_.JobState -eq 'Running' } | Select-Object -First 1; ` +
    `[pscustomobject]@{ State = [string]$v.HealthStatus; Job = $j.PercentComplete; ` +
    `Disks = @($p | Get-PhysicalDisk | ForEach-Object { [pscustomobject]@{ Name = $_.FriendlyName; Id = [string]$_.UniqueId; ` +
    `Health = [string]$_.HealthStatus; Op = [string]$_.OperationalStatus } }) } | ConvertTo-Json -Depth 3 -Compress`
  );
}

export function parseWindowsPool(pool: string, text: string): PoolDetail {
  const d = JSON.parse(text) as {
    State?: string;
    Job?: number | null;
    Disks?:
      | { Name: string; Id: string; Health: string; Op: string }[]
      | { Name: string; Id: string; Health: string; Op: string };
  };
  const disks = Array.isArray(d.Disks) ? d.Disks : d.Disks ? [d.Disks] : [];
  return {
    name: pool,
    state: d.State || '?',
    members: disks.map((x) => ({
      id: x.Id,
      name: x.Name,
      state: x.Health === 'Healthy' ? x.Health : `${x.Health} (${x.Op})`,
      ok: x.Health === 'Healthy',
    })),
    resilver: d.Job != null ? { active: true, percent: d.Job, eta: null } : null,
  };
}

/**
 * Parses `diskutil appleRAID list <pool>` (macOS). Example:
 *
 *   Name:                 Espelho
 *   Unique ID:            9A3C…
 *   Status:               Degraded
 *   ------------------------------------------------
 *   #  DevNode   UUID      Status            Size
 *   ------------------------------------------------
 *   0  disk2s2   7E0C…     Online            999860912128 Bytes
 *   -  -none-    1F7B…     Missing/Damaged
 *   1  disk4s2   C2D1…     38% (Rebuilding)  999860912128 Bytes
 *
 * Disks are identified by member UUID (the only thing that exists once the disk is gone).
 * Also returns the pool's UUID, which is what `diskutil` accepts in commands.
 */
export function parseAppleRaidList(text: string): PoolDetail & { setId: string | null } {
  let name = '';
  let state = '?';
  let setId: string | null = null;
  let resilver: PoolDetail['resilver'] = null;
  const members: PoolMember[] = [];
  const uuid = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/i;
  for (const raw of text.split('\n')) {
    const t = raw.replace(/\r$/, '').trim();
    const kv = /^([A-Za-z ]+):\s*(.*)$/.exec(t);
    if (kv) {
      const key = kv[1]!.trim();
      const value = kv[2]!.trim();
      if (key === 'Name' && !name) name = value;
      else if (key === 'Unique ID' && !setId) setId = value;
      else if (key === 'Status' && state === '?') state = value;
      continue;
    }
    // Member row: "<#|-> <devnode|-none-> <UUID> <status…> [size]"
    const cols = t.split(/\s+/);
    if (cols.length < 4 || !uuid.test(cols[2]!)) continue;
    const [, devNode, memberId] = cols as [string, string, string];
    const status = cols
      .slice(3)
      .join(' ')
      .replace(/\s*\d+ Bytes$/, '')
      .trim();
    const rebuilding = /(\d+(?:\.\d+)?)%\s*\(Rebuilding\)/i.exec(status);
    if (rebuilding || /rebuild/i.test(status)) {
      resilver = { active: true, percent: rebuilding ? Number(rebuilding[1]) : null, eta: null };
    }
    members.push({
      id: memberId,
      name: devNode === '-none-' ? memberId : `${devNode} (${memberId})`,
      state: status || '?',
      ok: status === 'Online',
    });
  }
  return { name, state, members, resilver, setId };
}

/** The commands to replace [member] with [disk] in pool [pool]. */
export function replaceSteps(
  platform: NodeJS.Platform,
  pool: string,
  member: PoolMember,
  disk: PhysicalDisk,
  /** macOS: the pool's UUID (`diskutil` doesn't accept the name). */
  setId?: string | null,
): Step[] {
  if (platform === 'darwin') {
    // Only for a failed or missing member: pulling a good disk from a 2-way mirror while the
    // new one is still rebuilding would leave the data with a single copy (or none, if it fails midway).
    if (member.ok || !setId) return [];
    return [
      {
        // Wipes the new disk, adds it to the mirror and rebuilds (on its own, in the background).
        label: `Juntar ${disk.model} (${disk.id}) a "${pool}" e reconstruir`,
        cmd: 'diskutil',
        args: ['appleRAID', 'repairMirror', setId, disk.id],
      },
      {
        label: `Retirar ${member.name} de "${pool}"`,
        cmd: 'diskutil',
        args: ['appleRAID', 'remove', member.id, setId],
      },
    ];
  }
  if (platform === 'linux') {
    const steps: Step[] = [];
    if (disk.hasData) {
      steps.push({
        label: `Apagar ${disk.model} (${disk.id})`,
        cmd: 'wipefs',
        args: ['-a', disk.id],
      });
    }
    steps.push({
      label: `Trocar ${member.name} por ${disk.model} em "${pool}"`,
      cmd: 'zpool',
      args: ['replace', '-f', pool, member.id, disk.stableId],
    });
    return steps;
  }
  if (platform === 'win32') {
    const ps = (label: string, script: string): Step => ({
      label,
      cmd: 'powershell.exe',
      args: ['-NoProfile', '-NonInteractive', '-Command', script],
    });
    const n = Number(disk.id);
    return [
      ...(disk.hasData
        ? [
            ps(
              `Apagar ${disk.model} (disco ${n})`,
              `Clear-Disk -Number ${n} -RemoveData -RemoveOEM -Confirm:$false`,
            ),
          ]
        : []),
      ps(
        `Juntar ${disk.model} a "${pool}"`,
        `$d = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq '${n}' }; Add-PhysicalDisk -StoragePoolFriendlyName '${pool}' -PhysicalDisks $d`,
      ),
      ps(
        `Retirar ${member.name} e reconstruir`,
        `$o = Get-PhysicalDisk -UniqueId '${member.id}'; Set-PhysicalDisk -InputObject $o -Usage Retired; ` +
          `Get-VirtualDisk -FriendlyName '${pool}' | Repair-VirtualDisk; ` +
          `Remove-PhysicalDisk -StoragePoolFriendlyName '${pool}' -PhysicalDisks $o -Confirm:$false`,
      ),
    ];
  }
  return [];
}
