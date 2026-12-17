import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import type { DiskHealth } from '../../src/modules/health/health.probes.ts';
import {
  findProblems,
  formatBytes,
  spaceStatus,
  worst,
  type HealthSnapshot,
} from '../../src/modules/health/health.service.ts';
import { createTestApp, type TestContext } from '../helpers/test-app.ts';

function disk(overrides: Partial<DiskHealth> = {}): DiskHealth {
  return {
    id: 'sda',
    name: 'Disco A',
    serial: 'SER1',
    kind: 'hdd',
    sizeBytes: 1_000_000_000_000,
    status: 'ok',
    temperatureC: 35,
    powerOnHours: 100,
    wearPercent: null,
    badSectors: 0,
    ...overrides,
  };
}

type Base = Omit<HealthSnapshot, 'checkedAt'>;
function base(overrides: Partial<Base> = {}): Base {
  return {
    source: 'smartctl',
    storageAvailable: true,
    disks: [],
    pools: [],
    space: [],
    ...overrides,
  };
}

describe('formatBytes', () => {
  it.each([
    [0, '0 B'],
    [999, '999 B'],
    [1000, '1.0 KB'],
    [12_300_000_000, '12.3 GB'],
    [2_500_000_000_000, '2.5 TB'],
    [5_000_000_000_000_000, '5000.0 TB'],
  ])('%d bytes → "%s"', (bytes, text) => {
    expect(formatBytes(bytes)).toBe(text);
  });
});

describe('spaceStatus', () => {
  it('10% livre ou mais é ok', () => {
    expect(spaceStatus(1000, 100)).toBe('ok');
    expect(spaceStatus(1000, 900)).toBe('ok');
  });

  it('menos de 10% livre é aviso', () => {
    expect(spaceStatus(1000, 99)).toBe('warning');
    expect(spaceStatus(1000, 50)).toBe('warning');
  });

  it('menos de 5% livre é crítico', () => {
    expect(spaceStatus(1000, 49)).toBe('critical');
    expect(spaceStatus(1000, 0)).toBe('critical');
  });

  it('tamanho total zero é desconhecido', () => {
    expect(spaceStatus(0, 0)).toBe('unknown');
  });
});

describe('worst', () => {
  it('escolhe o pior estado', () => {
    expect(worst('ok', 'warning')).toBe('warning');
    expect(worst('critical', 'warning')).toBe('critical');
    expect(worst('ok', 'unknown')).toBe('ok');
    expect(worst('unknown', 'ok')).toBe('ok');
    expect(worst('ok', 'ok')).toBe('ok');
  });
});

describe('findProblems', () => {
  it('sem problemas devolve lista vazia', () => {
    expect(findProblems(base({ disks: [disk()] }))).toEqual([]);
  });

  it('armazenamento indisponível é crítico', () => {
    expect(findProblems(base({ storageAvailable: false }))).toEqual([
      {
        key: 'storage',
        severity: 'critical',
        messageKey: 'health.alert.storageUnavailable',
        params: {},
      },
    ]);
  });

  it('pouco espaço usa o caminho na chave e a gravidade do espaço', () => {
    const problems = findProblems(
      base({
        space: [
          {
            name: 'meu-cloud',
            path: '/data',
            totalBytes: 1000,
            freeBytes: 40,
            status: 'critical',
          },
          { name: 'Filmes', path: '/mnt/f', totalBytes: 1000, freeBytes: 80, status: 'warning' },
          { name: 'Ok', path: '/mnt/ok', totalBytes: 1000, freeBytes: 800, status: 'ok' },
          { name: 'Sem', path: '/mnt/x', totalBytes: 0, freeBytes: 0, status: 'unknown' },
        ],
      }),
    );
    expect(problems.map((p) => [p.key, p.severity])).toEqual([
      ['space:/data', 'critical'],
      ['space:/mnt/f', 'warning'],
    ]);
    expect(problems[0]!.params).toEqual({ name: 'meu-cloud', free: '40 B', percent: 4 });
  });

  it('disco crítico e disco com aviso', () => {
    const problems = findProblems(
      base({
        disks: [
          disk({ serial: 'A', status: 'critical' }),
          disk({ serial: 'B', status: 'warning' }),
        ],
      }),
    );
    expect(problems.map((p) => [p.key, p.severity, p.messageKey])).toEqual([
      ['disk:A:failing', 'critical', 'health.alert.diskFailing'],
      ['disk:B:warning', 'warning', 'health.alert.diskWarning'],
    ]);
  });

  it('setores estragados, desgaste e temperatura são avisos', () => {
    const problems = findProblems(
      base({ disks: [disk({ badSectors: 5, wearPercent: 90, temperatureC: 60 })] }),
    );
    expect(problems.map((p) => [p.key, p.severity])).toEqual([
      ['disk:SER1:sectors', 'warning'],
      ['disk:SER1:wear', 'warning'],
      ['disk:SER1:hot', 'warning'],
    ]);
    expect(problems[0]!.params).toEqual({ name: 'Disco A', count: 5 });
    expect(problems[1]!.params).toEqual({ name: 'Disco A', percent: 90 });
    expect(problems[2]!.params).toEqual({ name: 'Disco A', celsius: 60 });
  });

  it('abaixo dos limites de desgaste e temperatura não há alerta', () => {
    expect(findProblems(base({ disks: [disk({ wearPercent: 89, temperatureC: 59 })] }))).toEqual(
      [],
    );
  });

  it('valores null não geram alertas', () => {
    const d = disk({ badSectors: null, wearPercent: null, temperatureC: null, status: 'unknown' });
    expect(findProblems(base({ disks: [d] }))).toEqual([]);
  });

  it('sem número de série usa o id do disco na chave', () => {
    const problems = findProblems(base({ disks: [disk({ serial: null, badSectors: 1 })] }));
    expect(problems[0]!.key).toBe('disk:sda:sectors');
  });

  it('pool que não está ONLINE é crítico', () => {
    const problems = findProblems(
      base({ pools: [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }] }),
    );
    expect(problems).toEqual([
      {
        key: 'pool:tank:state',
        severity: 'critical',
        messageKey: 'health.alert.poolState',
        params: { name: 'tank', state: 'DEGRADED' },
      },
    ]);
  });

  it('pool cheio: 80% é aviso e 90% é crítico', () => {
    const at = (capacityPercent: number) =>
      findProblems(base({ pools: [{ name: 'tank', state: 'ONLINE', capacityPercent }] }));
    expect(at(79)).toEqual([]);
    expect(at(80)[0]).toMatchObject({ key: 'pool:tank:full', severity: 'warning' });
    expect(at(89)[0]!.severity).toBe('warning');
    expect(at(90)[0]!.severity).toBe('critical');
  });
});

describe('HealthService', () => {
  let t: TestContext;
  const svc = () => t.container.healthService;

  beforeEach(async () => {
    t = await createTestApp();
  });
  afterEach(async () => {
    await t.close();
  });

  const addAdmin = async (name: string, email: string | null) => {
    await t.createUser(name, 'admin');
    if (email) t.container.usersService.setEmail(name, email);
  };

  describe('check', () => {
    it('sem problemas não cria alertas nem envia emails', async () => {
      await addAdmin('admin', 'admin@x.pt');
      t.probes.source = 'smartctl';
      t.probes.diskList = [disk()];
      const snap = await svc().check();
      expect(snap.source).toBe('smartctl');
      expect(snap.disks).toHaveLength(1);
      expect(snap.storageAvailable).toBe(true);
      expect(svc().alerts('pt').active).toEqual([]);
      expect(t.mailer.sent).toHaveLength(0);
    });

    it('guarda o resultado em snapshot', async () => {
      expect(svc().snapshot).toBeNull();
      const snap = await svc().check();
      expect(svc().snapshot).toBe(snap);
    });

    it('lê o espaço do armazenamento', async () => {
      const snap = await svc().check();
      expect(snap.space.length).toBeGreaterThanOrEqual(1);
      expect(snap.space[0]!.name).toBe('meu-cloud');
      expect(snap.space[0]!.totalBytes).toBeGreaterThan(0);
    });

    it('um problema novo fica como alerta ativo', async () => {
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await svc().check();
      const { active, resolved } = svc().alerts('en');
      expect(active).toHaveLength(1);
      expect(active[0]).toMatchObject({
        key: 'pool:tank:state',
        severity: 'critical',
        resolvedAt: null,
      });
      expect(resolved).toEqual([]);
    });

    it('problema repetido atualiza last_seen sem duplicar nem reenviar email', async () => {
      await addAdmin('admin', 'admin@x.pt');
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await svc().check();
      const first = svc().alerts('pt').active[0]!;
      await new Promise((r) => setTimeout(r, 5));
      await svc().check();
      const { active } = svc().alerts('pt');
      expect(active).toHaveLength(1);
      expect(active[0]!.id).toBe(first.id);
      expect(active[0]!.firstSeen).toBe(first.firstSeen);
      expect(active[0]!.lastSeen > first.lastSeen).toBe(true);
      expect(t.mailer.sent).toHaveLength(1);
    });

    it('problema que desaparece fica resolvido', async () => {
      t.probes.poolList = [{ name: 'tank', state: 'FAULTED', capacityPercent: 10 }];
      await svc().check();
      t.probes.poolList = [{ name: 'tank', state: 'ONLINE', capacityPercent: 10 }];
      await svc().check();
      const { active, resolved } = svc().alerts('pt');
      expect(active).toEqual([]);
      expect(resolved).toHaveLength(1);
      expect(resolved[0]!.resolvedAt).not.toBeNull();
      expect(svc().counts()).toEqual({ warning: 0, critical: 0 });
    });

    it('problema que volta depois de resolvido cria um alerta novo e envia email', async () => {
      await addAdmin('admin', 'admin@x.pt');
      const bad = [{ name: 'tank', state: 'FAULTED', capacityPercent: 10 }];
      t.probes.poolList = bad;
      await svc().check();
      t.probes.poolList = [];
      await svc().check();
      t.probes.poolList = bad;
      await svc().check();
      const { active, resolved } = svc().alerts('pt');
      expect(active).toHaveLength(1);
      expect(resolved).toHaveLength(1);
      expect(t.mailer.sent).toHaveLength(2);
    });

    it('aviso que passa a crítico envia email outra vez e atualiza a gravidade', async () => {
      await addAdmin('admin', 'admin@x.pt');
      t.probes.poolList = [{ name: 'tank', state: 'ONLINE', capacityPercent: 85 }];
      await svc().check();
      expect(t.mailer.sent).toHaveLength(1);
      t.probes.poolList = [{ name: 'tank', state: 'ONLINE', capacityPercent: 95 }];
      await svc().check();
      expect(t.mailer.sent).toHaveLength(2);
      const { active } = svc().alerts('pt');
      expect(active).toHaveLength(1);
      expect(active[0]!.severity).toBe('critical');
      expect(active[0]!.message).toContain('95%');
    });

    it('crítico que desce para aviso não envia email', async () => {
      await addAdmin('admin', 'admin@x.pt');
      t.probes.poolList = [{ name: 'tank', state: 'ONLINE', capacityPercent: 95 }];
      await svc().check();
      t.probes.poolList = [{ name: 'tank', state: 'ONLINE', capacityPercent: 85 }];
      await svc().check();
      expect(t.mailer.sent).toHaveLength(1);
      expect(svc().alerts('pt').active[0]!.severity).toBe('warning');
    });

    it('o email vai só para admins com email, com a lista dos problemas', async () => {
      await addAdmin('com', 'com@x.pt');
      await addAdmin('sem', null);
      const user = await t.createUser('ana');
      t.container.usersService.setEmail(user.user.username, 'ana@x.pt');
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await svc().check();
      expect(t.mailer.sent).toHaveLength(1);
      const mail = t.mailer.sent[0]!;
      expect(mail.to).toBe('com@x.pt');
      expect(mail.subject).toContain('meu-cloud');
      expect(mail.text).toContain('- ');
      expect(mail.text).toContain('tank');
    });

    it('sem admins com email não envia nada', async () => {
      await addAdmin('admin', null);
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await svc().check();
      expect(t.mailer.sent).toHaveLength(0);
      expect(svc().alerts('pt').active).toHaveLength(1);
    });

    it('uma falha do mailer não estraga a verificação e os outros admins recebem', async () => {
      await addAdmin('admin1', 'a1@x.pt');
      await addAdmin('admin2', 'a2@x.pt');
      const received: string[] = [];
      t.mailer.send = async (m) => {
        if (m.to === 'a1@x.pt') throw new Error('SMTP em baixo');
        received.push(m.to);
      };
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      const snap = await svc().check();
      expect(snap.pools).toHaveLength(1);
      expect(received).toEqual(['a2@x.pt']);
      expect(svc().alerts('pt').active).toHaveLength(1);
    });

    it('verificações em simultâneo partilham a mesma promessa', async () => {
      const a = svc().check();
      const b = svc().check();
      expect(a).toBe(b);
      expect(await a).toBe(await b);
    });

    it('depois de terminar, uma nova verificação faz outra leitura', async () => {
      const a = await svc().check();
      const b = await svc().check();
      expect(b).not.toBe(a);
    });

    it('o estado do disco piora com os problemas encontrados', async () => {
      t.probes.diskList = [disk({ status: 'ok', badSectors: 4 })];
      const snap = await svc().check();
      expect(snap.disks[0]!.status).toBe('warning');
    });

    it('um disco crítico continua crítico mesmo com problemas mais leves', async () => {
      t.probes.diskList = [disk({ status: 'critical', badSectors: 4 })];
      const snap = await svc().check();
      expect(snap.disks[0]!.status).toBe('critical');
    });

    it('o problema de um disco não afeta o estado de outro', async () => {
      t.probes.diskList = [
        disk({ serial: 'A', badSectors: 4 }),
        disk({ serial: 'B', id: 'sdb', status: 'ok' }),
      ];
      const snap = await svc().check();
      expect(snap.disks.map((d) => d.status)).toEqual(['warning', 'ok']);
    });
  });

  describe('counts', () => {
    it('conta os alertas ativos por gravidade', async () => {
      expect(svc().counts()).toEqual({ warning: 0, critical: 0 });
      t.probes.poolList = [
        { name: 'a', state: 'DEGRADED', capacityPercent: 85 },
        { name: 'b', state: 'ONLINE', capacityPercent: 85 },
      ];
      await svc().check();
      // a: critical (state) + warning (full); b: warning (full)
      expect(svc().counts()).toEqual({ warning: 2, critical: 1 });
    });
  });

  describe('alerts', () => {
    it('a mensagem sai na língua pedida', async () => {
      t.probes.poolList = [{ name: 'tank', state: 'DEGRADED', capacityPercent: 10 }];
      await svc().check();
      expect(svc().alerts('en').active[0]!.message).toBe(
        'ZFS pool tank is DEGRADED: one of the disks failed',
      );
      expect(svc().alerts('pt').active[0]!.message).not.toBe(svc().alerts('en').active[0]!.message);
    });

    it('os críticos vêm primeiro e depois os mais recentes', async () => {
      t.probes.poolList = [{ name: 'a', state: 'ONLINE', capacityPercent: 85 }];
      await svc().check();
      await new Promise((r) => setTimeout(r, 5));
      t.probes.poolList = [
        { name: 'a', state: 'ONLINE', capacityPercent: 85 },
        { name: 'b', state: 'ONLINE', capacityPercent: 85 },
        { name: 'c', state: 'FAULTED', capacityPercent: 1 },
      ];
      await svc().check();
      const keys = svc()
        .alerts('pt')
        .active.map((a) => a.key);
      expect(keys).toEqual(['pool:c:state', 'pool:b:full', 'pool:a:full']);
    });

    it('os resolvidos são limitados a 20', async () => {
      for (let i = 0; i < 22; i++) {
        t.probes.poolList = [{ name: `p${i}`, state: 'FAULTED', capacityPercent: 1 }];
        await svc().check();
      }
      t.probes.poolList = [];
      await svc().check();
      expect(svc().alerts('pt').resolved).toHaveLength(20);
    });
  });
});
