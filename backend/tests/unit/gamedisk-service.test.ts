import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import type { AppError } from '../../src/errors/app-error.ts';
import type { PasswordHasher } from '../../src/lib/password-hasher.ts';
import type { Runner } from '../../src/modules/disks/disks.inventory.ts';
import {
  chapSecret,
  createSteps,
  GameDiskService,
  INITIATOR_RE,
  IQN_PREFIX,
  parseSaveConfig,
} from '../../src/modules/gamedisk/gamedisk.service.ts';
import type { UsersRepository } from '../../src/modules/users/users.repository.ts';

// SEGURANÇA: nenhum destes testes corre targetcli/zfs verdadeiros. O runner é falso e regista tudo.

const PC = 'iqn.1991-05.com.microsoft:o-meu-pc';
const PASSWORD = 'password-certa';

function saveConfig(
  opts: { name?: string; dev?: string; size?: number; plugin?: string; initiator?: string } = {},
): string {
  const name = opts.name ?? 'jogos';
  const plugin = opts.plugin ?? 'block';
  return JSON.stringify({
    storage_objects: [
      { name, plugin, dev: opts.dev ?? `/dev/zvol/tank/${name}`, size: opts.size ?? 1000 },
    ],
    targets: [
      {
        wwn: `${IQN_PREFIX}${name}`,
        tpgs: [
          {
            luns: [{ storage_object: `/backstores/${plugin}/${name}` }],
            node_acls: [{ node_wwn: opts.initiator ?? PC, chap_userid: name }],
          },
        ],
      },
      // alvo que não é do meu-cloud: tem de ser ignorado
      { wwn: 'iqn.2000-01.com.outro:alvo', tpgs: [] },
    ],
  });
}

describe('parseSaveConfig', () => {
  it('lê um disco em volume ZFS (tira o prefixo /dev/zvol/)', () => {
    expect(parseSaveConfig(saveConfig())).toEqual([
      {
        name: 'jogos',
        target: `${IQN_PREFIX}jogos`,
        backing: { kind: 'zvol', path: 'tank/jogos' },
        sizeBytes: 1000,
        initiator: PC,
        chapUser: 'jogos',
      },
    ]);
  });

  it('lê um disco em ficheiro', () => {
    const [d] = parseSaveConfig(
      saveConfig({ plugin: 'fileio', dev: '/srv/jogos/jogos.img', size: 5 }),
    );
    expect(d?.backing).toEqual({ kind: 'file', path: '/srv/jogos/jogos.img' });
    expect(d?.sizeBytes).toBe(5);
  });

  it('ignora os alvos que não são do meu-cloud', () => {
    expect(parseSaveConfig(saveConfig()).map((d) => d.name)).toEqual(['jogos']);
  });

  it('configuração vazia dá lista vazia', () => {
    expect(parseSaveConfig('{}')).toEqual([]);
  });

  it('alvo sem armazenamento nem ACL fica com tamanho e PC a null', () => {
    const [d] = parseSaveConfig(JSON.stringify({ targets: [{ wwn: `${IQN_PREFIX}abc` }] }));
    expect(d).toMatchObject({ name: 'abc', sizeBytes: null, initiator: null, chapUser: null });
    expect(d?.backing).toEqual({ kind: 'file', path: '' });
  });

  it('JSON inválido lança erro', () => {
    expect(() => parseSaveConfig('não é json')).toThrow();
  });
});

describe('chapSecret', () => {
  it('tem entre 12 e 16 caracteres (limite do Windows)', () => {
    for (let i = 0; i < 50; i++) {
      const s = chapSecret();
      expect(s.length).toBeGreaterThanOrEqual(12);
      expect(s.length).toBeLessThanOrEqual(16);
    }
  });

  it('não usa letras parecidas (0, O, 1, l, I) e é alfanumérica', () => {
    for (let i = 0; i < 50; i++) expect(chapSecret()).toMatch(/^[2-9a-hj-km-zA-HJ-NP-Z]+$/);
  });

  it('gera valores diferentes', () => {
    expect(chapSecret()).not.toBe(chapSecret());
  });
});

describe('INITIATOR_RE', () => {
  it.each([
    PC,
    'iqn.1993-08.org.debian:01:abc123',
    'iqn.2020-01.com.exemplo',
    'eui.0123456789abcdef',
  ])('aceita %s', (v) => {
    expect(INITIATOR_RE.test(v)).toBe(true);
  });

  it.each([
    ['vazio', ''],
    ['sem prefixo iqn', 'o-meu-pc'],
    ['data mal formada', 'iqn.91-05.com.microsoft:pc'],
    ['maiúsculas no domínio', 'iqn.1991-05.COM.microsoft:pc'],
    ['eui curto', 'eui.0123'],
    ['com espaço', 'iqn.1991-05.com.microsoft:o meu pc'],
    ['com texto de comando a seguir', 'iqn.1991-05.com.x:pc; rm -rf /'],
    ['quebra de linha', 'iqn.1991-05.com.x:pc\nsaveconfig'],
  ])('rejeita %s', (_n, v) => {
    expect(INITIATOR_RE.test(v)).toBe(false);
  });
});

describe('createSteps', () => {
  const base = { name: 'jogos', sizeGb: 500, initiator: PC, secret: 'segredo12345' };
  const iqn = `${IQN_PREFIX}jogos`;
  const tc = (...args: string[]) => ({ cmd: 'targetcli', args });

  it('em volume ZFS cria o zvol, o backstore block e o alvo com CHAP', () => {
    const steps = createSteps({ ...base, backing: { kind: 'zvol', pool: 'tank' } });
    expect(steps).toEqual([
      { cmd: 'zfs', args: ['create', '-V', '500G', '-o', 'volblocksize=64K', 'tank/jogos'] },
      tc('/backstores/block', 'create', 'name=jogos', 'dev=/dev/zvol/tank/jogos'),
      tc('/iscsi', 'create', iqn),
      tc(`/iscsi/${iqn}/tpg1/luns`, 'create', '/backstores/block/jogos'),
      tc(`/iscsi/${iqn}/tpg1/acls`, 'create', PC),
      tc(`/iscsi/${iqn}/tpg1/acls/${PC}`, 'set', 'auth', 'userid=jogos', 'password=segredo12345'),
      tc(`/iscsi/${iqn}/tpg1`, 'set', 'attribute', 'authentication=1'),
      tc('saveconfig'),
    ]);
  });

  it('em ficheiro cria o backstore fileio esparso e não usa o zfs', () => {
    const steps = createSteps({ ...base, backing: { kind: 'file', dir: '/srv/jogos' } });
    expect(steps.some((s) => s.cmd === 'zfs')).toBe(false);
    expect(steps[0]).toEqual(
      tc(
        '/backstores/fileio',
        'create',
        'name=jogos',
        'file_or_dev=/srv/jogos/jogos.img',
        'size=500G',
        'sparse=true',
      ),
    );
    expect(steps[2]).toEqual(tc(`/iscsi/${iqn}/tpg1/luns`, 'create', '/backstores/fileio/jogos'));
  });

  it('termina sempre com saveconfig', () => {
    const steps = createSteps({ ...base, backing: { kind: 'file', dir: '/x' } });
    expect(steps.at(-1)).toEqual(tc('saveconfig'));
  });
});

type Call = { cmd: string; args: string[] };

describe('GameDiskService', () => {
  let tmp: string;
  let cfgFile: string;
  let configfs: string;
  let calls: Call[];
  let hasTargetcli: boolean;
  let privileged: boolean;
  let failOn: ((c: Call) => Error | null) | null;
  /** Conteúdo que o "saveconfig" falso grava. */
  let afterSave: string | null;

  const runner: Runner = async (cmd, args) => {
    calls.push({ cmd, args });
    const err = failOn?.({ cmd, args });
    if (err) throw err;
    if (cmd === 'targetcli' && args[0] === 'version') {
      if (!hasTargetcli) throw Object.assign(new Error('x'), { code: 'ENOENT' });
      return { stdout: 'targetcli 2.1', stderr: '' };
    }
    if (cmd === 'zpool') return { stdout: 'tank\n\n  rapido \n', stderr: '' };
    if (cmd === 'targetcli' && args[0] === 'saveconfig' && afterSave !== null) {
      fs.writeFileSync(cfgFile, afterSave);
    }
    return { stdout: '', stderr: '' };
  };

  const users = {
    findById: (id: number) => (id === 1 ? { id: 1, passwordHash: 'hash-ok' } : undefined),
  } as unknown as UsersRepository;
  const hasher = {
    verify: async (pw: string, hash: string | undefined) => pw === PASSWORD && hash === 'hash-ok',
  } as unknown as PasswordHasher;

  function service(platform: NodeJS.Platform = 'linux') {
    return new GameDiskService({
      users,
      hasher,
      runner,
      platform,
      privileged: async () => privileged,
      saveConfigFile: cfgFile,
      configfs,
    });
  }

  function code(p: Promise<unknown>): Promise<string | undefined> {
    return p.then(
      () => undefined,
      (e: unknown) => (e as AppError).code,
    );
  }

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'gamedisk-'));
    cfgFile = path.join(tmp, 'saveconfig.json');
    configfs = path.join(tmp, 'configfs');
    calls = [];
    hasTargetcli = true;
    privileged = true;
    failOn = null;
    afterSave = null;
  });

  afterEach(() => {
    fs.rmSync(tmp, { recursive: true, force: true });
  });

  // O configfs usa ':' nos nomes das pastas: não dá para o simular no Windows.
  const itLinux = it.skipIf(process.platform === 'win32');

  function setConnected(on: boolean, target = `${IQN_PREFIX}jogos`) {
    const dir = path.join(configfs, target, 'tpgt_1', 'acls', PC);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(
      path.join(dir, 'info'),
      on
        ? 'Session Initiator Name: x\nSTATE: active'
        : 'No active iSCSI Session for Initiator Endpoint',
    );
  }

  describe('overview', () => {
    it('fora do Linux diz que não é suportado (platform) e não corre comandos', async () => {
      const o = await service('win32').overview();
      expect(o).toMatchObject({
        platform: 'win32',
        supported: false,
        reason: 'platform',
        privileged: false,
        disks: [],
        pools: [],
      });
      expect(calls).toEqual([]);
    });

    it('em Linux sem targetcli diz reason=targetcli', async () => {
      hasTargetcli = false;
      const o = await service().overview();
      expect(o).toMatchObject({ supported: false, reason: 'targetcli' });
    });

    itLinux('em Linux com targetcli devolve os discos, pools e privilégios', async () => {
      fs.writeFileSync(cfgFile, saveConfig());
      setConnected(true);
      const o = await service().overview();
      expect(o).toMatchObject({
        platform: 'linux',
        supported: true,
        reason: null,
        privileged: true,
      });
      expect(o.pools).toEqual(['tank', 'rapido']);
      expect(o.disks).toHaveLength(1);
      expect(o.disks[0]).toMatchObject({ name: 'jogos', connected: true });
      expect(Array.isArray(o.addresses)).toBe(true);
    });

    itLinux('sem sessão no configfs o disco aparece como não ligado', async () => {
      fs.writeFileSync(cfgFile, saveConfig());
      setConnected(false);
      expect((await service().overview()).disks[0]?.connected).toBe(false);
    });

    it('sem configfs o disco aparece como não ligado', async () => {
      fs.writeFileSync(cfgFile, saveConfig());
      expect((await service().overview()).disks[0]?.connected).toBe(false);
    });

    it('sem ficheiro de configuração a lista de discos é vazia', async () => {
      expect((await service().overview()).disks).toEqual([]);
    });

    it('com saveconfig corrompido a lista de discos é vazia', async () => {
      fs.writeFileSync(cfgFile, '{{{');
      expect((await service().overview()).disks).toEqual([]);
    });

    it('sem privilégios diz privileged=false', async () => {
      privileged = false;
      expect((await service().overview()).privileged).toBe(false);
    });

    it('se o zpool falhar não há pools mas o resto funciona', async () => {
      failOn = (c) => (c.cmd === 'zpool' ? new Error('sem zfs') : null);
      const o = await service().overview();
      expect(o.pools).toEqual([]);
      expect(o.supported).toBe(true);
    });

    it('um erro do targetcli que não é ENOENT conta como instalado', async () => {
      failOn = (c) => (c.args[0] === 'version' ? Object.assign(new Error('x'), { code: 1 }) : null);
      expect((await service().overview()).supported).toBe(true);
    });
  });

  describe('create', () => {
    const input = {
      name: 'jogos',
      sizeGb: 500,
      backing: { kind: 'zvol' as const, pool: 'tank' },
      initiator: PC,
    };
    const dangerous = () => calls.some((c) => c.cmd === 'zfs' || c.args[0] === 'saveconfig');

    beforeEach(() => {
      afterSave = saveConfig();
    });

    it('cria o disco, corre os passos por ordem e devolve a password CHAP', async () => {
      const r = await service().create(input);
      expect(r.disk).toMatchObject({ name: 'jogos', connected: false });
      expect(r.secret.length).toBeGreaterThanOrEqual(12);
      const cmds = calls.filter((c) => c.args[0] !== 'version');
      expect(cmds[0]).toEqual({
        cmd: 'zfs',
        args: ['create', '-V', '500G', '-o', 'volblocksize=64K', 'tank/jogos'],
      });
      expect(cmds.at(-1)).toEqual({ cmd: 'targetcli', args: ['saveconfig'] });
      const auth = cmds.find((c) => c.args[1] === 'set' && c.args[2] === 'auth');
      expect(auth?.args).toContain(`password=${r.secret}`);
    });

    it('normaliza o nome e o nome iSCSI do PC (espaços e maiúsculas)', async () => {
      await service().create({ ...input, name: ' jogos ', initiator: `  ${PC.toUpperCase()} ` });
      expect(calls.some((c) => c.args.includes(`${IQN_PREFIX}jogos`))).toBe(true);
      expect(calls.some((c) => c.args.includes(PC))).toBe(true);
    });

    it.each([
      ['plataforma não Linux', () => service('darwin'), 'GAMEDISK_UNSUPPORTED'],
      [
        'sem targetcli',
        () => {
          hasTargetcli = false;
          return service();
        },
        'GAMEDISK_UNSUPPORTED',
      ],
      [
        'sem privilégios',
        () => {
          privileged = false;
          return service();
        },
        'DISKS_NOT_PRIVILEGED',
      ],
    ])('recusa com %s sem criar nada', async (_n, make, expected) => {
      expect(await code(make().create(input))).toBe(expected);
      expect(dangerous()).toBe(false);
    });

    it.each(['Jogos', 'ab', '1jogos', 'jo-gos', 'a'.repeat(25)])(
      'recusa o nome inválido %s',
      async (name) => {
        expect(await code(service().create({ ...input, name }))).toBe('DISKS_INVALID_NAME');
        expect(dangerous()).toBe(false);
      },
    );

    it('recusa um nome iSCSI do PC inválido', async () => {
      expect(await code(service().create({ ...input, initiator: 'o-meu-pc' }))).toBe(
        'GAMEDISK_INVALID_INITIATOR',
      );
      expect(dangerous()).toBe(false);
    });

    it('recusa pasta que não é um caminho absoluto', async () => {
      expect(
        await code(service().create({ ...input, backing: { kind: 'file', dir: 'relativa/x' } })),
      ).toBe('GAMEDISK_INVALID_LOCATION');
    });

    it.each(['', '-tank', 'tank pool', 'tank;rm', 'tank\nx'])(
      'recusa o conjunto ZFS inválido %j',
      async (pool) => {
        expect(await code(service().create({ ...input, backing: { kind: 'zvol', pool } }))).toBe(
          'GAMEDISK_INVALID_LOCATION',
        );
        expect(dangerous()).toBe(false);
      },
    );

    it('recusa um nome que já existe', async () => {
      fs.writeFileSync(cfgFile, saveConfig());
      expect(await code(service().create(input))).toBe('GAMEDISK_EXISTS');
      expect(dangerous()).toBe(false);
    });

    it('se um passo falha devolve GAMEDISK_FAILED com o motivo e para aí', async () => {
      failOn = (c) =>
        c.args[0] === '/iscsi'
          ? Object.assign(new Error('x'), { stderr: ' alvo ocupado \n' })
          : null;
      let err: AppError | undefined;
      try {
        await service().create(input);
      } catch (e) {
        err = e as AppError;
      }
      expect(err?.code).toBe('GAMEDISK_FAILED');
      expect(err?.message).toContain('alvo ocupado');
      expect(calls.some((c) => c.args[0] === 'saveconfig')).toBe(false);
    });

    it('se o disco não aparece no saveconfig depois dos passos dá GAMEDISK_FAILED', async () => {
      afterSave = null;
      expect(await code(service().create(input))).toBe('GAMEDISK_FAILED');
    });
  });

  describe('remove', () => {
    const base = { name: 'jogos', confirmName: 'jogos', password: PASSWORD, userId: 1 };
    const deleted = () => calls.some((c) => c.args[1] === 'delete' || c.args[0] === 'destroy');

    beforeEach(() => {
      fs.writeFileSync(cfgFile, saveConfig());
    });

    it('apaga o alvo, o backstore e o volume ZFS por esta ordem', async () => {
      await service().remove(base);
      expect(calls.filter((c) => c.args[0] !== 'version' && c.cmd !== 'zpool')).toEqual([
        { cmd: 'targetcli', args: ['/iscsi', 'delete', `${IQN_PREFIX}jogos`] },
        { cmd: 'targetcli', args: ['/backstores/block', 'delete', 'jogos'] },
        { cmd: 'targetcli', args: ['saveconfig'] },
        { cmd: 'zfs', args: ['destroy', 'tank/jogos'] },
      ]);
    });

    it('num disco em ficheiro apaga o ficheiro .img', async () => {
      const img = path.join(tmp, 'jogos.img');
      fs.writeFileSync(img, 'dados');
      fs.writeFileSync(cfgFile, saveConfig({ plugin: 'fileio', dev: img }));
      await service().remove(base);
      expect(fs.existsSync(img)).toBe(false);
      expect(calls.some((c) => c.args[0] === '/backstores/fileio')).toBe(true);
      expect(calls.some((c) => c.cmd === 'zfs')).toBe(false);
    });

    it('aceita o nome de confirmação com espaços à volta', async () => {
      await service().remove({ ...base, confirmName: '  jogos ' });
      expect(calls.some((c) => c.cmd === 'zfs' && c.args[0] === 'destroy')).toBe(true);
    });

    it('disco inexistente dá GAMEDISK_NOT_FOUND', async () => {
      expect(await code(service().remove({ ...base, name: 'outro' }))).toBe('GAMEDISK_NOT_FOUND');
      expect(deleted()).toBe(false);
    });

    it('nome de confirmação errado dá DISKS_CONFIRM_MISMATCH', async () => {
      expect(await code(service().remove({ ...base, confirmName: 'jogo' }))).toBe(
        'DISKS_CONFIRM_MISMATCH',
      );
      expect(deleted()).toBe(false);
    });

    it('password errada dá DISKS_WRONG_PASSWORD', async () => {
      expect(await code(service().remove({ ...base, password: 'errada' }))).toBe(
        'DISKS_WRONG_PASSWORD',
      );
      expect(deleted()).toBe(false);
    });

    it('utilizador inexistente dá DISKS_WRONG_PASSWORD', async () => {
      expect(await code(service().remove({ ...base, userId: 99 }))).toBe('DISKS_WRONG_PASSWORD');
      expect(deleted()).toBe(false);
    });

    itLinux('com o PC ligado dá GAMEDISK_IN_USE e não apaga nada', async () => {
      setConnected(true);
      expect(await code(service().remove(base))).toBe('GAMEDISK_IN_USE');
      expect(deleted()).toBe(false);
    });

    it('sem privilégios dá DISKS_NOT_PRIVILEGED', async () => {
      privileged = false;
      expect(await code(service().remove(base))).toBe('DISKS_NOT_PRIVILEGED');
    });

    it('fora do Linux dá GAMEDISK_UNSUPPORTED', async () => {
      expect(await code(service('win32').remove(base))).toBe('GAMEDISK_UNSUPPORTED');
    });
  });
});
