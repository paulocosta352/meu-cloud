import { describe, expect, it } from 'vitest';
import type { PhysicalDisk } from '../../src/modules/disks/disks.inventory.ts';
import {
  parseAppleRaidList,
  parseWindowsPool,
  parseZpoolStatus,
  replaceSteps,
  type PoolMember,
} from '../../src/modules/disks/disks.repair.ts';

// SEGURANÇA: só funções puras; nenhum comando corre aqui.

const ONLINE = [
  '  pool: tank',
  ' state: ONLINE',
  '  scan: scrub repaired 0B in 00:10:00 with 0 errors',
  'config:',
  '',
  '\tNAME                          STATE     READ WRITE CKSUM',
  '\ttank                          ONLINE       0     0     0',
  '\t  mirror-0                    ONLINE       0     0     0',
  '\t    /dev/disk/by-id/ata-A-part1  ONLINE       0     0     0',
  '\t    /dev/disk/by-id/ata-B-part1  ONLINE       0     0     0',
  '',
  'errors: No known data errors',
].join('\n');

describe('parseZpoolStatus', () => {
  it('lê um conjunto ONLINE com os dois discos, sem o conjunto nem o grupo mirror-0', () => {
    const d = parseZpoolStatus(ONLINE);
    expect(d.name).toBe('tank');
    expect(d.state).toBe('ONLINE');
    expect(d.resilver).toBeNull();
    expect(d.members.map((m) => [m.id, m.state, m.ok])).toEqual([
      ['/dev/disk/by-id/ata-A-part1', 'ONLINE', true],
      ['/dev/disk/by-id/ata-B-part1', 'ONLINE', true],
    ]);
  });

  it('DEGRADED: o disco UNAVAIL não está ok e mostra o "was /dev/..."', () => {
    const text = [
      '  pool: tank',
      ' state: DEGRADED',
      'config:',
      '\tNAME        STATE     READ WRITE CKSUM',
      '\ttank        DEGRADED     0     0     0',
      '\t  mirror-0  DEGRADED     0     0     0',
      '\t    /dev/sdb1  ONLINE       0     0     0',
      '\t    1234567890  UNAVAIL      0     0     0  was /dev/sdc1',
      'errors: No known data errors',
    ].join('\n');
    const d = parseZpoolStatus(text);
    expect(d.state).toBe('DEGRADED');
    expect(d.members).toEqual([
      { id: '/dev/sdb1', name: '/dev/sdb1', state: 'ONLINE', ok: true },
      { id: '1234567890', name: '1234567890 (/dev/sdc1)', state: 'UNAVAIL', ok: false },
    ]);
  });

  it('resilver em curso: lê a percentagem e o tempo que falta', () => {
    const text = [
      '  pool: tank',
      ' state: DEGRADED',
      '  scan: resilver in progress since Mon Nov 30 10:00:00 2026',
      '\t10G scanned, 4G resilvered, 38.5% done, 00:12:34 to go',
      'config:',
      '\ttank  DEGRADED 0 0 0',
      '\t  raidz1-0  DEGRADED 0 0 0',
      '\t    /dev/sdb  ONLINE 0 0 0',
      '\t    /dev/sdc  ONLINE 0 0 0',
      'errors: No known data errors',
    ].join('\n');
    const d = parseZpoolStatus(text);
    expect(d.resilver).toEqual({ active: true, percent: 38.5, eta: '00:12:34' });
    expect(d.members.map((m) => m.id)).toEqual(['/dev/sdb', '/dev/sdc']);
  });

  it('resilver sem "to go" fica com eta null', () => {
    const text = [
      '  pool: tank',
      ' state: ONLINE',
      '  scan: resilver in progress since x',
      '\t50.0% done',
      'config:',
      '\ttank ONLINE 0 0 0',
      '\t  /dev/sdb ONLINE 0 0 0',
    ].join('\n');
    expect(parseZpoolStatus(text).resilver).toEqual({ active: true, percent: 50, eta: null });
  });

  it('um scrub terminado não conta como resilver', () => {
    expect(parseZpoolStatus(ONLINE).resilver).toBeNull();
  });

  it('ignora os grupos raidz1-0, raidz2-1 e spare', () => {
    const text = [
      '  pool: p',
      ' state: ONLINE',
      'config:',
      '\tp  ONLINE 0 0 0',
      '\t  raidz1-0  ONLINE 0 0 0',
      '\t    /dev/sdb  ONLINE 0 0 0',
      '\t  raidz2-1  ONLINE 0 0 0',
      '\t    /dev/sdc  ONLINE 0 0 0',
      '\t  spare  ONLINE 0 0 0',
    ].join('\n');
    expect(parseZpoolStatus(text).members.map((m) => m.id)).toEqual(['/dev/sdb', '/dev/sdc']);
  });

  it('aceita fins de linha CRLF', () => {
    const d = parseZpoolStatus(ONLINE.replaceAll('\n', '\r\n'));
    expect(d.name).toBe('tank');
    expect(d.state).toBe('ONLINE');
    expect(d.members).toHaveLength(2);
    expect(d.members.every((m) => !m.id.includes('\r') && !m.state.includes('\r'))).toBe(true);
  });

  it('texto vazio dá um conjunto sem discos', () => {
    expect(parseZpoolStatus('')).toEqual({ name: '', state: '?', members: [], resilver: null });
  });
});

describe('parseWindowsPool', () => {
  const disk = (n: number, health = 'Healthy', op = 'OK') => ({
    Name: `Disco ${n}`,
    Id: `ID${n}`,
    Health: health,
    Op: op,
  });
  const parse = (data: object) => parseWindowsPool('tank', JSON.stringify(data));

  it('lê uma lista de discos', () => {
    const d = parse({ State: 'Healthy', Job: null, Disks: [disk(1), disk(2)] });
    expect(d.name).toBe('tank');
    expect(d.state).toBe('Healthy');
    expect(d.members.map((m) => [m.id, m.name, m.ok])).toEqual([
      ['ID1', 'Disco 1', true],
      ['ID2', 'Disco 2', true],
    ]);
  });

  it('lê um objeto único (o PowerShell não faz lista com um só disco)', () => {
    const d = parse({ State: 'Healthy', Disks: disk(1) });
    expect(d.members).toHaveLength(1);
    expect(d.members[0]!.id).toBe('ID1');
  });

  it('sem discos dá lista vazia', () => {
    expect(parse({ State: 'Healthy' }).members).toEqual([]);
  });

  it('Job null: não há reconstrução', () => {
    expect(parse({ Job: null, Disks: [] }).resilver).toBeNull();
  });

  it('Job numérico: reconstrução ativa com a percentagem', () => {
    expect(parse({ Job: 42, Disks: [] }).resilver).toEqual({
      active: true,
      percent: 42,
      eta: null,
    });
  });

  it('Job 0 também conta como reconstrução a começar', () => {
    expect(parse({ Job: 0, Disks: [] }).resilver).toEqual({ active: true, percent: 0, eta: null });
  });

  it('disco que não está Healthy fica não-ok e mostra o estado operacional', () => {
    const d = parse({ State: 'Warning', Disks: [disk(1, 'Unhealthy', 'Lost Communication')] });
    expect(d.members[0]).toMatchObject({ ok: false, state: 'Unhealthy (Lost Communication)' });
  });

  it('estado em falta fica "?"', () => {
    expect(parse({ Disks: [] }).state).toBe('?');
  });
});

describe('parseAppleRaidList', () => {
  const SET = '9A3C1D2E-0000-4000-8000-ABCDEF012345';
  const LIST = [
    'AppleRAID sets (1 found)',
    '===============================================================================',
    'Name:                 Espelho',
    `Unique ID:            ${SET}`,
    'Type:                 Mirror',
    'Status:               Degraded',
    '-------------------------------------------------------------------------------',
    '#  DevNode   UUID                                  Status       Size',
    '-------------------------------------------------------------------------------',
    '0  disk2s2   7E0C1111-2222-4333-8444-555566667777  Online       999860912128 Bytes',
    '-  -none-    1F7B1111-2222-4333-8444-555566667777  Missing/Damaged',
    '1  disk4s2   C2D11111-2222-4333-8444-555566667777  38% (Rebuilding)  999860912128 Bytes',
  ].join('\n');

  it('lê nome, estado e o UUID do conjunto', () => {
    const d = parseAppleRaidList(LIST);
    expect(d.name).toBe('Espelho');
    expect(d.state).toBe('Degraded');
    expect(d.setId).toBe(SET);
  });

  it('o membro em falta (-none-) usa o UUID como nome e não está ok', () => {
    const m = parseAppleRaidList(LIST).members.find((x) => x.id.startsWith('1F7B'));
    expect(m).toEqual({
      id: '1F7B1111-2222-4333-8444-555566667777',
      name: '1F7B1111-2222-4333-8444-555566667777',
      state: 'Missing/Damaged',
      ok: false,
    });
  });

  it('membro Online está ok e mostra o devnode; o tamanho não entra no estado', () => {
    const m = parseAppleRaidList(LIST).members[0]!;
    expect(m).toMatchObject({ state: 'Online', ok: true });
    expect(m.name).toBe('disk2s2 (7E0C1111-2222-4333-8444-555566667777)');
  });

  it('"38% (Rebuilding)" dá reconstrução ativa a 38%', () => {
    const d = parseAppleRaidList(LIST);
    expect(d.resilver).toEqual({ active: true, percent: 38, eta: null });
    expect(d.members[2]).toMatchObject({ state: '38% (Rebuilding)', ok: false });
  });

  it('conjunto Online sem reconstrução', () => {
    const text = LIST.replace('Degraded', 'Online')
      .split('\n')
      .filter((l) => !l.includes('-none-') && !l.includes('Rebuilding'))
      .join('\n');
    const d = parseAppleRaidList(text);
    expect(d.state).toBe('Online');
    expect(d.resilver).toBeNull();
    expect(d.members).toHaveLength(1);
  });

  it('usa só o primeiro Name, Unique ID e Status', () => {
    const d = parseAppleRaidList(
      [LIST, 'Name: Outro', 'Unique ID: OUTRO', 'Status: Online'].join('\n'),
    );
    expect(d.name).toBe('Espelho');
    expect(d.setId).toBe(SET);
    expect(d.state).toBe('Degraded');
  });

  it('sem "Unique ID" o setId é null; aceita CRLF', () => {
    const d = parseAppleRaidList(LIST.replace(/Unique ID:.*\n/, '').replaceAll('\n', '\r\n'));
    expect(d.setId).toBeNull();
    expect(d.members[1]!.state).toBe('Missing/Damaged');
  });

  it('texto vazio dá conjunto vazio', () => {
    expect(parseAppleRaidList('')).toEqual({
      name: '',
      state: '?',
      members: [],
      resilver: null,
      setId: null,
    });
  });
});

describe('replaceSteps', () => {
  const disk = (over: Partial<PhysicalDisk> = {}): PhysicalDisk => ({
    id: '/dev/sdd',
    stableId: '/dev/disk/by-id/ata-NOVO',
    model: 'Novo',
    serial: 'N1',
    sizeBytes: 1000,
    kind: 'hdd',
    partitions: [],
    hasData: false,
    blocked: null,
    ...over,
  });
  const bad: PoolMember = { id: 'GUID1', name: 'GUID1 (/dev/sdc1)', state: 'UNAVAIL', ok: false };
  const good: PoolMember = { id: 'M1', name: 'M1', state: 'ONLINE', ok: true };

  it('linux sem dados: só o zpool replace, com o caminho estável do disco novo', () => {
    expect(replaceSteps('linux', 'tank', bad, disk())).toEqual([
      {
        label: expect.any(String),
        cmd: 'zpool',
        args: ['replace', '-f', 'tank', 'GUID1', '/dev/disk/by-id/ata-NOVO'],
      },
    ]);
  });

  it('linux com dados: wipefs primeiro e depois o zpool replace', () => {
    const steps = replaceSteps('linux', 'tank', bad, disk({ hasData: true }));
    expect(steps.map((s) => [s.cmd, s.args[0]])).toEqual([
      ['wipefs', '-a'],
      ['zpool', 'replace'],
    ]);
    expect(steps[0]!.args).toEqual(['-a', '/dev/sdd']);
  });

  it('win32 sem dados: juntar e retirar/reconstruir (2 passos), sem Clear-Disk', () => {
    const steps = replaceSteps('win32', 'tank', bad, disk({ id: '3' }));
    expect(steps).toHaveLength(2);
    expect(steps.every((s) => s.cmd === 'powershell.exe')).toBe(true);
    const scripts = steps.map((s) => s.args.at(-1)!);
    expect(scripts.join('\n')).not.toContain('Clear-Disk');
    expect(scripts[0]).toContain("-eq '3'");
    expect(scripts[0]).toContain("Add-PhysicalDisk -StoragePoolFriendlyName 'tank'");
    expect(scripts[1]).toContain("Get-PhysicalDisk -UniqueId 'GUID1'");
    expect(scripts[1]).toContain('Repair-VirtualDisk');
    expect(scripts[1]).toContain('Remove-PhysicalDisk');
  });

  it('win32 com dados: Clear-Disk do disco certo vem primeiro', () => {
    const steps = replaceSteps('win32', 'tank', bad, disk({ id: '3', hasData: true }));
    expect(steps).toHaveLength(3);
    expect(steps[0]!.args.at(-1)).toBe(
      'Clear-Disk -Number 3 -RemoveData -RemoveOEM -Confirm:$false',
    );
  });

  it('darwin com membro avariado: repairMirror e depois remove, com o UUID do conjunto', () => {
    const steps = replaceSteps('darwin', 'Espelho', bad, disk({ id: 'disk5' }), 'SET-UUID');
    expect(steps.map((s) => [s.cmd, ...s.args])).toEqual([
      ['diskutil', 'appleRAID', 'repairMirror', 'SET-UUID', 'disk5'],
      ['diskutil', 'appleRAID', 'remove', 'GUID1', 'SET-UUID'],
    ]);
  });

  it('darwin com membro ok: não há passos (não se tira um disco bom)', () => {
    expect(replaceSteps('darwin', 'Espelho', good, disk(), 'SET-UUID')).toEqual([]);
  });

  it('darwin sem UUID do conjunto: não há passos', () => {
    expect(replaceSteps('darwin', 'Espelho', bad, disk(), null)).toEqual([]);
    expect(replaceSteps('darwin', 'Espelho', bad, disk())).toEqual([]);
  });

  it('outra plataforma: não há passos', () => {
    expect(replaceSteps('freebsd', 'tank', bad, disk())).toEqual([]);
  });
});
