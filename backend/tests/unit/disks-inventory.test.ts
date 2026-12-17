import { describe, expect, it } from 'vitest';
import {
  diskIdentity,
  parseLsblk,
  parseMacDisks,
  parseWindowsDisks,
  systemRunner,
} from '../../src/modules/disks/disks.inventory.ts';

const GB = 1_000_000_000;

describe('parseLsblk', () => {
  const lsblk = (blockdevices: unknown[]) => JSON.stringify({ blockdevices });
  const disk = (extra: object = {}) => ({
    name: 'sdb',
    path: '/dev/sdb',
    size: 4000 * GB,
    type: 'disk',
    model: ' WDC Red ',
    serial: ' SN1 ',
    tran: 'sata',
    rota: true,
    ...extra,
  });

  it('lê um disco vazio sem bloqueio nem dados', () => {
    const [d] = parseLsblk(lsblk([disk()]));
    expect(d).toMatchObject({
      id: '/dev/sdb',
      stableId: '/dev/sdb',
      model: 'WDC Red',
      serial: 'SN1',
      sizeBytes: 4000 * GB,
      kind: 'hdd',
      hasData: false,
      blocked: null,
      partitions: [],
    });
  });

  it.each(['/', '/boot', '/boot/efi', '[SWAP]'])(
    'marca como sistema o disco com uma partição montada em %s',
    (mountpoint) => {
      const [d] = parseLsblk(
        lsblk([disk({ children: [{ name: 'sdb1', size: GB, type: 'part', mountpoint }] })]),
      );
      expect(d!.blocked).toBe('system');
    },
  );

  it('marca como montado o disco montado noutro sítio', () => {
    const [d] = parseLsblk(
      lsblk([
        disk({
          children: [
            { name: 'sdb1', size: GB, type: 'part', mountpoint: '/mnt/dados', fstype: 'ext4' },
          ],
        }),
      ]),
    );
    expect(d!.blocked).toBe('mounted');
    expect(d!.partitions[0]!.mount).toBe('/mnt/dados');
  });

  it('o sistema tem prioridade sobre uma montagem qualquer', () => {
    const [d] = parseLsblk(
      lsblk([
        disk({
          children: [
            { name: 'sdb1', size: GB, type: 'part', mountpoint: '/mnt/x' },
            { name: 'sdb2', size: GB, type: 'part', mountpoint: '/' },
          ],
        }),
      ]),
    );
    expect(d!.blocked).toBe('system');
  });

  it.each(['zfs_member', 'linux_raid_member'])(
    'marca como conjunto o disco com uma partição %s',
    (fstype) => {
      const [d] = parseLsblk(
        lsblk([disk({ children: [{ name: 'sdb1', size: GB, type: 'part', fstype }] })]),
      );
      expect(d!.blocked).toBe('pool');
      expect(d!.hasData).toBe(true);
    },
  );

  it('ignora zram, loop e ram e tudo o que não é disco', () => {
    const result = parseLsblk(
      lsblk([
        disk({ name: 'zram0', path: '/dev/zram0' }),
        disk({ name: 'loop3', path: '/dev/loop3' }),
        disk({ name: 'ram0', path: '/dev/ram0' }),
        disk({ name: 'sr0', path: '/dev/sr0', type: 'rom' }),
        disk(),
      ]),
    );
    expect(result.map((d) => d.id)).toEqual(['/dev/sdb']);
  });

  it.each([
    [{ tran: 'usb', rota: true }, 'usb'],
    [{ tran: 'nvme', rota: false }, 'nvme'],
    [{ name: 'nvme0n1', path: '/dev/nvme0n1', tran: null, rota: false }, 'nvme'],
    [{ tran: 'sata', rota: false }, 'ssd'],
    [{ tran: 'sata', rota: '0' }, 'ssd'],
    [{ tran: 'sata', rota: '1' }, 'hdd'],
    [{ tran: null, rota: null }, 'unknown'],
  ])('deteta o tipo de disco %j como %s', (extra, kind) => {
    const [d] = parseLsblk(lsblk([disk(extra)]));
    expect(d!.kind).toBe(kind);
  });

  it('percorre partições aninhadas (LVM, crypt)', () => {
    const [d] = parseLsblk(
      lsblk([
        disk({
          children: [
            {
              name: 'sdb1',
              size: GB,
              type: 'part',
              children: [{ name: 'vg-root', size: GB, type: 'lvm', mountpoint: '/' }],
            },
          ],
        }),
      ]),
    );
    expect(d!.partitions.map((p) => p.name)).toEqual(['/dev/sdb1', '/dev/vg-root']);
    expect(d!.blocked).toBe('system');
  });

  it('usa o nome estável de /dev/disk/by-id quando existe', () => {
    const [d] = parseLsblk(lsblk([disk()]), new Map([['/dev/sdb', '/dev/disk/by-id/ata-WDC-SN1']]));
    expect(d!.stableId).toBe('/dev/disk/by-id/ata-WDC-SN1');
    expect(d!.id).toBe('/dev/sdb');
  });

  it('considera que há dados quando o disco inteiro tem um sistema de ficheiros', () => {
    const [d] = parseLsblk(lsblk([disk({ fstype: 'ext4' })]));
    expect(d!.hasData).toBe(true);
    expect(d!.blocked).toBeNull();
  });

  it('usa o nome do dispositivo quando não há modelo nem caminho', () => {
    const [d] = parseLsblk(lsblk([{ name: 'sdc', size: '1000', type: 'disk', model: null }]));
    expect(d).toMatchObject({ id: '/dev/sdc', model: 'sdc', sizeBytes: 1000, serial: null });
  });

  it('devolve lista vazia sem blockdevices', () => {
    expect(parseLsblk('{}')).toEqual([]);
  });
});

describe('parseWindowsDisks', () => {
  const win = (extra: object = {}) => ({
    Number: 1,
    Name: ' Seagate ',
    Serial: ' ABC ',
    Size: 2000 * GB,
    Bus: 'SATA',
    Media: 'HDD',
    IsBoot: false,
    IsSystem: false,
    Partitions: [],
    ...extra,
  });

  it('aceita um objeto único (o PowerShell não faz lista com um só disco)', () => {
    const result = parseWindowsDisks(JSON.stringify(win()));
    expect(result).toHaveLength(1);
    expect(result[0]).toMatchObject({
      id: '1',
      stableId: '1',
      model: 'Seagate',
      serial: 'ABC',
      kind: 'hdd',
      hasData: false,
      blocked: null,
    });
  });

  it('aceita uma lista de discos', () => {
    const result = parseWindowsDisks(JSON.stringify([win(), win({ Number: 2 })]));
    expect(result.map((d) => d.id)).toEqual(['1', '2']);
  });

  it('devolve lista vazia com texto vazio', () => {
    expect(parseWindowsDisks('')).toEqual([]);
    expect(parseWindowsDisks('  \r\n ')).toEqual([]);
  });

  it.each([{ IsBoot: true }, { IsSystem: true }])('marca %j como sistema', (extra) => {
    expect(parseWindowsDisks(JSON.stringify(win(extra)))[0]!.blocked).toBe('system');
  });

  it('trata a letra com carácter nulo como partição sem montagem', () => {
    const [d] = parseWindowsDisks(
      JSON.stringify(
        win({ Partitions: [{ Number: 1, Size: GB, Letter: '\u0000', Type: 'Basic' }] }),
      ),
    );
    expect(d!.partitions[0]!.mount).toBeNull();
    expect(d!.blocked).toBeNull();
    expect(d!.hasData).toBe(true);
  });

  it('marca como montado o disco com uma partição com letra', () => {
    const [d] = parseWindowsDisks(
      JSON.stringify(
        win({
          Partitions: [{ Number: 2, Size: GB, Letter: 'E', FileSystem: 'NTFS', Label: 'Dados' }],
        }),
      ),
    );
    expect(d!.blocked).toBe('mounted');
    expect(d!.partitions[0]).toMatchObject({
      name: 'Partição 2',
      mount: 'E:\\',
      type: 'NTFS',
      label: 'Dados',
    });
  });

  it.each([
    [{ Bus: 'USB', Media: 'SSD' }, 'usb'],
    [{ Bus: 'NVMe', Media: 'SSD' }, 'nvme'],
    [{ Bus: 'SATA', Media: 'SSD' }, 'ssd'],
    [{ Bus: 'SATA', Media: 'HDD' }, 'hdd'],
    [{ Bus: 'SATA', Media: 'Unspecified' }, 'unknown'],
  ])('deteta o tipo %j como %s', (extra, kind) => {
    expect(parseWindowsDisks(JSON.stringify(win(extra)))[0]!.kind).toBe(kind);
  });

  it('dá um nome por defeito quando falta o modelo', () => {
    const [d] = parseWindowsDisks(JSON.stringify(win({ Name: '', Serial: '' })));
    expect(d!.model).toBe('Disco 1');
    expect(d!.serial).toBeNull();
  });
});

describe('parseMacDisks', () => {
  const list = (entries: unknown[]) => JSON.stringify({ AllDisksAndPartitions: entries });
  const infos = (obj: Record<string, object>) =>
    new Map(Object.entries(obj).map(([k, v]) => [k, JSON.stringify(v)]));
  const entry = (extra: object = {}) => ({ DeviceIdentifier: 'disk2', Size: 1000 * GB, ...extra });

  it('lê um disco externo vazio', () => {
    const [d] = parseMacDisks(
      list([entry()]),
      infos({ disk2: { MediaName: ' Samsung T7 ', BusProtocol: 'USB', SolidState: true } }),
    );
    expect(d).toMatchObject({
      id: 'disk2',
      stableId: 'disk2',
      model: 'Samsung T7',
      kind: 'usb',
      sizeBytes: 1000 * GB,
      hasData: false,
      blocked: null,
    });
  });

  it('marca como sistema o disco interno com Apple_APFS', () => {
    const [d] = parseMacDisks(
      list([entry({ Partitions: [{ DeviceIdentifier: 'disk0s2', Content: 'Apple_APFS' }] })]),
      infos({ disk2: { Internal: true } }),
    );
    expect(d!.blocked).toBe('system');
  });

  it('não marca como sistema um disco externo com Apple_APFS não montado', () => {
    const [d] = parseMacDisks(
      list([entry({ Partitions: [{ DeviceIdentifier: 'disk2s2', Content: 'Apple_APFS' }] })]),
      infos({ disk2: { Internal: false } }),
    );
    expect(d!.blocked).toBeNull();
  });

  it('marca como sistema o disco com um volume montado em "/"', () => {
    const [d] = parseMacDisks(
      list([entry({ APFSVolumes: [{ DeviceIdentifier: 'disk3s1', MountPoint: '/' }] })]),
      infos({ disk2: {} }),
    );
    expect(d!.blocked).toBe('system');
  });

  it('marca como montado o disco montado noutro sítio', () => {
    const [d] = parseMacDisks(
      list([entry({ Partitions: [{ DeviceIdentifier: 'disk2s1', MountPoint: '/Volumes/X' }] })]),
      infos({ disk2: {} }),
    );
    expect(d!.blocked).toBe('mounted');
  });

  it('marca como conjunto o disco com Apple_RAID', () => {
    const [d] = parseMacDisks(
      list([entry({ Partitions: [{ DeviceIdentifier: 'disk2s2', Content: 'Apple_RAID' }] })]),
      infos({ disk2: {} }),
    );
    expect(d!.blocked).toBe('pool');
  });

  it('ignora a partição EFI (não conta como dados)', () => {
    const [d] = parseMacDisks(
      list([entry({ Partitions: [{ DeviceIdentifier: 'disk2s1', Content: 'EFI' }] })]),
      infos({ disk2: {} }),
    );
    expect(d!.partitions).toEqual([]);
    expect(d!.hasData).toBe(false);
  });

  it('aguenta informação em falta (sem info do disco)', () => {
    const [d] = parseMacDisks(list([{ DeviceIdentifier: 'disk5' }]), new Map());
    expect(d).toMatchObject({ model: 'disk5', kind: 'unknown', sizeBytes: 0, blocked: null });
  });

  it.each([
    [{ BusProtocol: 'PCI-Express' }, 'nvme'],
    [{ SolidState: true }, 'ssd'],
    [{ SolidState: false }, 'hdd'],
  ])('deteta o tipo %j como %s', (info, kind) => {
    const [d] = parseMacDisks(list([entry()]), infos({ disk2: info }));
    expect(d!.kind).toBe(kind);
  });
});

describe('diskIdentity', () => {
  const base = { id: '/dev/sdb', serial: 'S1', sizeBytes: 100, model: 'M' };

  it('junta id, série, tamanho e modelo', () => {
    expect(diskIdentity(base)).toBe('/dev/sdb|S1|100|M');
  });

  it('usa texto vazio quando não há número de série', () => {
    expect(diskIdentity({ ...base, serial: null })).toBe('/dev/sdb||100|M');
  });

  it('muda quando qualquer campo muda', () => {
    const id = diskIdentity(base);
    expect(diskIdentity({ ...base, serial: 'S2' })).not.toBe(id);
    expect(diskIdentity({ ...base, sizeBytes: 101 })).not.toBe(id);
    expect(diskIdentity({ ...base, model: 'N' })).not.toBe(id);
    expect(diskIdentity({ ...base, id: '/dev/sdc' })).not.toBe(id);
  });
});

// Only uses `node -e` (harmless): nothing that touches disks is ever called.
describe('systemRunner', () => {
  const node = process.execPath;

  it('devolve o que o programa escreveu', async () => {
    const r = await systemRunner(node, ['-e', 'process.stdout.write("ola")']);
    expect(r.stdout).toBe('ola');
  });

  it('entrega o texto de entrada ao stdin do programa', async () => {
    const r = await systemRunner(
      node,
      ['-e', 'process.stdin.on("data", (d) => process.stdout.write(String(d).toUpperCase()))'],
      'abc',
    );
    expect(r.stdout).toBe('ABC');
  });

  it('não bloqueia à espera de entrada quando não há texto', async () => {
    const r = await systemRunner(node, [
      '-e',
      'process.stdin.on("end", () => process.stdout.write("fim")); process.stdin.resume()',
    ]);
    expect(r.stdout).toBe('fim');
  });

  it('falha com o stderr na mensagem quando o código de saída não é 0', async () => {
    await expect(
      systemRunner(node, ['-e', 'console.error("deu mal"); process.exit(3)']),
    ).rejects.toMatchObject({
      message: 'deu mal',
      code: 3,
      stderr: expect.stringContaining('deu mal'),
    });
  });

  it('falha com mensagem genérica quando não há stderr', async () => {
    await expect(systemRunner(node, ['-e', 'process.exit(2)'])).rejects.toThrow(/saiu com 2/);
  });

  it('falha quando o programa não existe (comando inventado, inofensivo)', async () => {
    await expect(systemRunner('programa-que-nao-existe-xyz', [])).rejects.toMatchObject({
      code: 'ENOENT',
    });
  });
});
