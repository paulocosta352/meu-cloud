import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppError } from '../../src/errors/app-error.ts';
import type { Runner } from '../../src/modules/disks/disks.inventory.ts';
import { DisksService } from '../../src/modules/disks/disks.service.ts';

// SEGURANÇA: nenhum destes testes corre comandos verdadeiros. O runner falso regista tudo o que
// recebe e falha com ENOENT para qualquer comando que não tenha sido preparado.

const GB = 1_000_000_000;
const PASSWORD = 'password-certa';

type Handler = (args: string[], input?: string) => string | Promise<string>;

interface Call {
  cmd: string;
  args: string[];
  input?: string;
}

class FakeRunner {
  readonly calls: Call[] = [];
  readonly handlers = new Map<string, Handler>();

  /** `key` = comando ("zpool") ou "comando subcomando" ("zpool list"). */
  on(key: string, handler: Handler | string): this {
    this.handlers.set(key, typeof handler === 'string' ? () => handler : handler);
    return this;
  }

  readonly run: Runner = async (cmd, args, input) => {
    this.calls.push({ cmd, args, input });
    const handler = this.handlers.get(`${cmd} ${args[0]}`) ?? this.handlers.get(cmd);
    if (!handler) {
      throw Object.assign(new Error(`${cmd}: comando não preparado`), { code: 'ENOENT' });
    }
    return { stdout: await handler(args, input), stderr: '' };
  };

  called(cmd: string): Call[] {
    return this.calls.filter((c) => c.cmd === cmd);
  }
}

// ------------------------------------------------------------------ Linux

interface LsblkDisk {
  name: string;
  size?: number;
  serial?: string;
  children?: object[];
  fstype?: string;
}

const lsblkText = (disks: LsblkDisk[]) =>
  JSON.stringify({
    blockdevices: disks.map((d) => ({
      name: d.name,
      path: `/dev/${d.name}`,
      size: d.size ?? 2000 * GB,
      type: 'disk',
      model: `Modelo ${d.name}`,
      serial: d.serial ?? `SN-${d.name}`,
      tran: 'sata',
      rota: true,
      fstype: d.fstype ?? null,
      children: d.children,
    })),
  });

const part = (name: string, extra: object = {}) => ({
  name,
  size: GB,
  type: 'part',
  ...extra,
});

function defaultLinuxDisks(): LsblkDisk[] {
  return [
    { name: 'sda', children: [part('sda1', { mountpoint: '/' })] },
    { name: 'sdb' },
    { name: 'sdc' },
    { name: 'sdd' },
    { name: 'sde', children: [part('sde1', { fstype: 'ext4' })] },
    { name: 'sdf', children: [part('sdf1', { mountpoint: '/mnt/x', fstype: 'ext4' })] },
    { name: 'sdg', children: [part('sdg1', { fstype: 'zfs_member' })] },
  ];
}

interface Setup {
  runner: FakeRunner;
  service: DisksService;
  migrationStart: ReturnType<typeof vi.fn>;
  verify: ReturnType<typeof vi.fn>;
  disks: { value: LsblkDisk[] };
  privileged: { value: boolean };
}

function setup(platform: NodeJS.Platform = 'linux', byIdDir?: string): Setup {
  const runner = new FakeRunner();
  const disks = { value: defaultLinuxDisks() };
  const privileged = { value: true };
  runner
    .on('lsblk', () => lsblkText(disks.value))
    .on('zpool version', 'zfs-2.2')
    .on('zpool create', 'ok')
    .on('wipefs', '');
  const migrationStart = vi.fn(() => ({ state: 'running' }));
  const verify = vi.fn(async (pw: string) => pw === PASSWORD);
  const service = new DisksService({
    users: { findById: (id: number) => (id === 1 ? { id: 1, passwordHash: 'hash' } : undefined) },
    hasher: { verify },
    migration: { start: migrationStart },
    runner: runner.run,
    platform,
    privileged: async () => privileged.value,
    ...(byIdDir ? { byIdDir } : { byIdDir: path.join(os.tmpdir(), 'meu-cloud-sem-by-id-xyz') }),
  } as never);
  return { runner, service, migrationStart, verify, disks, privileged };
}

async function settle(service: DisksService) {
  for (let i = 0; i < 500; i++) {
    if (service.status?.state !== 'running') return service.status;
    await new Promise((r) => setTimeout(r, 1));
  }
  throw new Error('o trabalho nunca acabou');
}

const createInput = (planId: string, over: object = {}) => ({
  planId,
  confirmName: 'tank',
  password: PASSWORD,
  userId: 1,
  ...over,
});

async function rejectsWith(promise: Promise<unknown>, code: string) {
  const err = await promise.then(
    () => null,
    (e: unknown) => e,
  );
  expect(err).toBeInstanceOf(AppError);
  expect((err as AppError).code).toBe(code);
}

// ------------------------------------------------------------------ testes

describe('DisksService.privileged', () => {
  it('usa a função injetada quando existe', async () => {
    const s = setup();
    s.privileged.value = false;
    expect(await s.service.privileged()).toBe(false);
    s.privileged.value = true;
    expect(await s.service.privileged()).toBe(true);
  });

  it('no Windows é admin quando "net session" funciona', async () => {
    const runner = new FakeRunner().on('net', 'ok');
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    expect(await service.privileged()).toBe(true);
    expect(runner.calls).toEqual([{ cmd: 'net', args: ['session'], input: undefined }]);
  });

  it('no Windows não é admin quando "net session" falha', async () => {
    const runner = new FakeRunner(); // não preparado: falha
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    expect(await service.privileged()).toBe(false);
  });

  it('no Linux/macOS pergunta o uid ao processo (root = 0)', async () => {
    const runner = new FakeRunner();
    const service = new DisksService({ runner: runner.run, platform: 'linux' } as never);
    expect(await service.privileged()).toBe(process.getuid?.() === 0);
    expect(runner.calls).toEqual([]);
  });
});

describe('DisksService.inventory (linux)', () => {
  it('lê e interpreta o lsblk', async () => {
    const s = setup();
    const disks = await s.service.inventory();
    expect(disks.map((d) => [d.id, d.blocked, d.hasData])).toEqual([
      ['/dev/sda', 'system', true],
      ['/dev/sdb', null, false],
      ['/dev/sdc', null, false],
      ['/dev/sdd', null, false],
      ['/dev/sde', null, true],
      ['/dev/sdf', 'mounted', true],
      ['/dev/sdg', 'pool', true],
    ]);
    expect(s.runner.calls.map((c) => c.cmd)).toEqual(['lsblk']);
  });

  it('sem pasta by-id usa /dev/sdX como nome estável', async () => {
    const s = setup();
    const [, b] = await s.service.inventory();
    expect(b!.stableId).toBe('/dev/sdb');
  });

  describe('com pasta by-id', () => {
    let dir: string;
    beforeEach(() => {
      dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-byid-'));
    });
    afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

    it('usa o nome by-id legível e ignora -partN e wwn-', async (ctx) => {
      const target = path.join(dir, 'sdb');
      fs.writeFileSync(target, '');
      const byId = path.join(dir, 'by-id');
      fs.mkdirSync(byId);
      try {
        fs.symlinkSync(target, path.join(byId, 'wwn-0x123'), 'file');
        fs.symlinkSync(target, path.join(byId, 'ata-WDC-SN1-part1'), 'file');
        fs.symlinkSync(target, path.join(byId, 'ata-WDC-SN1'), 'file');
      } catch {
        ctx.skip(); // Windows sem permissão para symlinks
        return;
      }
      const s = setup('linux', byId);
      const realPath = fs.realpathSync(target);
      s.runner.on('lsblk', () =>
        JSON.stringify({
          blockdevices: [{ name: 'sdb', path: realPath, size: GB, type: 'disk', rota: true }],
        }),
      );
      const [d] = await s.service.inventory();
      expect(d!.stableId).toBe(path.join(byId, 'ata-WDC-SN1'));
    });
  });
});

describe('DisksService.inventory (win32)', () => {
  it('corre o PowerShell e interpreta o JSON', async () => {
    const runner = new FakeRunner().on(
      'powershell.exe',
      JSON.stringify({ Number: 2, Name: 'Disco X', Size: GB, Bus: 'SATA', Media: 'SSD' }),
    );
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    const disks = await service.inventory();
    expect(disks).toHaveLength(1);
    expect(disks[0]).toMatchObject({ id: '2', kind: 'ssd' });
    expect(runner.calls[0]!.args.slice(0, 3)).toEqual([
      '-NoProfile',
      '-NonInteractive',
      '-Command',
    ]);
  });
});

describe('DisksService.inventory (darwin)', () => {
  it('converte os plists com plutil recebendo-os por stdin', async () => {
    const runner = new FakeRunner()
      .on('diskutil list', 'PLIST-LISTA')
      .on('diskutil info', 'PLIST-INFO')
      .on('plutil', (_args, input) =>
        input === 'PLIST-LISTA'
          ? JSON.stringify({
              WholeDisks: ['disk2'],
              AllDisksAndPartitions: [{ DeviceIdentifier: 'disk2', Size: GB }],
            })
          : JSON.stringify({ MediaName: 'Externo', BusProtocol: 'USB' }),
      );
    const service = new DisksService({ runner: runner.run, platform: 'darwin' } as never);
    const disks = await service.inventory();
    expect(disks).toHaveLength(1);
    expect(disks[0]).toMatchObject({ id: 'disk2', model: 'Externo', kind: 'usb' });
    const plutil = runner.called('plutil');
    expect(plutil.map((c) => c.input)).toEqual(['PLIST-LISTA', 'PLIST-INFO']);
    expect(plutil[0]!.args).toEqual(['-convert', 'json', '-o', '-', '-']);
    expect(runner.called('diskutil').map((c) => c.args)).toEqual([
      ['list', '-plist', 'physical'],
      ['info', '-plist', 'disk2'],
    ]);
  });

  it('sem discos físicos não pede informação nenhuma', async () => {
    const runner = new FakeRunner()
      .on('diskutil', 'x')
      .on('plutil', JSON.stringify({ WholeDisks: [], AllDisksAndPartitions: [] }));
    const service = new DisksService({ runner: runner.run, platform: 'darwin' } as never);
    expect(await service.inventory()).toEqual([]);
    expect(runner.called('diskutil')).toHaveLength(1);
  });
});

describe('DisksService.inventory (sistema desconhecido)', () => {
  it('devolve lista vazia sem correr nada', async () => {
    const runner = new FakeRunner();
    const service = new DisksService({ runner: runner.run, platform: 'freebsd' } as never);
    expect(await service.inventory()).toEqual([]);
    expect(runner.calls).toEqual([]);
  });
});

describe('DisksService.pools', () => {
  it('linux: junta zpool list com o ponto de montagem do zfs get', async () => {
    const s = setup();
    s.runner
      .on('zpool list', 'tank\t4000000000000\tONLINE\nbackup\t1000\tDEGRADED\n')
      .on('zfs get', (args) => (args.at(-1) === 'tank' ? '/srv/tank\n' : '-\n'));
    expect(await s.service.pools()).toEqual([
      { name: 'tank', health: 'ONLINE', sizeBytes: 4000000000000, mount: '/srv/tank' },
      { name: 'backup', health: 'DEGRADED', sizeBytes: 1000, mount: '-' },
    ]);
  });

  it('linux: se o zfs get falha, o ponto de montagem fica null', async () => {
    const s = setup();
    s.runner.on('zpool list', 'tank\t10\tONLINE\n'); // zfs não preparado: falha
    expect((await s.service.pools())[0]).toMatchObject({ name: 'tank', mount: null });
  });

  it('linux: ignora linhas vazias', async () => {
    const s = setup();
    s.runner.on('zpool list', '\n\n');
    expect(await s.service.pools()).toEqual([]);
  });

  it('linux: se o zpool falha devolve lista vazia', async () => {
    const s = setup();
    s.runner.handlers.delete('zpool version');
    expect(await s.service.pools()).toEqual([]);
  });

  it('win32: lê o JSON (objeto único ou lista) com a letra da unidade', async () => {
    const runner = new FakeRunner().on(
      'powershell.exe',
      JSON.stringify({ Name: 'tank', Health: 'Healthy', Size: 500, Letter: 'E' }),
    );
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    expect(await service.pools()).toEqual([
      { name: 'tank', health: 'Healthy', sizeBytes: 500, mount: 'E:\\' },
    ]);
    runner.on(
      'powershell.exe',
      JSON.stringify([
        { Name: 'a', Health: 'Healthy', Size: 1, Letter: '' },
        { Name: 'b', Health: 'Warning', Size: 2 },
      ]),
    );
    expect((await service.pools()).map((p) => [p.name, p.mount])).toEqual([
      ['a', null],
      ['b', null],
    ]);
  });

  it('win32: saída vazia dá lista vazia', async () => {
    const runner = new FakeRunner().on('powershell.exe', '');
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    expect(await service.pools()).toEqual([]);
  });

  it('darwin: lê Name e Status do appleRAID list', async () => {
    const text = [
      'AppleRAID sets (1 found)',
      '===============',
      'Name:                 tank',
      'Unique ID:            AAA',
      'Status:               Online',
      'Name:                 outro',
      'Status:               Degraded',
    ].join('\n');
    const runner = new FakeRunner().on('diskutil', text);
    const service = new DisksService({ runner: runner.run, platform: 'darwin' } as never);
    expect(await service.pools()).toEqual([
      { name: 'tank', health: 'Online', sizeBytes: null, mount: '/Volumes/tank' },
      { name: 'outro', health: 'Degraded', sizeBytes: null, mount: '/Volumes/outro' },
    ]);
  });

  it('darwin: falha dá lista vazia', async () => {
    const service = new DisksService({
      runner: new FakeRunner().run,
      platform: 'darwin',
    } as never);
    expect(await service.pools()).toEqual([]);
  });

  it('sistema desconhecido dá lista vazia', async () => {
    const service = new DisksService({
      runner: new FakeRunner().run,
      platform: 'freebsd',
    } as never);
    expect(await service.pools()).toEqual([]);
  });
});

describe('DisksService.overview', () => {
  it('junta o sistema, os privilégios, os discos e os conjuntos', async () => {
    const s = setup();
    s.runner.on('zpool list', 'tank\t10\tONLINE\n').on('zfs get', '/srv/tank');
    const o = await s.service.overview();
    expect(o.platform).toBe('linux');
    expect(o.privileged).toBe(true);
    expect(o.missingTool).toBeNull();
    expect(o.disks).toHaveLength(7);
    expect(o.pools.map((p) => p.name)).toEqual(['tank']);
  });

  it('diz "zfs" quando o zpool não está instalado (ENOENT)', async () => {
    const s = setup();
    s.runner.handlers.delete('zpool version');
    expect((await s.service.overview()).missingTool).toBe('zfs');
  });

  it('não diz que falta o ZFS por um erro que não é ENOENT', async () => {
    const s = setup();
    s.runner.on('zpool version', () => {
      throw new Error('módulo do kernel não carregado');
    });
    expect((await s.service.overview()).missingTool).toBeNull();
  });

  it('fora do Linux nunca falta ferramenta', async () => {
    const runner = new FakeRunner().on('powershell.exe', '');
    const service = new DisksService({
      runner: runner.run,
      platform: 'win32',
      privileged: async () => false,
    } as never);
    const o = await service.overview();
    expect(o).toMatchObject({ platform: 'win32', privileged: false, missingTool: null, disks: [] });
  });

  it('falha ao ler os discos propaga o erro', async () => {
    const s = setup();
    s.runner.on('lsblk', () => {
      throw new Error('lsblk avariou');
    });
    await expect(s.service.overview()).rejects.toThrow('lsblk avariou');
  });
});

describe('DisksService.plan', () => {
  const plan = (s: Setup, over: object = {}) =>
    s.service.plan({
      diskIds: ['/dev/sdb', '/dev/sdc'],
      layout: 'mirror',
      name: 'tank',
      wipe: [],
      ...over,
    });

  it('devolve o plano com espaço, tolerância, comandos, montagem e prazo', async () => {
    const s = setup();
    const p = await plan(s);
    expect(p).toMatchObject({
      name: 'tank',
      layout: 'mirror',
      usableBytes: 2000 * GB,
      tolerates: 1,
      mount: '/srv/tank',
    });
    expect(p.planId).toMatch(/^[0-9a-f]{32}$/);
    expect(p.disks.map((d) => d.id)).toEqual(['/dev/sdb', '/dev/sdc']);
    expect(p.commands).toEqual([
      expect.stringMatching(/^zpool create .* tank mirror \/dev\/sdb \/dev\/sdc$/),
    ]);
    expect(Date.parse(p.expiresAt)).toBeGreaterThan(Date.now());
    expect(Object.keys(p)).not.toContain('identities');
  });

  it('o plano não corre nada que apague (só lê os discos)', async () => {
    const s = setup();
    await plan(s);
    expect(s.runner.calls.map((c) => c.cmd)).toEqual(['lsblk']);
  });

  it('tira os espaços ao nome', async () => {
    const s = setup();
    expect((await plan(s, { name: '  tank ' })).name).toBe('tank');
  });

  it.each(['Tank', 'ab', 'mirror', 'com espaço', ''])('rejeita o nome "%s"', async (name) => {
    const s = setup();
    await rejectsWith(plan(s, { name }), 'DISKS_INVALID_NAME');
  });

  it('rejeita escolha sem discos', async () => {
    const s = setup();
    await rejectsWith(plan(s, { diskIds: [] }), 'DISKS_INVALID_CHOICE');
  });

  it('rejeita um tipo impossível para o número de discos', async () => {
    const s = setup();
    await rejectsWith(plan(s, { layout: 'parity' }), 'DISKS_INVALID_CHOICE');
    await rejectsWith(plan(s, { diskIds: ['/dev/sdb'], layout: 'mirror' }), 'DISKS_INVALID_CHOICE');
  });

  it('ids repetidos contam uma só vez', async () => {
    const s = setup();
    const p = await plan(s, { diskIds: ['/dev/sdb', '/dev/sdb'], layout: 'single' });
    expect(p.disks).toHaveLength(1);
    await rejectsWith(
      plan(s, { diskIds: ['/dev/sdb', '/dev/sdb'], layout: 'mirror' }),
      'DISKS_INVALID_CHOICE',
    );
  });

  it('disco que não existe dá DISKS_CHANGED', async () => {
    const s = setup();
    await rejectsWith(plan(s, { diskIds: ['/dev/sdb', '/dev/sdz'] }), 'DISKS_CHANGED');
  });

  it.each(['/dev/sda', '/dev/sdf', '/dev/sdg'])(
    'disco bloqueado %s dá DISKS_NOT_ALLOWED, mesmo marcado para apagar',
    async (id) => {
      const s = setup();
      await rejectsWith(plan(s, { diskIds: ['/dev/sdb', id], wipe: [id] }), 'DISKS_NOT_ALLOWED');
    },
  );

  it('disco com dados sem permissão para apagar dá DISKS_HAS_DATA', async () => {
    const s = setup();
    await rejectsWith(plan(s, { diskIds: ['/dev/sdb', '/dev/sde'] }), 'DISKS_HAS_DATA');
  });

  it('permissão para apagar outro disco não serve', async () => {
    const s = setup();
    await rejectsWith(
      plan(s, { diskIds: ['/dev/sdb', '/dev/sde'], wipe: ['/dev/sdc'] }),
      'DISKS_HAS_DATA',
    );
  });

  it('disco com dados marcado para apagar entra no plano com o wipefs', async () => {
    const s = setup();
    const p = await plan(s, { diskIds: ['/dev/sdb', '/dev/sde'], wipe: ['/dev/sde'] });
    expect(p.commands[0]).toBe('wipefs -a /dev/sde');
    expect(p.commands).toHaveLength(2);
  });

  it('um plano novo anula o anterior', async () => {
    const s = setup();
    const first = await plan(s);
    const second = await plan(s);
    await rejectsWith(s.service.create(createInput(first.planId)), 'DISKS_PLAN_EXPIRED');
    expect((await s.service.create(createInput(second.planId))).state).toBe('running');
  });

  it('um plano falhado não anula o anterior', async () => {
    const s = setup();
    const first = await plan(s);
    await rejectsWith(plan(s, { name: 'X' }), 'DISKS_INVALID_NAME');
    expect((await s.service.create(createInput(first.planId))).state).toBe('running');
  });
});

describe('DisksService.create', () => {
  const plan = (s: Setup, over: object = {}) =>
    s.service.plan({
      diskIds: ['/dev/sdb', '/dev/sdc'],
      layout: 'mirror',
      name: 'tank',
      wipe: [],
      ...over,
    });
  const destructive = (s: Setup) =>
    s.runner.calls.filter(
      (c) => (c.cmd === 'zpool' && c.args[0] === 'create') || c.cmd === 'wipefs',
    );

  afterEach(() => vi.useRealTimers());

  it('plano inexistente dá DISKS_PLAN_EXPIRED', async () => {
    const s = setup();
    await rejectsWith(s.service.create(createInput('0'.repeat(32))), 'DISKS_PLAN_EXPIRED');
    expect(destructive(s)).toEqual([]);
  });

  it('plano com mais de 10 minutos dá DISKS_PLAN_EXPIRED', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    const s = setup();
    const p = await plan(s);
    vi.setSystemTime(Date.now() + 10 * 60_000 + 1000);
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_PLAN_EXPIRED');
    expect(destructive(s)).toEqual([]);
  });

  it('plano com menos de 10 minutos ainda serve', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    const s = setup();
    const p = await plan(s);
    vi.setSystemTime(Date.now() + 9 * 60_000);
    expect((await s.service.create(createInput(p.planId))).state).toBe('running');
    await settle(s.service);
  });

  it('nome de confirmação errado dá DISKS_CONFIRM_MISMATCH', async () => {
    const s = setup();
    const p = await plan(s);
    await rejectsWith(
      s.service.create(createInput(p.planId, { confirmName: 'outro' })),
      'DISKS_CONFIRM_MISMATCH',
    );
    expect(destructive(s)).toEqual([]);
  });

  it('o nome de confirmação ignora espaços nas pontas', async () => {
    const s = setup();
    const p = await plan(s);
    await s.service.create(createInput(p.planId, { confirmName: ' tank ' }));
    await settle(s.service);
  });

  it('password errada dá DISKS_WRONG_PASSWORD', async () => {
    const s = setup();
    const p = await plan(s);
    await rejectsWith(
      s.service.create(createInput(p.planId, { password: 'errada' })),
      'DISKS_WRONG_PASSWORD',
    );
    expect(destructive(s)).toEqual([]);
  });

  it('utilizador desconhecido dá DISKS_WRONG_PASSWORD', async () => {
    const s = setup();
    const p = await plan(s);
    await rejectsWith(
      s.service.create(createInput(p.planId, { userId: 99 })),
      'DISKS_WRONG_PASSWORD',
    );
  });

  it('servidor sem privilégios dá DISKS_NOT_PRIVILEGED e não apaga nada', async () => {
    const s = setup();
    const p = await plan(s);
    s.privileged.value = false;
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_NOT_PRIVILEGED');
    expect(destructive(s)).toEqual([]);
  });

  it('disco trocado (outro número de série) dá DISKS_CHANGED', async () => {
    const s = setup();
    const p = await plan(s);
    s.disks.value = s.disks.value.map((d) => (d.name === 'sdc' ? { ...d, serial: 'OUTRO' } : d));
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_CHANGED');
    expect(destructive(s)).toEqual([]);
  });

  it('disco desligado dá DISKS_CHANGED', async () => {
    const s = setup();
    const p = await plan(s);
    s.disks.value = s.disks.value.filter((d) => d.name !== 'sdb');
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_CHANGED');
  });

  it('disco montado entretanto dá DISKS_NOT_ALLOWED', async () => {
    const s = setup();
    const p = await plan(s);
    s.disks.value = s.disks.value.map((d) =>
      d.name === 'sdb' ? { ...d, children: [part('sdb1', { mountpoint: '/mnt/novo' })] } : d,
    );
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_NOT_ALLOWED');
    expect(destructive(s)).toEqual([]);
  });

  it('disco que ganhou dados entretanto (sem os ter no plano) dá DISKS_CHANGED', async () => {
    const s = setup();
    const p = await plan(s);
    s.disks.value = s.disks.value.map((d) =>
      d.name === 'sdb' ? { ...d, children: [part('sdb1', { fstype: 'ntfs' })] } : d,
    );
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_CHANGED');
    expect(destructive(s)).toEqual([]);
  });

  it('já a correr dá DISKS_BUSY', async () => {
    const s = setup();
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    s.runner.on('zpool create', async () => {
      await gate;
      return 'ok';
    });
    const p = await plan(s);
    expect((await s.service.create(createInput(p.planId))).state).toBe('running');
    const p2 = await plan(s);
    await rejectsWith(s.service.create(createInput(p2.planId)), 'DISKS_BUSY');
    release();
    expect((await settle(s.service))?.state).toBe('done');
  });

  it('sucesso: corre os comandos por ordem, regista o log e o ponto de montagem', async () => {
    const s = setup();
    s.runner.on('zpool create', ' criado \n');
    const p = await plan(s, { diskIds: ['/dev/sdb', '/dev/sde'], wipe: ['/dev/sde'] });
    const started = await s.service.create(createInput(p.planId));
    expect(started).toMatchObject({ state: 'running', name: 'tank', error: null });
    const job = await settle(s.service);
    expect(job).toMatchObject({ state: 'done', mount: '/srv/tank', error: null });
    expect(job!.log.map((l) => [l.ok, l.command])).toEqual([
      [true, 'wipefs -a /dev/sde'],
      [true, p.commands[1]],
    ]);
    expect(job!.log[1]!.output).toBe('criado');
    expect(
      s.runner.calls
        .filter((c) => (c.cmd !== 'lsblk' && c.cmd !== 'zpool') || c.args[0] === 'create')
        .map((c) => c.cmd),
    ).toEqual(['wipefs', 'zpool']);
  });

  it('o plano não se reutiliza depois de criar', async () => {
    const s = setup();
    const p = await plan(s);
    await s.service.create(createInput(p.planId));
    await settle(s.service);
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_PLAN_EXPIRED');
    expect(s.runner.called('zpool').filter((c) => c.args[0] === 'create')).toHaveLength(1);
  });

  it('falha a meio: pára, guarda o erro e não corre os passos seguintes', async () => {
    const s = setup();
    s.runner.on('wipefs', () => {
      throw Object.assign(new Error('x'), { stderr: ' dispositivo ocupado \n' });
    });
    const p = await plan(s, { diskIds: ['/dev/sdb', '/dev/sde'], wipe: ['/dev/sde'] });
    await s.service.create(createInput(p.planId));
    const job = await settle(s.service);
    expect(job).toMatchObject({ state: 'error', error: 'dispositivo ocupado', mount: null });
    expect(job!.log).toHaveLength(1);
    expect(job!.log[0]).toMatchObject({ ok: false, output: 'dispositivo ocupado' });
    expect(s.runner.called('zpool').filter((c) => c.args[0] === 'create')).toEqual([]);
  });

  it('depois de um erro já se pode criar outro conjunto', async () => {
    const s = setup();
    s.runner.on('zpool create', () => {
      throw new Error('falhou');
    });
    const p = await plan(s);
    await s.service.create(createInput(p.planId));
    expect((await settle(s.service))?.state).toBe('error');
    s.runner.on('zpool create', 'ok');
    const p2 = await plan(s);
    await s.service.create(createInput(p2.planId));
    expect((await settle(s.service))?.state).toBe('done');
  });

  describe('no Windows', () => {
    function winSetup(letterOutput: string | (() => string)) {
      const runner = new FakeRunner().on('powershell.exe', (args) => {
        const script = args.at(-1)!;
        if (script.includes('Get-Disk | ForEach-Object')) {
          return JSON.stringify([
            { Number: 1, Name: 'A', Serial: 'S1', Size: GB, Bus: 'SATA', Media: 'HDD' },
            { Number: 2, Name: 'B', Serial: 'S2', Size: GB, Bus: 'SATA', Media: 'HDD' },
          ]);
        }
        if (script.includes('Get-Volume -FileSystemLabel')) {
          return typeof letterOutput === 'string' ? letterOutput : letterOutput();
        }
        return 'feito';
      });
      const service = new DisksService({
        users: { findById: () => ({ id: 1, passwordHash: 'h' }) },
        hasher: { verify: async (pw: string) => pw === PASSWORD },
        migration: { start: vi.fn() },
        runner: runner.run,
        platform: 'win32',
        privileged: async () => true,
      } as never);
      return { runner, service };
    }
    const winPlan = (service: DisksService) =>
      service.plan({ diskIds: ['1', '2'], layout: 'mirror', name: 'tank', wipe: [] });

    it('lê a letra da unidade no fim e monta em X:\\', async () => {
      const { runner, service } = winSetup('f\r\n');
      const p = await winPlan(service);
      expect(p.mount).toBeNull();
      await service.create(createInput(p.planId));
      const job = await settle(service);
      expect(job).toMatchObject({ state: 'done', mount: 'F:\\' });
      const scripts = runner.called('powershell.exe').map((c) => c.args.at(-1)!);
      expect(scripts.at(-1)).toContain("Get-Volume -FileSystemLabel 'tank'");
    });

    it('letra inválida dá erro e o trabalho não fica como feito', async () => {
      const { service } = winSetup('');
      const p = await winPlan(service);
      await service.create(createInput(p.planId));
      const job = await settle(service);
      expect(job!.state).toBe('error');
      expect(job!.error).toContain('letra');
      expect(job!.mount).toBeNull();
    });

    it('rejeita letras com mais de um carácter ou que não são letras', async () => {
      for (const bad of ['EF', '1', 'E:']) {
        const { service } = winSetup(bad);
        const p = await winPlan(service);
        await service.create(createInput(p.planId));
        expect((await settle(service))?.state).toBe('error');
      }
    });
  });

  it('macOS monta em /Volumes/<nome> sem perguntar a letra', async () => {
    const runner = new FakeRunner()
      .on('diskutil list', 'L')
      .on('diskutil info', 'I')
      .on('diskutil eraseDisk', 'ok')
      .on('plutil', (_a, input) =>
        input === 'L'
          ? JSON.stringify({
              WholeDisks: ['disk2'],
              AllDisksAndPartitions: [{ DeviceIdentifier: 'disk2', Size: GB }],
            })
          : JSON.stringify({ MediaName: 'Ext' }),
      );
    const service = new DisksService({
      users: { findById: () => ({ id: 1, passwordHash: 'h' }) },
      hasher: { verify: async (pw: string) => pw === PASSWORD },
      migration: { start: vi.fn() },
      runner: runner.run,
      platform: 'darwin',
      privileged: async () => true,
    } as never);
    const p = await service.plan({ diskIds: ['disk2'], layout: 'single', name: 'tank', wipe: [] });
    await service.create(createInput(p.planId));
    expect(await settle(service)).toMatchObject({ state: 'done', mount: '/Volumes/tank' });
    expect(runner.called('diskutil').some((c) => c.args[0] === 'eraseDisk')).toBe(true);
  });
});

describe('DisksService.status e dismiss', () => {
  const finishedJob = async (s: Setup) => {
    const p = await s.service.plan({
      diskIds: ['/dev/sdb'],
      layout: 'single',
      name: 'tank',
      wipe: [],
    });
    await s.service.create(createInput(p.planId));
    await settle(s.service);
  };

  it('não há trabalho no início', () => {
    expect(setup().service.status).toBeNull();
  });

  it('o estado devolvido é uma cópia (alterá-la não mexe no trabalho)', async () => {
    const s = setup();
    await finishedJob(s);
    s.service.status!.log.length = 0;
    expect(s.service.status!.log).toHaveLength(1);
  });

  it('dismiss apaga o trabalho terminado', async () => {
    const s = setup();
    await finishedJob(s);
    s.service.dismiss();
    expect(s.service.status).toBeNull();
  });

  it('dismiss não apaga o trabalho que ainda está a correr', async () => {
    const s = setup();
    let release!: () => void;
    const gate = new Promise<void>((r) => (release = r));
    s.runner.on('zpool create', async () => {
      await gate;
      return 'ok';
    });
    const p = await s.service.plan({
      diskIds: ['/dev/sdb'],
      layout: 'single',
      name: 'tank',
      wipe: [],
    });
    await s.service.create(createInput(p.planId));
    s.service.dismiss();
    expect(s.service.status?.state).toBe('running');
    release();
    await settle(s.service);
  });

  it('dismiss sem trabalho não faz nada', () => {
    const s = setup();
    expect(() => s.service.dismiss()).not.toThrow();
  });
});

describe('DisksService.useForStorage', () => {
  it('sem trabalho dá DISKS_PLAN_EXPIRED', () => {
    const s = setup();
    expect(() => s.service.useForStorage()).toThrowError(
      expect.objectContaining({ code: 'DISKS_PLAN_EXPIRED' }),
    );
    expect(s.migrationStart).not.toHaveBeenCalled();
  });

  it('com o trabalho em erro dá DISKS_PLAN_EXPIRED', async () => {
    const s = setup();
    s.runner.on('zpool create', () => {
      throw new Error('falhou');
    });
    const p = await s.service.plan({
      diskIds: ['/dev/sdb'],
      layout: 'single',
      name: 'tank',
      wipe: [],
    });
    await s.service.create(createInput(p.planId));
    await settle(s.service);
    expect(() => s.service.useForStorage()).toThrowError(
      expect.objectContaining({ code: 'DISKS_PLAN_EXPIRED' }),
    );
    expect(s.migrationStart).not.toHaveBeenCalled();
  });

  it('com o trabalho feito começa a migração para <montagem>/MeuCloud', async () => {
    const s = setup();
    const p = await s.service.plan({
      diskIds: ['/dev/sdb'],
      layout: 'single',
      name: 'tank',
      wipe: [],
    });
    await s.service.create(createInput(p.planId));
    await settle(s.service);
    expect(s.service.useForStorage()).toEqual({ state: 'running' });
    expect(s.migrationStart).toHaveBeenCalledExactlyOnceWith(path.join('/srv/tank', 'MeuCloud'));
  });
});

// ------------------------------------------------------------------ troca de disco

const OLD = '/dev/disk/by-id/ata-VELHO-part1';
const ZPOOL_STATUS = [
  '  pool: tank',
  ' state: DEGRADED',
  'config:',
  '\tNAME        STATE     READ WRITE CKSUM',
  '\ttank        DEGRADED     0     0     0',
  '\t  mirror-0  DEGRADED     0     0     0',
  '\t    /dev/disk/by-id/ata-BOM-part1  ONLINE       0     0     0',
  `\t    ${OLD}  UNAVAIL      0     0     0  was /dev/sdc1`,
  'errors: No known data errors',
].join('\n');

const DARWIN_SET = '9A3C1D2E-0000-4000-8000-ABCDEF012345';
const DARWIN_MISSING = '1F7B1111-2222-4333-8444-555566667777';
const DARWIN_GOOD = '7E0C1111-2222-4333-8444-555566667777';
const DARWIN_RAID = [
  'Name:                 Espelho',
  `Unique ID:            ${DARWIN_SET}`,
  'Status:               Degraded',
  '#  DevNode   UUID                                  Status       Size',
  `0  disk2s2   ${DARWIN_GOOD}  Online       999860912128 Bytes`,
  `-  -none-    ${DARWIN_MISSING}  Missing/Damaged`,
].join('\n');

function replaceSetup(): Setup {
  const s = setup();
  s.runner
    .on('zpool list', 'tank\t10\tDEGRADED\n')
    .on('zfs get', '/srv/tank')
    .on('zpool status', ZPOOL_STATUS)
    .on('zpool replace', 'resilver começou');
  return s;
}

function darwinSetup() {
  const runner = new FakeRunner()
    .on('diskutil', (args) => {
      if (args[0] === 'appleRAID') return DARWIN_RAID;
      if (args[0] === 'list') return 'L';
      if (args[0] === 'info') return 'I';
      return 'ok';
    })
    .on('plutil', (_a, input) =>
      input === 'L'
        ? JSON.stringify({
            WholeDisks: ['disk5'],
            AllDisksAndPartitions: [{ DeviceIdentifier: 'disk5', Size: GB }],
          })
        : JSON.stringify({ MediaName: 'Novo', BusProtocol: 'USB' }),
    );
  const service = new DisksService({
    users: { findById: () => ({ id: 1, passwordHash: 'h' }) },
    hasher: { verify: async (pw: string) => pw === PASSWORD },
    migration: { start: vi.fn() },
    runner: runner.run,
    platform: 'darwin',
    privileged: async () => true,
  } as never);
  return { runner, service };
}

const planReplaceInput = (over: object = {}) => ({
  pool: 'tank',
  member: OLD,
  newDiskId: '/dev/sdb',
  wipe: false,
  ...over,
});

describe('DisksService.poolDetail', () => {
  it('conjunto inexistente dá DISKS_POOL_NOT_FOUND e não pede o estado', async () => {
    const s = replaceSetup();
    await rejectsWith(s.service.poolDetail('outro'), 'DISKS_POOL_NOT_FOUND');
    expect(s.runner.called('zpool').some((c) => c.args[0] === 'status')).toBe(false);
  });

  it('linux: corre "zpool status -P <nome>" e interpreta o resultado', async () => {
    const s = replaceSetup();
    const d = await s.service.poolDetail('tank');
    expect(s.runner.called('zpool').find((c) => c.args[0] === 'status')!.args).toEqual([
      'status',
      '-P',
      'tank',
    ]);
    expect(d.state).toBe('DEGRADED');
    expect(d.members.map((m) => [m.id, m.ok])).toEqual([
      ['/dev/disk/by-id/ata-BOM-part1', true],
      [OLD, false],
    ]);
  });

  it('win32: corre o PowerShell do conjunto e interpreta o JSON', async () => {
    const runner = new FakeRunner().on('powershell.exe', (args) => {
      const script = args.at(-1)!;
      if (script.includes('Get-VirtualDisk | ForEach-Object')) {
        return JSON.stringify({ Name: 'tank', Health: 'Warning', Size: 5, Letter: 'E' });
      }
      return JSON.stringify({
        State: 'Warning',
        Job: 12,
        Disks: { Name: 'Disco A', Id: 'UID-A', Health: 'Unhealthy', Op: 'Lost Communication' },
      });
    });
    const service = new DisksService({ runner: runner.run, platform: 'win32' } as never);
    const d = await service.poolDetail('tank');
    expect(runner.called('powershell.exe').at(-1)!.args.at(-1)).toContain("'tank'");
    expect(d).toMatchObject({
      name: 'tank',
      state: 'Warning',
      resilver: { active: true, percent: 12, eta: null },
    });
    expect(d.members).toEqual([
      { id: 'UID-A', name: 'Disco A', state: 'Unhealthy (Lost Communication)', ok: false },
    ]);
  });

  it('darwin: corre "diskutil appleRAID list <nome>" e devolve também o setId', async () => {
    const runner = new FakeRunner().on('diskutil', DARWIN_RAID);
    const service = new DisksService({ runner: runner.run, platform: 'darwin' } as never);
    const d = (await service.poolDetail('Espelho')) as unknown as {
      state: string;
      setId: string;
      members: unknown[];
    };
    expect(runner.called('diskutil').at(-1)!.args).toEqual(['appleRAID', 'list', 'Espelho']);
    expect(d.state).toBe('Degraded');
    expect(d.setId).toBe(DARWIN_SET);
    expect(d.members).toHaveLength(2);
  });
});

describe('DisksService.planReplace', () => {
  it('devolve o plano da troca sem identities nem steps, com os comandos exatos', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput());
    expect(p).toMatchObject({ name: 'tank', layout: 'single', mount: null, usableBytes: 0 });
    expect(p.planId).toMatch(/^[0-9a-f]{32}$/);
    expect(p.disks.map((d) => d.id)).toEqual(['/dev/sdb']);
    expect(p.commands).toEqual([`zpool replace -f tank ${OLD} /dev/sdb`]);
    expect(Date.parse(p.expiresAt)).toBeGreaterThan(Date.now());
    expect(Object.keys(p)).not.toContain('identities');
    expect(Object.keys(p)).not.toContain('steps');
  });

  it('só lê: nenhum comando que altere discos corre ao planear', async () => {
    const s = replaceSetup();
    await s.service.planReplace(planReplaceInput());
    expect(s.runner.called('wipefs')).toEqual([]);
    expect(s.runner.called('zpool').some((c) => c.args[0] === 'replace')).toBe(false);
  });

  it('conjunto inexistente dá DISKS_POOL_NOT_FOUND', async () => {
    const s = replaceSetup();
    await rejectsWith(
      s.service.planReplace(planReplaceInput({ pool: 'outro' })),
      'DISKS_POOL_NOT_FOUND',
    );
  });

  it('membro inexistente dá DISKS_CHANGED', async () => {
    const s = replaceSetup();
    await rejectsWith(
      s.service.planReplace(planReplaceInput({ member: 'nao-existe' })),
      'DISKS_CHANGED',
    );
  });

  it('disco novo inexistente dá DISKS_CHANGED', async () => {
    const s = replaceSetup();
    await rejectsWith(
      s.service.planReplace(planReplaceInput({ newDiskId: '/dev/sdz' })),
      'DISKS_CHANGED',
    );
  });

  it.each(['/dev/sda', '/dev/sdf', '/dev/sdg'])(
    'disco bloqueado %s dá DISKS_NOT_ALLOWED, mesmo com wipe',
    async (id) => {
      const s = replaceSetup();
      await rejectsWith(
        s.service.planReplace(planReplaceInput({ newDiskId: id, wipe: true })),
        'DISKS_NOT_ALLOWED',
      );
    },
  );

  it('disco com dados sem wipe dá DISKS_HAS_DATA', async () => {
    const s = replaceSetup();
    await rejectsWith(
      s.service.planReplace(planReplaceInput({ newDiskId: '/dev/sde' })),
      'DISKS_HAS_DATA',
    );
  });

  it('disco com dados com wipe entra no plano com o wipefs antes do replace', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput({ newDiskId: '/dev/sde', wipe: true }));
    expect(p.commands).toEqual(['wipefs -a /dev/sde', `zpool replace -f tank ${OLD} /dev/sde`]);
  });

  it('darwin com o membro ok dá DISKS_INVALID_CHOICE', async () => {
    const { service } = darwinSetup();
    await rejectsWith(
      service.planReplace({
        pool: 'Espelho',
        member: DARWIN_GOOD,
        newDiskId: 'disk5',
        wipe: false,
      }),
      'DISKS_INVALID_CHOICE',
    );
  });

  it('darwin com o membro em falta usa o UUID do conjunto nos comandos', async () => {
    const { service } = darwinSetup();
    const p = await service.planReplace({
      pool: 'Espelho',
      member: DARWIN_MISSING,
      newDiskId: 'disk5',
      wipe: false,
    });
    expect(p.commands).toEqual([
      `diskutil appleRAID repairMirror ${DARWIN_SET} disk5`,
      `diskutil appleRAID remove ${DARWIN_MISSING} ${DARWIN_SET}`,
    ]);
  });

  it('um plano de troca novo anula o anterior', async () => {
    const s = replaceSetup();
    const first = await s.service.planReplace(planReplaceInput());
    await s.service.planReplace(planReplaceInput());
    await rejectsWith(s.service.create(createInput(first.planId)), 'DISKS_PLAN_EXPIRED');
  });
});

describe('DisksService.create a partir do plano de troca', () => {
  it('corre os passos pela ordem, é do tipo "replace" e acaba "done" sem montagem', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput({ newDiskId: '/dev/sde', wipe: true }));
    const started = await s.service.create(createInput(p.planId));
    expect(started).toMatchObject({ kind: 'replace', state: 'running', name: 'tank' });
    const job = await settle(s.service);
    expect(job).toMatchObject({ kind: 'replace', state: 'done', mount: null, error: null });
    expect(job!.log.map((l) => [l.ok, l.command])).toEqual([
      [true, 'wipefs -a /dev/sde'],
      [true, `zpool replace -f tank ${OLD} /dev/sde`],
    ]);
    expect(job!.log[1]!.output).toBe('resilver começou');
    const ran = s.runner.calls
      .filter((c) => c.cmd === 'wipefs' || (c.cmd === 'zpool' && c.args[0] === 'replace'))
      .map((c) => c.cmd);
    expect(ran).toEqual(['wipefs', 'zpool']);
  });

  it('não cria conjunto nem procura onde ficou montado', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput());
    await s.service.create(createInput(p.planId));
    await settle(s.service);
    expect(s.runner.called('zpool').some((c) => c.args[0] === 'create')).toBe(false);
    const replaceAt = s.runner.calls.findIndex((c) => c.cmd === 'zpool' && c.args[0] === 'replace');
    expect(s.runner.calls.slice(replaceAt).some((c) => c.cmd === 'zfs')).toBe(false);
  });

  it('exige o nome do conjunto escrito à mão', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput());
    await rejectsWith(
      s.service.create(createInput(p.planId, { confirmName: 'outro' })),
      'DISKS_CONFIRM_MISMATCH',
    );
    expect(s.runner.called('zpool').some((c) => c.args[0] === 'replace')).toBe(false);
  });

  it('exige a password do admin', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput());
    await rejectsWith(
      s.service.create(createInput(p.planId, { password: 'errada' })),
      'DISKS_WRONG_PASSWORD',
    );
  });

  it('disco novo trocado entretanto dá DISKS_CHANGED e não corre nada', async () => {
    const s = replaceSetup();
    const p = await s.service.planReplace(planReplaceInput());
    s.disks.value = s.disks.value.map((d) => (d.name === 'sdb' ? { ...d, serial: 'OUTRO' } : d));
    await rejectsWith(s.service.create(createInput(p.planId)), 'DISKS_CHANGED');
    expect(s.runner.called('zpool').some((c) => c.args[0] === 'replace')).toBe(false);
  });

  it('falha no zpool replace: o trabalho fica em erro e o log tem o motivo', async () => {
    const s = replaceSetup();
    s.runner.on('zpool replace', () => {
      throw Object.assign(new Error('x'), { stderr: ' disco demasiado pequeno \n' });
    });
    const p = await s.service.planReplace(planReplaceInput());
    await s.service.create(createInput(p.planId));
    const job = await settle(s.service);
    expect(job).toMatchObject({
      kind: 'replace',
      state: 'error',
      error: 'disco demasiado pequeno',
    });
    expect(job!.log[0]).toMatchObject({ ok: false });
  });

  it('darwin: corre o repairMirror e depois o remove, e acaba "done"', async () => {
    const { runner, service } = darwinSetup();
    const p = await service.planReplace({
      pool: 'Espelho',
      member: DARWIN_MISSING,
      newDiskId: 'disk5',
      wipe: false,
    });
    await service.create(createInput(p.planId, { confirmName: 'Espelho' }));
    const job = await settle(service);
    expect(job).toMatchObject({ kind: 'replace', state: 'done', mount: null });
    const raid = runner
      .called('diskutil')
      .filter((c) => c.args[0] === 'appleRAID' && c.args[1] !== 'list')
      .map((c) => c.args[1]);
    expect(raid).toEqual(['repairMirror', 'remove']);
  });
});
