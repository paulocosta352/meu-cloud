import { describe, expect, it } from 'vitest';
import {
  parseSmartctl,
  parseWindowsDisks,
  parseZpoolList,
} from '../../src/modules/health/health.probes.ts';

describe('parseSmartctl', () => {
  const sata = {
    model_name: 'WDC WD40EFRX',
    serial_number: 'WD-123',
    user_capacity: { bytes: 4_000_000_000_000 },
    rotation_rate: 5400,
    smart_status: { passed: true },
    temperature: { current: 38 },
    power_on_time: { hours: 12000 },
    ata_smart_attributes: {
      table: [
        { id: 5, raw: { value: 2 } },
        { id: 9, raw: { value: 12000 } },
        { id: 197, raw: { value: 3 } },
        { id: 198, raw: { value: 4 } },
      ],
    },
  };

  it('lê um disco SATA mecânico e soma os atributos 5, 197 e 198', () => {
    expect(parseSmartctl('/dev/sda', sata)).toEqual({
      id: '/dev/sda',
      name: 'WDC WD40EFRX',
      serial: 'WD-123',
      kind: 'hdd',
      sizeBytes: 4_000_000_000_000,
      status: 'ok',
      temperatureC: 38,
      powerOnHours: 12000,
      wearPercent: null,
      badSectors: 9,
    });
  });

  it('rotation_rate 0 é um SSD', () => {
    expect(parseSmartctl('/dev/sdb', { ...sata, rotation_rate: 0 }).kind).toBe('ssd');
  });

  it('sem rotation_rate o tipo é desconhecido', () => {
    const semRotacao = { ...sata, rotation_rate: undefined };
    expect(parseSmartctl('/dev/sdb', semRotacao).kind).toBe('unknown');
  });

  it('tabela ATA sem atributos de setores dá 0 setores estragados', () => {
    const disk = parseSmartctl('/dev/sda', {
      ...sata,
      ata_smart_attributes: { table: [{ id: 9, raw: { value: 5 } }] },
    });
    expect(disk.badSectors).toBe(0);
  });

  it('sem tabela ATA nem log NVMe os setores ficam null', () => {
    expect(parseSmartctl('/dev/sda', { smart_status: { passed: true } }).badSectors).toBeNull();
  });

  it('lê um NVMe: desgaste, erros de média e capacidade', () => {
    const disk = parseSmartctl('/dev/nvme0', {
      model_name: 'Samsung 980',
      device: { protocol: 'NVMe' },
      nvme_total_capacity: 1_000_000_000_000,
      smart_status: { passed: true },
      nvme_smart_health_information_log: {
        percentage_used: 7,
        media_errors: 3,
        critical_warning: 0,
      },
    });
    expect(disk.kind).toBe('nvme');
    expect(disk.wearPercent).toBe(7);
    expect(disk.badSectors).toBe(3);
    expect(disk.sizeBytes).toBe(1_000_000_000_000);
    expect(disk.status).toBe('ok');
  });

  it('critical_warning num NVMe torna o disco crítico mesmo com smart_status passed', () => {
    const disk = parseSmartctl('/dev/nvme0', {
      smart_status: { passed: true },
      nvme_smart_health_information_log: { critical_warning: 4 },
    });
    expect(disk.status).toBe('critical');
  });

  it('smart_status passed false é crítico', () => {
    expect(parseSmartctl('/dev/sda', { ...sata, smart_status: { passed: false } }).status).toBe(
      'critical',
    );
  });

  it('sem smart_status o estado é desconhecido', () => {
    expect(parseSmartctl('/dev/sda', { model_name: 'X' }).status).toBe('unknown');
  });

  it('sem nome usa model_family e depois o id', () => {
    expect(parseSmartctl('/dev/sda', { model_family: 'Família' }).name).toBe('Família');
    expect(parseSmartctl('/dev/sda', {}).name).toBe('/dev/sda');
  });

  it('campos em falta ficam null', () => {
    const disk = parseSmartctl('/dev/sda', {});
    expect(disk.serial).toBeNull();
    expect(disk.sizeBytes).toBeNull();
    expect(disk.temperatureC).toBeNull();
    expect(disk.powerOnHours).toBeNull();
  });
});

describe('parseWindowsDisks', () => {
  const disk = {
    Id: '0',
    Name: 'Samsung SSD',
    Serial: ' S123 ',
    Media: 'SSD',
    Bus: 'SATA',
    Health: 'Healthy',
    Size: 500_000_000_000,
    Temp: 35,
    Wear: 4,
    Hours: 900,
    Errors: 0,
  };

  it('lê um array de discos', () => {
    const disks = parseWindowsDisks(JSON.stringify([disk, { ...disk, Id: '1', Media: 'HDD' }]));
    expect(disks).toHaveLength(2);
    expect(disks[0]).toEqual({
      id: '0',
      name: 'Samsung SSD',
      serial: 'S123',
      kind: 'ssd',
      sizeBytes: 500_000_000_000,
      status: 'ok',
      temperatureC: 35,
      powerOnHours: 900,
      wearPercent: 4,
      badSectors: 0,
    });
    expect(disks[1]!.kind).toBe('hdd');
  });

  it('aceita um objeto único (1 só disco)', () => {
    const disks = parseWindowsDisks(JSON.stringify(disk));
    expect(disks).toHaveLength(1);
    expect(disks[0]!.id).toBe('0');
  });

  it.each([
    ['Healthy', 'ok'],
    ['Warning', 'warning'],
    ['Unhealthy', 'critical'],
    ['Outra', 'unknown'],
  ])('Health %s dá o estado %s', (health, status) => {
    expect(parseWindowsDisks(JSON.stringify({ ...disk, Health: health }))[0]!.status).toBe(status);
  });

  it('Bus NVMe dá tipo nvme, mesmo com Media SSD', () => {
    expect(parseWindowsDisks(JSON.stringify({ ...disk, Bus: 'NVMe' }))[0]!.kind).toBe('nvme');
  });

  it('Media desconhecido dá tipo unknown', () => {
    expect(parseWindowsDisks(JSON.stringify({ ...disk, Media: 'Unspecified' }))[0]!.kind).toBe(
      'unknown',
    );
  });

  it('temperatura 0 (desconhecida) fica null', () => {
    expect(parseWindowsDisks(JSON.stringify({ ...disk, Temp: 0 }))[0]!.temperatureC).toBeNull();
  });

  it('sem nome usa "Disco <id>" e número de série vazio fica null', () => {
    const d = parseWindowsDisks(JSON.stringify({ Id: '3', Name: ' ', Serial: ' ' }))[0]!;
    expect(d.name).toBe('Disco 3');
    expect(d.serial).toBeNull();
  });

  it('texto vazio dá lista vazia', () => {
    expect(parseWindowsDisks('')).toEqual([]);
    expect(parseWindowsDisks('  \r\n ')).toEqual([]);
  });
});

describe('parseZpoolList', () => {
  it('lê pools separados por tabs', () => {
    expect(parseZpoolList('tank\tONLINE\t42\nbackup\tDEGRADED\t91\n')).toEqual([
      { name: 'tank', state: 'ONLINE', capacityPercent: 42 },
      { name: 'backup', state: 'DEGRADED', capacityPercent: 91 },
    ]);
  });

  it('texto vazio dá lista vazia', () => {
    expect(parseZpoolList('')).toEqual([]);
  });

  it('ignora linhas incompletas', () => {
    expect(parseZpoolList('so-nome\n\ntank\tONLINE\t5')).toEqual([
      { name: 'tank', state: 'ONLINE', capacityPercent: 5 },
    ]);
  });

  it('capacidade inválida dá 0 e o estado vai para maiúsculas', () => {
    expect(parseZpoolList('tank\tonline\t-')).toEqual([
      { name: 'tank', state: 'ONLINE', capacityPercent: 0 },
    ]);
  });
});
