import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const run = promisify(execFile);

/** Estado resumido de um disco ou de um alerta. */
export type HealthStatus = 'ok' | 'warning' | 'critical' | 'unknown';

/** Um disco físico, como o sistema o vê. Os campos em falta são os que o sistema não deu. */
export interface DiskHealth {
  id: string;
  name: string;
  serial: string | null;
  kind: 'hdd' | 'ssd' | 'nvme' | 'unknown';
  sizeBytes: number | null;
  /** O que o próprio disco diz (SMART) ou o Windows diz dele. */
  status: HealthStatus;
  temperatureC: number | null;
  powerOnHours: number | null;
  /** Desgaste de um SSD (0 = novo, 100 = fim da vida prevista). */
  wearPercent: number | null;
  /** Setores realocados + pendentes + impossíveis de corrigir (devia ser 0). */
  badSectors: number | null;
}

/** Um "pool" ZFS (vários discos juntos, com redundância). */
export interface PoolHealth {
  name: string;
  /** ONLINE, DEGRADED, FAULTED, ... */
  state: string;
  capacityPercent: number;
}

/** De onde vêm os dados dos discos. `null` = este servidor não consegue ler os discos. */
export type DiskSource = 'smartctl' | 'windows' | null;

/** Lê os discos e os pools. Uma interface para os testes poderem dar dados inventados. */
export interface HealthProbes {
  disks(): Promise<{ source: DiskSource; disks: DiskHealth[] }>;
  pools(): Promise<PoolHealth[]>;
}

// ---------------------------------------------------------------- smartctl (Linux, macOS, ...)

interface SmartJson {
  model_name?: string;
  model_family?: string;
  serial_number?: string;
  user_capacity?: { bytes?: number };
  nvme_total_capacity?: number;
  rotation_rate?: number;
  device?: { protocol?: string; name?: string };
  smart_status?: { passed?: boolean };
  temperature?: { current?: number };
  power_on_time?: { hours?: number };
  ata_smart_attributes?: { table?: { id: number; raw?: { value?: number } }[] };
  nvme_smart_health_information_log?: {
    percentage_used?: number;
    media_errors?: number;
    critical_warning?: number;
  };
}

/** Atributos SMART que contam setores estragados: realocados, pendentes, incorrigíveis. */
const BAD_SECTOR_ATTRIBUTES = [5, 197, 198];

/** Converte a saída de `smartctl -j -i -H -A <disco>` num [DiskHealth]. */
export function parseSmartctl(id: string, json: SmartJson): DiskHealth {
  const nvme = json.device?.protocol === 'NVMe' || json.nvme_smart_health_information_log != null;
  const nvmeLog = json.nvme_smart_health_information_log;
  const table = json.ata_smart_attributes?.table;
  let badSectors: number | null = null;
  if (table) {
    badSectors = 0;
    for (const attr of table) {
      if (BAD_SECTOR_ATTRIBUTES.includes(attr.id)) badSectors += attr.raw?.value ?? 0;
    }
  } else if (nvmeLog?.media_errors != null) {
    badSectors = nvmeLog.media_errors;
  }
  let status: HealthStatus = 'unknown';
  if (json.smart_status?.passed === false || (nvmeLog?.critical_warning ?? 0) > 0) {
    status = 'critical';
  } else if (json.smart_status?.passed === true) {
    status = 'ok';
  }
  let kind: DiskHealth['kind'] = 'unknown';
  if (nvme) kind = 'nvme';
  else if (json.rotation_rate === 0) kind = 'ssd';
  else if ((json.rotation_rate ?? 0) > 0) kind = 'hdd';
  return {
    id,
    name: json.model_name ?? json.model_family ?? id,
    serial: json.serial_number ?? null,
    kind,
    sizeBytes: json.user_capacity?.bytes ?? json.nvme_total_capacity ?? null,
    status,
    temperatureC: json.temperature?.current ?? null,
    powerOnHours: json.power_on_time?.hours ?? null,
    wearPercent: nvmeLog?.percentage_used ?? null,
    badSectors,
  };
}

/** O smartctl devolve códigos de saída ≠ 0 também quando avisa algo; a saída JSON serve na mesma. */
async function smartctl(args: string[]): Promise<unknown> {
  try {
    const { stdout } = await run('smartctl', args, { timeout: 30_000 });
    return JSON.parse(stdout);
  } catch (err) {
    const stdout = (err as { stdout?: string }).stdout;
    if (stdout) return JSON.parse(stdout);
    throw err;
  }
}

async function smartctlDisks(): Promise<DiskHealth[]> {
  const scan = (await smartctl(['--scan', '-j'])) as {
    devices?: { name: string; type?: string }[];
  };
  const disks: DiskHealth[] = [];
  for (const dev of scan.devices ?? []) {
    const args = ['-j', '-i', '-H', '-A'];
    if (dev.type) args.push('-d', dev.type);
    try {
      disks.push(parseSmartctl(dev.name, (await smartctl([...args, dev.name])) as SmartJson));
    } catch {
      // Um disco que não responde não impede os outros.
    }
  }
  return disks;
}

// ---------------------------------------------------------------- Windows (sem instalar nada)

/** Lista os discos e os contadores de fiabilidade, em JSON. Não precisa de programas extra. */
const WINDOWS_SCRIPT = `
$ErrorActionPreference = 'SilentlyContinue'
@(Get-PhysicalDisk | ForEach-Object {
  $r = $_ | Get-StorageReliabilityCounter
  [pscustomobject]@{
    Id = [string]$_.DeviceId; Name = $_.FriendlyName; Serial = $_.SerialNumber
    Media = [string]$_.MediaType; Bus = [string]$_.BusType; Health = [string]$_.HealthStatus
    Size = $_.Size; Temp = $r.Temperature; Wear = $r.Wear; Hours = $r.PowerOnHours
    Errors = $r.ReadErrorsUncorrected
  }
}) | ConvertTo-Json -Compress
`;

interface WindowsDisk {
  Id?: string;
  Name?: string;
  Serial?: string | null;
  Media?: string;
  Bus?: string;
  Health?: string;
  Size?: number;
  Temp?: number | null;
  Wear?: number | null;
  Hours?: number | null;
  Errors?: number | null;
}

/** Converte a saída do script do Windows. O ConvertTo-Json dá um objeto quando só há 1 disco. */
export function parseWindowsDisks(text: string): DiskHealth[] {
  const trimmed = text.trim();
  if (!trimmed) return [];
  const parsed = JSON.parse(trimmed) as WindowsDisk | WindowsDisk[];
  const list = Array.isArray(parsed) ? parsed : [parsed];
  return list.map((d) => {
    const health = (d.Health ?? '').toLowerCase();
    let status: HealthStatus = 'unknown';
    if (health === 'healthy') status = 'ok';
    else if (health === 'warning') status = 'warning';
    else if (health === 'unhealthy') status = 'critical';
    let kind: DiskHealth['kind'] = 'unknown';
    if ((d.Bus ?? '').toLowerCase() === 'nvme') kind = 'nvme';
    else if ((d.Media ?? '').toLowerCase() === 'ssd') kind = 'ssd';
    else if ((d.Media ?? '').toLowerCase() === 'hdd') kind = 'hdd';
    // O Windows dá 0 quando não sabe a temperatura.
    const temp = d.Temp != null && d.Temp > 0 ? d.Temp : null;
    return {
      id: d.Id ?? '',
      name: (d.Name ?? '').trim() || `Disco ${d.Id ?? ''}`.trim(),
      serial: d.Serial?.trim() || null,
      kind,
      sizeBytes: d.Size ?? null,
      status,
      temperatureC: temp,
      powerOnHours: d.Hours ?? null,
      wearPercent: d.Wear ?? null,
      badSectors: d.Errors ?? null,
    };
  });
}

async function windowsDisks(): Promise<DiskHealth[]> {
  const { stdout } = await run(
    'powershell.exe',
    ['-NoProfile', '-NonInteractive', '-Command', WINDOWS_SCRIPT],
    { timeout: 60_000, windowsHide: true },
  );
  return parseWindowsDisks(stdout);
}

// ---------------------------------------------------------------- ZFS

/** Lê `zpool list -H -p -o name,health,capacity` (colunas separadas por tabs). */
export function parseZpoolList(text: string): PoolHealth[] {
  const pools: PoolHealth[] = [];
  for (const line of text.split('\n')) {
    const [name, state, capacity] = line.trim().split('\t');
    if (!name || !state) continue;
    pools.push({
      name,
      state: state.toUpperCase(),
      capacityPercent: Number.parseInt(capacity ?? '0', 10) || 0,
    });
  }
  return pools;
}

/** As leituras a sério: smartctl se estiver instalado; senão, no Windows, o próprio Windows. */
export function systemProbes(platform: NodeJS.Platform = process.platform): HealthProbes {
  return {
    async disks() {
      try {
        return { source: 'smartctl', disks: await smartctlDisks() };
      } catch {
        // smartctl não instalado (ou sem permissões).
      }
      if (platform === 'win32') {
        try {
          return { source: 'windows', disks: await windowsDisks() };
        } catch {
          // PowerShell indisponível.
        }
      }
      return { source: null, disks: [] };
    },
    async pools() {
      try {
        const { stdout } = await run('zpool', ['list', '-H', '-p', '-o', 'name,health,capacity'], {
          timeout: 30_000,
        });
        return parseZpoolList(stdout);
      } catch {
        return []; // sem ZFS
      }
    },
  };
}
