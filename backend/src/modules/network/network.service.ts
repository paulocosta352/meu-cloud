import { execFile } from 'node:child_process';
import fsp from 'node:fs/promises';
import { promisify } from 'node:util';

const run = promisify(execFile);

/** Bytes recebidos e enviados por todas as placas de rede (desde que o sistema arrancou). */
export interface Counters {
  rxBytes: number;
  txBytes: number;
}

/** Um ponto do gráfico: bytes por segundo recebidos e enviados nesse segundo. */
export interface TrafficSample {
  at: string;
  rxPerSecond: number;
  txPerSecond: number;
}

/** Lê /proc/net/dev (Linux), sem a placa "lo" (o próprio computador). */
export function parseProcNetDev(text: string): Counters | null {
  let rx = 0;
  let tx = 0;
  let found = false;
  for (const line of text.split('\n').slice(2)) {
    const [name, rest] = line.split(':');
    if (!name || rest === undefined || name.trim() === 'lo') continue;
    const cols = rest.trim().split(/\s+/).map(Number);
    if (cols.length < 9 || cols.some((n) => Number.isNaN(n))) continue;
    rx += cols[0]!;
    tx += cols[8]!;
    found = true;
  }
  return found ? { rxBytes: rx, txBytes: tx } : null;
}

/** Lê a saída de `netstat -e` (Windows): a linha "Bytes" tem recebidos e enviados. */
export function parseNetstatE(text: string): Counters | null {
  for (const line of text.split(/\r?\n/)) {
    const m = /^\s*Bytes\s+(\d+)\s+(\d+)/.exec(line);
    if (m) return { rxBytes: Number(m[1]), txBytes: Number(m[2]) };
  }
  return null;
}

/** Lê a saída de `netstat -ib` (macOS): soma Ibytes e Obytes por placa (uma vez cada). */
export function parseNetstatIb(text: string): Counters | null {
  const lines = text.split('\n');
  const header = lines[0]?.trim().split(/\s+/) ?? [];
  const iIn = header.indexOf('Ibytes');
  const iOut = header.indexOf('Obytes');
  if (iIn < 0 || iOut < 0) return null;
  const seen = new Set<string>();
  let rx = 0;
  let tx = 0;
  for (const line of lines.slice(1)) {
    const cols = line.trim().split(/\s+/);
    const name = cols[0];
    if (!name || name.startsWith('lo') || seen.has(name) || !cols[2]?.startsWith('<Link')) continue;
    // Linhas "Link" têm menos uma coluna (sem endereço): conta a partir do fim.
    const offset = cols.length - header.length;
    const inBytes = Number(cols[iIn + offset]);
    const outBytes = Number(cols[iOut + offset]);
    if (Number.isNaN(inBytes) || Number.isNaN(outBytes)) continue;
    seen.add(name);
    rx += inBytes;
    tx += outBytes;
  }
  return seen.size > 0 ? { rxBytes: rx, txBytes: tx } : null;
}

/** Contadores da máquina, no sistema onde o servidor corre. `null` = não foi possível ler. */
export async function readCounters(
  platform: NodeJS.Platform = process.platform,
): Promise<Counters | null> {
  try {
    if (platform === 'linux') return parseProcNetDev(await fsp.readFile('/proc/net/dev', 'utf8'));
    if (platform === 'win32') return parseNetstatE((await run('netstat', ['-e'])).stdout);
    if (platform === 'darwin') return parseNetstatIb((await run('netstat', ['-ib'])).stdout);
  } catch {
    // Sem permissões ou sem o programa: o ecrã diz que não está disponível.
  }
  return null;
}

/** Quanto tempo se continua a medir depois de o último ecrã deixar de perguntar. */
const IDLE_MS = 30_000;
/** Pontos guardados (um por segundo). */
const HISTORY = 60;

/**
 * Tráfego de rede do servidor em tempo real (todas as placas, sem a interna). Mede uma vez por
 * segundo, mas só enquanto alguém está a ver: o primeiro pedido liga, e 30 s sem pedidos desliga.
 */
export class NetworkMonitor {
  private readonly read: () => Promise<Counters | null>;
  private readonly samples: TrafficSample[] = [];
  private last: { at: number; counters: Counters } | null = null;
  private timer: NodeJS.Timeout | null = null;
  private lastAsked = 0;
  private available = true;

  constructor(read: () => Promise<Counters | null> = () => readCounters()) {
    this.read = read;
  }

  /** O histórico (até 60 s) e se é possível medir neste sistema. */
  traffic(now = Date.now()): { available: boolean; samples: TrafficSample[] } {
    this.lastAsked = now;
    if (!this.timer) this.start();
    return { available: this.available, samples: [...this.samples] };
  }

  /** Lê os contadores e acrescenta um ponto (chamado a cada segundo). */
  async tick(now = Date.now()): Promise<void> {
    if (now - this.lastAsked > IDLE_MS) {
      this.stop();
      return;
    }
    const counters = await this.read();
    if (!counters) {
      this.available = false;
      return;
    }
    this.available = true;
    const previous = this.last;
    this.last = { at: now, counters };
    if (!previous) return;
    const seconds = (now - previous.at) / 1000;
    if (seconds <= 0) return;
    this.samples.push({
      at: new Date(now).toISOString(),
      // Contadores que voltam a zero (placa reiniciada) não dão valores negativos.
      rxPerSecond: Math.max(0, (counters.rxBytes - previous.counters.rxBytes) / seconds),
      txPerSecond: Math.max(0, (counters.txBytes - previous.counters.txBytes) / seconds),
    });
    if (this.samples.length > HISTORY) this.samples.shift();
  }

  private start(): void {
    this.timer = setInterval(() => void this.tick(), 1000);
    this.timer.unref();
    void this.tick();
  }

  stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    this.last = null;
    this.samples.length = 0;
  }
}

/** Resultado do teste de internet do servidor. */
export interface InternetSpeed {
  latencyMs: number;
  downloadMbps: number;
  uploadMbps: number;
  server: string;
  testedAt: string;
}

const SPEED_HOST = 'https://speed.cloudflare.com';

const mbps = (bytes: number, ms: number) => (ms > 0 ? (bytes * 8) / (ms / 1000) / 1_000_000 : 0);

/**
 * Mede a internet do próprio servidor nos servidores de teste da Cloudflare: latência (o
 * melhor de 5 pedidos vazios), descarga e envio (dados de teste, nada da cloud).
 */
export async function testInternet(
  options: { downloadBytes?: number; uploadBytes?: number; fetchFn?: typeof fetch } = {},
): Promise<InternetSpeed> {
  const f = options.fetchFn ?? fetch;
  const down = options.downloadBytes ?? 25_000_000;
  const up = options.uploadBytes ?? 10_000_000;

  let latency = Infinity;
  for (let i = 0; i < 5; i++) {
    const t0 = performance.now();
    const res = await f(`${SPEED_HOST}/__down?bytes=0`);
    await res.arrayBuffer();
    latency = Math.min(latency, performance.now() - t0);
  }

  const t1 = performance.now();
  const res = await f(`${SPEED_HOST}/__down?bytes=${down}`);
  const received = (await res.arrayBuffer()).byteLength;
  const downloadMs = performance.now() - t1;

  const t2 = performance.now();
  await (await f(`${SPEED_HOST}/__up`, { method: 'POST', body: new Uint8Array(up) })).arrayBuffer();
  const uploadMs = performance.now() - t2;

  return {
    latencyMs: Math.round(latency),
    downloadMbps: Math.round(mbps(received, downloadMs) * 10) / 10,
    uploadMbps: Math.round(mbps(up, uploadMs) * 10) / 10,
    server: 'speed.cloudflare.com',
    testedAt: new Date().toISOString(),
  };
}
