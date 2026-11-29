import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  NetworkMonitor,
  parseNetstatE,
  parseNetstatIb,
  parseProcNetDev,
  testInternet,
  type Counters,
} from '../../src/modules/network/network.service.ts';

describe('parseProcNetDev (Linux)', () => {
  const header =
    'Inter-|   Receive                                                |  Transmit\n' +
    ' face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n';
  const line = (name: string, rx: number, tx: number) =>
    `${name.padStart(6)}: ${rx} 10 0 0 0 0 0 0 ${tx} 10 0 0 0 0 0 0\n`;

  it('soma os bytes de todas as placas', () => {
    const text = header + line('eth0', 1000, 500) + line('wlan0', 200, 100);
    expect(parseProcNetDev(text)).toEqual({ rxBytes: 1200, txBytes: 600 });
  });

  it('ignora a placa lo (o próprio computador)', () => {
    const text = header + line('lo', 99999, 99999) + line('eth0', 10, 20);
    expect(parseProcNetDev(text)).toEqual({ rxBytes: 10, txBytes: 20 });
  });

  it('só com a placa lo devolve null', () => {
    expect(parseProcNetDev(header + line('lo', 5, 5))).toBeNull();
  });

  it('texto vazio ou sem placas devolve null', () => {
    expect(parseProcNetDev('')).toBeNull();
    expect(parseProcNetDev(header)).toBeNull();
  });

  it('ignora linhas estragadas', () => {
    const text = header + 'eth0: abc def\n' + line('eth1', 7, 8) + 'sem-dois-pontos\n';
    expect(parseProcNetDev(text)).toEqual({ rxBytes: 7, txBytes: 8 });
  });
});

describe('parseNetstatE (Windows)', () => {
  const english =
    'Interface Statistics\r\n\r\n' +
    '                           Received            Sent\r\n\r\n' +
    'Bytes                    1234567890       987654321\r\n' +
    'Unicast packets             1000000          900000\r\n' +
    'Errors                            0               0\r\n';
  const portuguese =
    'Estatísticas da interface\r\n\r\n' +
    '                           Recebido            Enviado\r\n\r\n' +
    'Bytes                     555000111       444000222\r\n' +
    'Pacotes unicast             1000000          900000\r\n' +
    'Erros                             0               0\r\n';

  it('lê a saída em inglês', () => {
    expect(parseNetstatE(english)).toEqual({ rxBytes: 1234567890, txBytes: 987654321 });
  });

  it('lê a saída em português', () => {
    expect(parseNetstatE(portuguese)).toEqual({ rxBytes: 555000111, txBytes: 444000222 });
  });

  it('lê também com fins de linha \\n', () => {
    expect(parseNetstatE(english.replace(/\r\n/g, '\n'))).toEqual({
      rxBytes: 1234567890,
      txBytes: 987654321,
    });
  });

  it('sem linha Bytes devolve null', () => {
    expect(parseNetstatE('qualquer coisa\r\nErros 0 0\r\n')).toBeNull();
    expect(parseNetstatE('')).toBeNull();
  });
});

describe('parseNetstatIb (macOS)', () => {
  const header =
    'Name       Mtu   Network       Address            Ipkts Ierrs     Ibytes    Opkts Oerrs     Obytes  Coll\n';
  const lo =
    'lo0        16384 <Link#1>                        1000     0     100000     1000     0     100000     0\n';
  const en0Link =
    'en0        1500  <Link#4>    aa:bb:cc:dd:ee:ff  5000     0    7000000     3000     0    2000000     0\n';
  const en0Ip =
    'en0        1500  192.168.1     192.168.1.5       5000     -    7000000     3000     -    2000000     -\n';
  const en1Link =
    'en1        1500  <Link#5>    11:22:33:44:55:66   100     0       1000      200     0        500     0\n';
  const utunNoAddress =
    'utun0      1380  <Link#9>                           10     0        300       20     0        400     0\n';

  it('conta cada placa uma só vez (ignora as linhas de endereço IP)', () => {
    expect(parseNetstatIb(header + lo + en0Link + en0Ip)).toEqual({
      rxBytes: 7000000,
      txBytes: 2000000,
    });
  });

  it('ignora placas lo*', () => {
    expect(parseNetstatIb(header + lo)).toBeNull();
  });

  it('soma várias placas', () => {
    expect(parseNetstatIb(header + lo + en0Link + en1Link)).toEqual({
      rxBytes: 7001000,
      txBytes: 2000500,
    });
  });

  it('linhas Link sem endereço (menos uma coluna) também se leem bem', () => {
    expect(parseNetstatIb(header + en0Link + utunNoAddress)).toEqual({
      rxBytes: 7000300,
      txBytes: 2000400,
    });
  });

  it('sem cabeçalho esperado ou vazio devolve null', () => {
    expect(parseNetstatIb('')).toBeNull();
    expect(parseNetstatIb('Name Mtu\n' + en0Link)).toBeNull();
  });
});

describe('NetworkMonitor', () => {
  const T0 = Date.UTC(2025, 0, 1, 12, 0, 0);
  let readings: (Counters | null)[];
  let reads: number;
  let monitor: NetworkMonitor;

  const flush = () => vi.advanceTimersByTimeAsync(0);
  const c = (rxBytes: number, txBytes: number): Counters => ({ rxBytes, txBytes });

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval', 'Date'] });
    vi.setSystemTime(T0);
    readings = [];
    reads = 0;
    monitor = new NetworkMonitor(async () => {
      reads++;
      return readings.length > 1 ? readings.shift()! : (readings[0] ?? null);
    });
  });
  afterEach(() => {
    monitor.stop();
    vi.useRealTimers();
  });

  it('a primeira leitura não dá ponto (não há nada com que comparar)', async () => {
    readings = [c(1000, 1000)];
    expect(monitor.traffic(T0)).toEqual({ available: true, samples: [] });
    await flush();
    expect(monitor.traffic(T0).samples).toEqual([]);
    expect(reads).toBe(1);
  });

  it('calcula bytes por segundo entre duas leituras', async () => {
    readings = [c(1000, 500), c(3000, 1500)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0 + 2000);
    expect(monitor.traffic(T0 + 2000).samples).toEqual([
      { at: new Date(T0 + 2000).toISOString(), rxPerSecond: 1000, txPerSecond: 500 },
    ]);
  });

  it('um contador que volta a zero dá 0 e não valores negativos', async () => {
    readings = [c(9000, 9000), c(100, 50)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0 + 1000);
    const [sample] = monitor.traffic(T0 + 1000).samples;
    expect(sample).toMatchObject({ rxPerSecond: 0, txPerSecond: 0 });
  });

  it('guarda no máximo 60 pontos, os mais recentes', async () => {
    readings = [c(0, 0)];
    monitor.traffic(T0);
    await flush();
    for (let i = 1; i <= 70; i++) {
      readings = [c(i * 1000, 0)];
      monitor.traffic(T0 + i * 1000); // quem está a ver continua a pedir
      await monitor.tick(T0 + i * 1000);
    }
    const { samples } = monitor.traffic(T0 + 70_000);
    expect(samples).toHaveLength(60);
    expect(samples[0]!.at).toBe(new Date(T0 + 11_000).toISOString());
    expect(samples.at(-1)!.at).toBe(new Date(T0 + 70_000).toISOString());
  });

  it('deixa de medir 30 s sem pedidos e limpa o histórico', async () => {
    readings = [c(0, 0), c(1000, 1000)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0 + 1000);
    expect(monitor.traffic(T0 + 1000).samples).toHaveLength(1);
    const before = reads;
    await monitor.tick(T0 + 1000 + 30_001);
    expect(reads).toBe(before); // não leu
    // Um novo pedido volta a ligar, com o histórico vazio.
    readings = [c(5, 5)];
    expect(monitor.traffic(T0 + 40_000).samples).toEqual([]);
  });

  it('continua a medir quando os pedidos continuam a chegar', async () => {
    readings = [c(0, 0), c(100, 100)];
    monitor.traffic(T0);
    await flush();
    monitor.traffic(T0 + 25_000);
    await monitor.tick(T0 + 40_000); // 15 s desde o último pedido
    expect(monitor.traffic(T0 + 40_000).samples).toHaveLength(1);
  });

  it('available é false quando a leitura falha', async () => {
    readings = [null];
    monitor.traffic(T0);
    await flush();
    expect(monitor.traffic(T0)).toEqual({ available: false, samples: [] });
  });

  it('volta a available true quando a leitura passa a funcionar', async () => {
    readings = [null, c(1, 1)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0 + 1000);
    expect(monitor.traffic(T0 + 1000).available).toBe(true);
  });

  it('o histórico devolvido é uma cópia', async () => {
    readings = [c(0, 0), c(10, 10)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0 + 1000);
    monitor.traffic(T0 + 1000).samples.length = 0;
    expect(monitor.traffic(T0 + 1000).samples).toHaveLength(1);
  });

  it('uma leitura no mesmo instante não dá ponto (sem dividir por zero)', async () => {
    readings = [c(0, 0), c(500, 500)];
    monitor.traffic(T0);
    await flush();
    await monitor.tick(T0);
    expect(monitor.traffic(T0).samples).toEqual([]);
  });
});

describe('testInternet', () => {
  let clock: number;

  beforeEach(() => {
    clock = 0;
    vi.spyOn(performance, 'now').mockImplementation(() => clock);
  });
  afterEach(() => vi.restoreAllMocks());

  /** Fetch falso: cada pedido faz avançar o relógio o tempo indicado. */
  const fakeFetch = (durations: number[], bodies: number[] = []) => {
    const calls: { url: string; method: string }[] = [];
    const fn = (async (url: string | URL | Request, init?: RequestInit) => {
      const i = calls.length;
      calls.push({ url: String(url), method: init?.method ?? 'GET' });
      clock += durations[i] ?? 0;
      return new Response(new Uint8Array(bodies[i] ?? 0));
    }) as typeof fetch;
    return { fn, calls };
  };

  it('a latência é o mínimo de 5 pedidos', async () => {
    const { fn } = fakeFetch([50, 30, 20, 40, 60, 1000, 1000]);
    const r = await testInternet({ downloadBytes: 10, uploadBytes: 10, fetchFn: fn });
    expect(r.latencyMs).toBe(20);
  });

  it('calcula a velocidade de descarga e de envio em Mbps', async () => {
    // 2 500 000 bytes em 1 s = 20 Mbps; 1 000 000 bytes em 2 s = 4 Mbps
    const { fn } = fakeFetch([5, 5, 5, 5, 5, 1000, 2000], [0, 0, 0, 0, 0, 2_500_000, 0]);
    const r = await testInternet({ downloadBytes: 2_500_000, uploadBytes: 1_000_000, fetchFn: fn });
    expect(r.downloadMbps).toBe(20);
    expect(r.uploadMbps).toBe(4);
    expect(r.server).toBe('speed.cloudflare.com');
    expect(Number.isNaN(Date.parse(r.testedAt))).toBe(false);
  });

  it('usa os bytes recebidos (e não os pedidos) para a descarga', async () => {
    const { fn } = fakeFetch([0, 0, 0, 0, 0, 1000, 1000], [0, 0, 0, 0, 0, 1_250_000, 0]);
    const r = await testInternet({ downloadBytes: 9_999_999, uploadBytes: 10, fetchFn: fn });
    expect(r.downloadMbps).toBe(10);
  });

  it('faz 5 pedidos de latência, 1 descarga e 1 envio (POST)', async () => {
    const { fn, calls } = fakeFetch([]);
    await testInternet({ downloadBytes: 123, uploadBytes: 10, fetchFn: fn });
    expect(calls).toHaveLength(7);
    expect(calls.slice(0, 5).every((x) => x.url.endsWith('/__down?bytes=0'))).toBe(true);
    expect(calls[5]!.url).toContain('/__down?bytes=123');
    expect(calls[6]).toMatchObject({ method: 'POST' });
    expect(calls[6]!.url).toContain('/__up');
  });

  it('tempos a zero dão 0 Mbps em vez de infinito', async () => {
    const { fn } = fakeFetch([]);
    const r = await testInternet({ downloadBytes: 10, uploadBytes: 10, fetchFn: fn });
    expect(r.downloadMbps).toBe(0);
    expect(r.uploadMbps).toBe(0);
  });

  it('propaga o erro quando um pedido falha', async () => {
    const fn = (async () => {
      throw new Error('sem rede');
    }) as unknown as typeof fetch;
    await expect(testInternet({ fetchFn: fn })).rejects.toThrow('sem rede');
  });
});
