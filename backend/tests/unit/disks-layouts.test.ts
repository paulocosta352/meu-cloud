import { describe, expect, it } from 'vitest';
import type { PhysicalDisk } from '../../src/modules/disks/disks.inventory.ts';
import {
  availableLayouts,
  capacity,
  createSteps,
  describeStep,
  mountFor,
  validPoolName,
} from '../../src/modules/disks/disks.layouts.ts';

const TB = 1_000_000_000_000;

function disk(id: string, extra: Partial<PhysicalDisk> = {}): PhysicalDisk {
  return {
    id,
    stableId: `/dev/disk/by-id/ata-${id.split('/').pop()}`,
    model: `Modelo ${id}`,
    serial: null,
    sizeBytes: TB,
    kind: 'hdd',
    partitions: [],
    hasData: false,
    blocked: null,
    ...extra,
  };
}

describe('availableLayouts', () => {
  it('não dá nada sem discos', () => {
    expect(availableLayouts('linux', 0)).toEqual([]);
  });

  it('um disco só pode ser "single"', () => {
    for (const p of ['linux', 'win32', 'darwin'] as const) {
      expect(availableLayouts(p, 1)).toEqual(['single']);
    }
  });

  it('dois discos dão espelho em todos os sistemas', () => {
    for (const p of ['linux', 'win32', 'darwin'] as const) {
      expect(availableLayouts(p, 2)).toEqual(['mirror']);
    }
  });

  it('três discos dão espelho e paridade no Linux e Windows, só espelho no macOS', () => {
    expect(availableLayouts('linux', 3)).toEqual(['mirror', 'parity']);
    expect(availableLayouts('win32', 3)).toEqual(['mirror', 'parity']);
    expect(availableLayouts('darwin', 3)).toEqual(['mirror']);
  });

  it('quatro discos dão paridade dupla só no Linux', () => {
    expect(availableLayouts('linux', 4)).toEqual(['mirror', 'parity', 'parity2']);
    expect(availableLayouts('win32', 4)).toEqual(['mirror', 'parity']);
    expect(availableLayouts('darwin', 4)).toEqual(['mirror']);
  });
});

describe('capacity', () => {
  it('single: o tamanho do disco, sem tolerância', () => {
    expect(capacity('linux', 'single', [3 * TB])).toEqual({ usableBytes: 3 * TB, tolerates: 0 });
  });

  it('espelho (Linux/macOS): o disco mais pequeno e tolera n-1', () => {
    expect(capacity('linux', 'mirror', [2 * TB, 4 * TB])).toEqual({
      usableBytes: 2 * TB,
      tolerates: 1,
    });
    expect(capacity('darwin', 'mirror', [4 * TB, 4 * TB, 3 * TB])).toEqual({
      usableBytes: 3 * TB,
      tolerates: 2,
    });
  });

  it('espelho no Windows: duas cópias espalhadas pelos discos, tolera 1', () => {
    expect(capacity('win32', 'mirror', [2 * TB, 2 * TB, 2 * TB])).toEqual({
      usableBytes: 3 * TB,
      tolerates: 1,
    });
    expect(capacity('win32', 'mirror', [1 * TB, 3 * TB])).toEqual({
      usableBytes: 1 * TB,
      tolerates: 1,
    });
  });

  it('paridade: (n-1) vezes o mais pequeno, tolera 1', () => {
    expect(capacity('linux', 'parity', [2 * TB, 2 * TB, 3 * TB])).toEqual({
      usableBytes: 4 * TB,
      tolerates: 1,
    });
  });

  it('paridade dupla: (n-2) vezes o mais pequeno, tolera 2', () => {
    expect(capacity('linux', 'parity2', [2 * TB, 2 * TB, 2 * TB, 5 * TB])).toEqual({
      usableBytes: 4 * TB,
      tolerates: 2,
    });
  });
});

describe('validPoolName', () => {
  it.each(['tank', 'dados2', 'abc', 'a' + '1'.repeat(23)])('aceita "%s"', (n) => {
    expect(validPoolName(n)).toBe(true);
  });

  it.each([
    ['ab', 'curto demais'],
    ['a' + '1'.repeat(24), 'comprido demais'],
    ['Tank', 'maiúsculas'],
    ['1tank', 'começa por número'],
    ['meu-pool', 'hífen'],
    ['meu pool', 'espaço'],
    ['', 'vazio'],
    ['mirror', 'reservado'],
    ['mirror1', 'começa por reservado'],
    ['raidz', 'reservado'],
    ['raidz2', 'reservado'],
    ['draid', 'reservado'],
    ['spare', 'reservado'],
    ['log', 'reservado'],
    ['cache', 'reservado'],
    ['special', 'reservado'],
    ['dedup', 'reservado'],
  ])('rejeita "%s" (%s)', (n) => {
    expect(validPoolName(n)).toBe(false);
  });
});

describe('mountFor', () => {
  it('Linux monta em /srv/<nome>', () => {
    expect(mountFor('linux', 'tank')).toBe('/srv/tank');
  });
  it('macOS monta em /Volumes/<nome>', () => {
    expect(mountFor('darwin', 'tank')).toBe('/Volumes/tank');
  });
  it('Windows não sabe a letra antes de criar', () => {
    expect(mountFor('win32', 'tank')).toBeNull();
  });
});

describe('createSteps (linux)', () => {
  const a = disk('/dev/sda');
  const b = disk('/dev/sdb');
  const c = disk('/dev/sdc');
  const d = disk('/dev/sdd');

  it('single: só o zpool create, com o nome estável e sem vdev', () => {
    const steps = createSteps('linux', 'single', [a], 'tank');
    expect(steps).toHaveLength(1);
    expect(steps[0]!.cmd).toBe('zpool');
    expect(steps[0]!.args).toEqual([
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
      '/srv/tank',
      'tank',
      a.stableId,
    ]);
  });

  it.each([
    ['mirror', 'mirror', [a, b]],
    ['parity', 'raidz1', [a, b, c]],
    ['parity2', 'raidz2', [a, b, c, d]],
  ] as const)('%s usa o vdev %s com todos os discos pelo stableId', (layout, vdev, disks) => {
    const [step] = createSteps('linux', layout, [...disks], 'tank');
    const args = step!.args;
    const i = args.indexOf('tank');
    expect(args.slice(i + 1)).toEqual([vdev, ...disks.map((x) => x.stableId)]);
  });

  it('apaga (wipefs) só os discos com dados, antes de criar o pool', () => {
    const withData = disk('/dev/sdb', { hasData: true });
    const steps = createSteps('linux', 'mirror', [a, withData], 'tank');
    expect(steps.map((s) => s.cmd)).toEqual(['wipefs', 'zpool']);
    expect(steps[0]!.args).toEqual(['-a', '/dev/sdb']);
  });

  it('sem discos com dados não há nenhum wipefs', () => {
    const steps = createSteps('linux', 'mirror', [a, b], 'tank');
    expect(steps.some((s) => s.cmd === 'wipefs')).toBe(false);
  });
});

describe('createSteps (win32)', () => {
  const a = disk('1');
  const b = disk('2');
  const c = disk('3');

  it('single: inicializa o disco certo e formata com o nome', () => {
    const steps = createSteps('win32', 'single', [a], 'tank');
    expect(steps).toHaveLength(1);
    expect(steps[0]!.cmd).toBe('powershell.exe');
    const script = steps[0]!.args.at(-1)!;
    expect(script).toContain('Initialize-Disk -Number 1 -PartitionStyle GPT');
    expect(script).toContain("-NewFileSystemLabel 'tank'");
    expect(steps[0]!.args.slice(0, 3)).toEqual(['-NoProfile', '-NonInteractive', '-Command']);
  });

  it('Clear-Disk só nos discos com dados e antes do resto', () => {
    const steps = createSteps('win32', 'mirror', [a, disk('2', { hasData: true })], 'tank');
    const scripts = steps.map((s) => s.args.at(-1)!);
    expect(scripts).toHaveLength(2);
    expect(scripts[0]).toContain('Clear-Disk -Number 2 -RemoveData');
    expect(scripts[0]).not.toContain('Number 1');
    expect(scripts[1]).not.toContain('Clear-Disk');
  });

  it('sem dados não há Clear-Disk', () => {
    const steps = createSteps('win32', 'mirror', [a, b], 'tank');
    expect(steps.some((s) => s.args.at(-1)!.includes('Clear-Disk'))).toBe(false);
  });

  it('espelho: Storage Spaces com resiliência Mirror e os números dos discos', () => {
    const script = createSteps('win32', 'mirror', [a, b], 'tank')[0]!.args.at(-1)!;
    expect(script).toContain("@('1','2')");
    expect(script).toContain('New-StoragePool -FriendlyName');
    expect(script).toContain('-ResiliencySettingName Mirror');
  });

  it('paridade: resiliência Parity com os três discos', () => {
    const script = createSteps('win32', 'parity', [a, b, c], 'tank')[0]!.args.at(-1)!;
    expect(script).toContain("@('1','2','3')");
    expect(script).toContain('-ResiliencySettingName Parity');
  });

  it('converte o número do disco em número (nada de texto solto no script)', () => {
    const script = createSteps('win32', 'single', [disk('1; calc')], 'tank')[0]!.args.at(-1)!;
    expect(script).toContain('-Number NaN');
    expect(script).not.toContain('calc');
  });
});

describe('createSteps (darwin)', () => {
  it('single: diskutil eraseDisk APFS com o nome', () => {
    const [step] = createSteps('darwin', 'single', [disk('disk2')], 'tank');
    expect(step).toMatchObject({
      cmd: 'diskutil',
      args: ['eraseDisk', 'APFS', 'tank', 'GPT', 'disk2'],
    });
  });

  it('espelho: diskutil appleRAID create mirror com os discos', () => {
    const steps = createSteps('darwin', 'mirror', [disk('disk2'), disk('disk3')], 'tank');
    expect(steps).toHaveLength(1);
    expect(steps[0]).toMatchObject({
      cmd: 'diskutil',
      args: ['appleRAID', 'create', 'mirror', 'tank', 'JHFS+', 'disk2', 'disk3'],
    });
  });

  it('com dados não acrescenta passos de apagar (o diskutil já apaga)', () => {
    const steps = createSteps('darwin', 'single', [disk('disk2', { hasData: true })], 'tank');
    expect(steps).toHaveLength(1);
  });
});

describe('createSteps (sistema desconhecido)', () => {
  it('não devolve nenhum comando', () => {
    expect(createSteps('freebsd', 'single', [disk('ada0')], 'tank')).toEqual([]);
  });
});

describe('describeStep', () => {
  it('junta o comando e os argumentos', () => {
    expect(describeStep({ label: 'x', cmd: 'zpool', args: ['create', 'tank'] })).toBe(
      'zpool create tank',
    );
  });

  it('põe aspas nos argumentos com espaços, aspas, $, ; ou |', () => {
    const out = describeStep({
      label: 'x',
      cmd: 'cmd',
      args: ['a b', 'c"d', '$x', 'p;q', 'r|s', 'simples'],
    });
    expect(out).toBe('cmd "a b" "c\\"d" "$x" "p;q" "r|s" simples');
  });
});
