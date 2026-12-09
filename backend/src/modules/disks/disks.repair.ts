import type { PhysicalDisk } from './disks.inventory.ts';
import type { Step } from './disks.layouts.ts';

/** Um disco dentro de um conjunto. */
export interface PoolMember {
  /** Como o sistema o identifica para os comandos (caminho, GUID do ZFS, UniqueId no Windows). */
  id: string;
  /** Para mostrar (ex.: /dev/disk/by-id/ata-WD..., ou "estava em /dev/sdb"). */
  name: string;
  /** ONLINE, DEGRADED, FAULTED, UNAVAIL, REMOVED, OFFLINE (ZFS); Healthy/Warning/Unhealthy (Windows). */
  state: string;
  ok: boolean;
}

/** O estado de um conjunto: os discos e a reconstrução (se estiver a decorrer). */
export interface PoolDetail {
  name: string;
  state: string;
  members: PoolMember[];
  resilver: { active: boolean; percent: number | null; eta: string | null } | null;
}

const ZFS_VDEV = /^(mirror|raidz\d?|draid\d?|spare|replacing|log|cache|special|dedup)(-\d+)?$/;

/**
 * Lê `zpool status -P <pool>`: o estado, a reconstrução ("resilver") e os discos (as linhas da
 * tabela "config" que não são grupos como mirror-0 / raidz1-0).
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

/** Script do Windows: discos do espaço de armazenamento e o progresso da reparação. */
export function windowsPoolScript(rawPool: string): string {
  // Entre plicas no PowerShell, uma plica escreve-se a dobrar (o nome nunca sai da string).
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
 * Lê `diskutil appleRAID list <conjunto>` (macOS). Exemplo:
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
 * Os discos identificam-se pelo UUID do membro (o único que existe quando o disco desapareceu).
 * Devolve também o UUID do conjunto, que é o que o `diskutil` aceita nos comandos.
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
    // Linha de um membro: "<#|-> <devnode|-none-> <UUID> <estado…> [tamanho]"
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

/** Os comandos para trocar [member] por [disk] no conjunto [pool]. */
export function replaceSteps(
  platform: NodeJS.Platform,
  pool: string,
  member: PoolMember,
  disk: PhysicalDisk,
  /** macOS: o UUID do conjunto (o `diskutil` não aceita o nome). */
  setId?: string | null,
): Step[] {
  if (platform === 'darwin') {
    // Só para um membro avariado ou em falta: tirar um disco bom de um espelho de 2 enquanto o
    // novo ainda reconstrói deixava os dados com uma cópia só (ou nenhuma, se falhar a meio).
    if (member.ok || !setId) return [];
    return [
      {
        // Apaga o disco novo, junta-o ao espelho e reconstrói (sozinho, em segundo plano).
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
