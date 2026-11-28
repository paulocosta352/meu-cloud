import { describe, expect, it } from 'vitest';
import { listDisks, markRecommended, parseProcMounts, type Disk } from '../../src/storage/disks.ts';

describe('parseProcMounts', () => {
  const mounts = (text: string) => parseProcMounts(text).map((c) => c.mount);

  it('aceita ext4 e zfs como discos locais', () => {
    const result = parseProcMounts(
      ['/dev/sda1 / ext4 rw 0 0', 'tank/dados /mnt/tank zfs rw 0 0'].join('\n'),
    );
    expect(result).toEqual([
      { mount: '/', isNetwork: false },
      { mount: '/mnt/tank', isNetwork: false },
    ]);
  });

  it('marca nfs e cifs como discos de rede', () => {
    const result = parseProcMounts(
      ['srv:/export /mnt/nas nfs4 rw 0 0', '//srv/share /mnt/smb cifs rw 0 0'].join('\n'),
    );
    expect(result).toHaveLength(2);
    expect(result.every((c) => c.isNetwork)).toBe(true);
  });

  it('ignora sistemas de ficheiros virtuais', () => {
    const text = [
      'proc /proc proc rw 0 0',
      'tmpfs /tmp tmpfs rw 0 0',
      'overlay /var overlay rw 0 0',
    ];
    expect(mounts(text.join('\n'))).toEqual([]);
  });

  it.each(['/boot', '/boot/efi', '/snap/core/1', '/var/lib/docker/x', '/run/user/1000'])(
    'ignora o ponto de montagem %s mesmo sendo ext4',
    (mount) => {
      expect(mounts(`/dev/sda2 ${mount} ext4 rw 0 0`)).toEqual([]);
    },
  );

  it('não confunde /bootcamp com /boot', () => {
    expect(mounts('/dev/sdb1 /bootcamp ext4 rw 0 0')).toEqual(['/bootcamp']);
  });

  it('converte o escape de espaço (barra invertida + 040) num espaço no nome', () => {
    const line = '/dev/sdc1 /mnt/Disco' + String.fromCharCode(92) + '040Externo ext4 rw 0 0';
    expect(mounts(line)).toEqual(['/mnt/Disco Externo']);
  });

  it('ignora linhas vazias ou incompletas', () => {
    expect(mounts('\n/dev/sda1\n\n')).toEqual([]);
  });
});

const disk = (over: Partial<Disk>): Disk => ({
  mount: '/x',
  suggestedPath: '/x/MeuCloud',
  totalBytes: 100,
  freeBytes: 50,
  isSystem: false,
  isNetwork: false,
  recommended: false,
  ...over,
});

describe('markRecommended', () => {
  it('prefere o disco local não-sistema com mais espaço livre', () => {
    const disks = [
      disk({ mount: '/', isSystem: true, freeBytes: 900 }),
      disk({ mount: '/a', freeBytes: 100 }),
      disk({ mount: '/b', freeBytes: 300 }),
      disk({ mount: '/nas', isNetwork: true, freeBytes: 5000 }),
    ];
    markRecommended(disks);
    expect(disks.filter((d) => d.recommended).map((d) => d.mount)).toEqual(['/b']);
  });

  it('sem alternativas recomenda o que houver (com mais espaço)', () => {
    const disks = [
      disk({ mount: '/', isSystem: true, freeBytes: 100 }),
      disk({ mount: '/nas', isNetwork: true, freeBytes: 500 }),
    ];
    markRecommended(disks);
    expect(disks.find((d) => d.recommended)?.mount).toBe('/nas');
  });

  it('com só o disco do sistema recomenda-o', () => {
    const disks = [disk({ isSystem: true })];
    markRecommended(disks);
    expect(disks[0]!.recommended).toBe(true);
  });

  it('limpa recomendações anteriores', () => {
    const disks = [
      disk({ mount: '/a', recommended: true, freeBytes: 1 }),
      disk({ mount: '/b', freeBytes: 9 }),
    ];
    markRecommended(disks);
    expect(disks.map((d) => d.recommended)).toEqual([false, true]);
  });

  it('lista vazia não falha', () => {
    expect(() => markRecommended([])).not.toThrow();
  });
});

describe('listDisks', () => {
  it('devolve pelo menos um disco no SO atual, com sugestão a acabar em MeuCloud', async () => {
    const disks = await listDisks();
    expect(disks.length).toBeGreaterThanOrEqual(1);
    for (const d of disks) {
      expect(d.suggestedPath.endsWith('MeuCloud')).toBe(true);
      expect(d.totalBytes).toBeGreaterThan(0);
    }
  });

  it('recomenda exatamente um disco', async () => {
    const disks = await listDisks();
    expect(disks.filter((d) => d.recommended)).toHaveLength(1);
  });
});
