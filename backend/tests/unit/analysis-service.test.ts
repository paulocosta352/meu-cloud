import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import {
  AnalysisService,
  hashFile,
  kindOf,
  type AnalysisStatus,
} from '../../src/modules/analysis/analysis.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';

const KB = 1024;

describe('kindOf', () => {
  it.each([
    ['foto.jpg', 'image'],
    ['foto.png', 'image'],
    ['filme.mp4', 'video'],
    ['musica.mp3', 'audio'],
    ['relatorio.pdf', 'document'],
    ['notas.txt', 'document'],
    ['pacote.zip', 'archive'],
  ])('%s é do tipo %s', (name, kind) => {
    expect(kindOf(name)).toBe(kind);
  });

  it('ignora maiúsculas na extensão', () => {
    expect(kindOf('FOTO.JPG')).toBe('image');
    expect(kindOf('Filme.MkV')).toBe('video');
  });

  it('ficheiro sem extensão é "other"', () => {
    expect(kindOf('Makefile')).toBe('other');
  });

  it('extensão desconhecida é "other"', () => {
    expect(kindOf('dados.xyz')).toBe('other');
  });

  it('usa só a última extensão', () => {
    expect(kindOf('copia.pdf.zip')).toBe('archive');
  });
});

describe('hashFile', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-hash-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('dá o SHA-256 conhecido de um ficheiro inteiro', async () => {
    const f = path.join(dir, 'a.txt');
    fs.writeFileSync(f, 'abc');
    expect(await hashFile(f)).toBe(
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  it('ficheiros com o mesmo conteúdo têm o mesmo hash', async () => {
    fs.writeFileSync(path.join(dir, 'a'), 'igual');
    fs.writeFileSync(path.join(dir, 'b'), 'igual');
    expect(await hashFile(path.join(dir, 'a'))).toBe(await hashFile(path.join(dir, 'b')));
  });

  it('com limite, só conta os primeiros bytes', async () => {
    fs.writeFileSync(path.join(dir, 'a'), 'abcdef');
    fs.writeFileSync(path.join(dir, 'b'), 'abcXYZ');
    expect(await hashFile(path.join(dir, 'a'), 3)).toBe(await hashFile(path.join(dir, 'b'), 3));
  });

  it('com limite, o hash é o dos primeiros bytes', async () => {
    fs.writeFileSync(path.join(dir, 'a'), 'abcdef');
    fs.writeFileSync(path.join(dir, 'abc'), 'abc');
    expect(await hashFile(path.join(dir, 'a'), 3)).toBe(await hashFile(path.join(dir, 'abc')));
  });

  it('sem limite, diferenças no fim mudam o hash', async () => {
    fs.writeFileSync(path.join(dir, 'a'), 'abcdef');
    fs.writeFileSync(path.join(dir, 'b'), 'abcXYZ');
    expect(await hashFile(path.join(dir, 'a'))).not.toBe(await hashFile(path.join(dir, 'b')));
  });

  it('rejeita quando o ficheiro não existe', async () => {
    await expect(hashFile(path.join(dir, 'nao-existe'))).rejects.toThrow();
  });
});

describe('AnalysisService', () => {
  let tmp: string;
  let base: string;
  let layout: StorageLayout;
  let service: AnalysisService;
  let ctx: SpaceContext;

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-analysis-'));
    base = path.join(tmp, 'disco');
    fs.mkdirSync(base);
    layout = new StorageLayout(path.join(tmp, 'storage'), true);
    layout.initialize();
    service = new AnalysisService(layout);
    ctx = { userId: 1, space: 'shared', external: { id: 1, base } };
  });
  afterEach(() => fs.rmSync(tmp, { recursive: true, force: true }));

  const write = (rel: string, content: string | Buffer, mtime?: Date) => {
    const full = path.join(base, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    if (mtime) fs.utimesSync(full, mtime, mtime);
  };

  const finish = async (c: SpaceContext = ctx): Promise<AnalysisStatus> => {
    await service.start(c);
    for (let i = 0; i < 500; i++) {
      const s = service.status(c);
      if (s.state === 'done' || s.state === 'failed') return s;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('a análise não terminou');
  };

  const result = async () => {
    const s = await finish();
    expect(s.state).toBe('done');
    return s.result!;
  };

  describe('keyOf', () => {
    it('o espaço pessoal é diferente para cada pessoa', () => {
      const a = AnalysisService.keyOf({ userId: 1, space: 'personal' });
      const b = AnalysisService.keyOf({ userId: 2, space: 'personal' });
      expect(a).not.toBe(b);
    });

    it('o espaço partilhado é o mesmo para toda a gente', () => {
      expect(AnalysisService.keyOf({ userId: 1, space: 'shared' })).toBe(
        AnalysisService.keyOf({ userId: 2, space: 'shared' }),
      );
    });

    it('o espaço partilhado difere do pessoal', () => {
      expect(AnalysisService.keyOf({ userId: 1, space: 'shared' })).not.toBe(
        AnalysisService.keyOf({ userId: 1, space: 'personal' }),
      );
    });

    it('pasta partilhada difere do pessoal e de outras pastas partilhadas', () => {
      const personal = AnalysisService.keyOf({ userId: 1, space: 'personal' });
      const a = AnalysisService.keyOf({ userId: 1, space: 'personal', root: 'Família' });
      const b = AnalysisService.keyOf({ userId: 1, space: 'personal', root: 'Trabalho' });
      expect(new Set([personal, a, b]).size).toBe(3);
    });

    it('pasta de disco difere por id e de tudo o resto', () => {
      const e1 = AnalysisService.keyOf({
        userId: 1,
        space: 'shared',
        external: { id: 1, base: 'x' },
      });
      const e2 = AnalysisService.keyOf({
        userId: 1,
        space: 'shared',
        external: { id: 2, base: 'x' },
      });
      expect(e1).not.toBe(e2);
      expect(e1).not.toBe(AnalysisService.keyOf({ userId: 1, space: 'shared' }));
    });
  });

  describe('estado', () => {
    it('sem análise começada está idle', () => {
      expect(service.status(ctx)).toMatchObject({ state: 'idle', result: null, error: null });
    });

    it('start enquanto corre devolve o mesmo estado', async () => {
      for (let i = 0; i < 20; i++) write(`d${i}/f.txt`, 'x');
      const first = await service.start(ctx);
      expect(first.state).toBe('scanning');
      const second = await service.start(ctx);
      expect(second).toBe(first);
      await finish();
    });

    it('depois de terminar, start recomeça uma análise nova', async () => {
      write('a.txt', 'x');
      const s1 = await finish();
      write('b.txt', 'yy');
      const s2 = await finish();
      expect(s2).not.toBe(s1);
      expect(s2.result!.totalFiles).toBe(2);
    });

    it('start rejeita quando a raiz não existe', async () => {
      fs.rmSync(base, { recursive: true });
      await expect(service.start(ctx)).rejects.toThrow();
    });

    it('rootOf a lançar faz o start rejeitar e não deixa estado', async () => {
      const broken = {
        rootOf: async () => {
          throw new Error('sem disco');
        },
      } as unknown as StorageLayout;
      const svc = new AnalysisService(broken);
      await expect(svc.start(ctx)).rejects.toThrow('sem disco');
      expect(svc.status(ctx).state).toBe('idle');
    });

    it('fica failed se a análise rebenta a meio', async () => {
      const svc = new AnalysisService(layout);
      (svc as unknown as { walk: () => Promise<void> }).walk = async () => {
        throw new Error('disco avariado');
      };
      await svc.start(ctx);
      await new Promise((r) => setTimeout(r, 30));
      expect(svc.status(ctx)).toMatchObject({ state: 'failed', error: 'disco avariado' });
    });
  });

  describe('resultado', () => {
    it('pasta vazia: zeros e sem duplicados', async () => {
      const r = await result();
      expect(r).toMatchObject({ totalBytes: 0, totalFiles: 0, duplicates: [], duplicateBytes: 0 });
      expect(r.largest).toEqual([]);
    });

    it('byKind e totais', async () => {
      write('a.jpg', '12345');
      write('sub/b.PNG', '123');
      write('c.mp4', '1234567890');
      write('d.pdf', '12');
      write('semext', '1');
      const r = await result();
      expect(r.totalBytes).toBe(21);
      expect(r.totalFiles).toBe(5);
      expect(r.byKind.image).toEqual({ bytes: 8, files: 2 });
      expect(r.byKind.video).toEqual({ bytes: 10, files: 1 });
      expect(r.byKind.document).toEqual({ bytes: 2, files: 1 });
      expect(r.byKind.other).toEqual({ bytes: 1, files: 1 });
      expect(r.byKind.audio).toEqual({ bytes: 0, files: 0 });
      expect(r.byKind.archive).toEqual({ bytes: 0, files: 0 });
    });

    it('largest ordena por tamanho e limita a 50', async () => {
      for (let i = 1; i <= 55; i++) write(`f${i}.txt`, 'x'.repeat(i));
      const r = await result();
      expect(r.largest).toHaveLength(50);
      expect(r.largest[0]).toMatchObject({ path: 'f55.txt', size: 55 });
      expect(r.largest[49]!.size).toBe(6);
    });

    it('oldest ordena do mais antigo e limita a 50', async () => {
      const day = 86_400_000;
      for (let i = 0; i < 55; i++) {
        write(`f${i}.txt`, 'x', new Date(Date.UTC(2020, 0, 1) + (54 - i) * day));
      }
      const r = await result();
      expect(r.oldest).toHaveLength(50);
      expect(r.oldest[0]!.path).toBe('f54.txt');
      expect(r.oldest[1]!.path).toBe('f53.txt');
      const dates = r.oldest.map((f) => f.modifiedAt);
      expect([...dates].sort()).toEqual(dates);
    });

    it('caminhos usam / e são relativos à raiz', async () => {
      write('a/b/c.txt', 'x');
      const r = await result();
      expect(r.largest[0]!.path).toBe('a/b/c.txt');
    });

    it('ignora ficheiros .part', async () => {
      write('a.txt', 'x');
      write('grande.mp4.part', 'yyyyyyyy');
      const r = await result();
      expect(r.totalFiles).toBe(1);
      expect(r.totalBytes).toBe(1);
    });

    it('ignora atalhos (symlinks)', async (task) => {
      write('a.txt', 'xxx');
      const outside = path.join(tmp, 'fora.txt');
      fs.writeFileSync(outside, 'yyyyyyyyyy');
      try {
        fs.symlinkSync(outside, path.join(base, 'atalho.txt'), 'file');
        fs.symlinkSync(tmp, path.join(base, 'atalho-pasta'), 'dir');
      } catch {
        task.skip();
        return;
      }
      const r = await result();
      expect(r.totalFiles).toBe(1);
      expect(r.totalBytes).toBe(3);
    });
  });

  describe('duplicados', () => {
    it('encontra ficheiros iguais', async () => {
      write('a.txt', 'conteudo igual');
      write('sub/b.txt', 'conteudo igual');
      write('c.txt', 'conteudo diferente!');
      const r = await result();
      expect(r.duplicates).toHaveLength(1);
      expect(r.duplicates[0]!.files.map((f) => f.path).sort()).toEqual(['a.txt', 'sub/b.txt']);
      expect(r.duplicates[0]).toMatchObject({ size: 14, wastedBytes: 14 });
      expect(r.duplicateBytes).toBe(14);
    });

    it('mesmo tamanho mas conteúdo diferente não são duplicados', async () => {
      write('a.txt', 'aaaa');
      write('b.txt', 'bbbb');
      expect((await result()).duplicates).toEqual([]);
    });

    it('mesmo tamanho, diferentes logo no início (> 64 KB) não são duplicados', async () => {
      const a = Buffer.alloc(100 * KB, 1);
      const b = Buffer.alloc(100 * KB, 1);
      b[0] = 2;
      write('a.bin', a);
      write('b.bin', b);
      expect((await result()).duplicates).toEqual([]);
    });

    it('mesmo tamanho, iguais no início e diferentes só no fim (> 64 KB) não são duplicados', async () => {
      const a = Buffer.alloc(100 * KB, 1);
      const b = Buffer.alloc(100 * KB, 1);
      b[b.length - 1] = 2;
      write('a.bin', a);
      write('b.bin', b);
      expect((await result()).duplicates).toEqual([]);
    });

    it('ficheiros grandes iguais são duplicados', async () => {
      write('a.bin', Buffer.alloc(100 * KB, 7));
      write('b.bin', Buffer.alloc(100 * KB, 7));
      const r = await result();
      expect(r.duplicates).toHaveLength(1);
      expect(r.duplicates[0]!.wastedBytes).toBe(100 * KB);
    });

    it('ficheiros vazios não contam como duplicados', async () => {
      write('a.txt', '');
      write('b.txt', '');
      const r = await result();
      expect(r.duplicates).toEqual([]);
      expect(r.totalFiles).toBe(2);
    });

    it('grupo de 3 tem wastedBytes = tamanho × 2', async () => {
      write('a.txt', '1234567890');
      write('b.txt', '1234567890');
      write('c.txt', '1234567890');
      const r = await result();
      expect(r.duplicates).toHaveLength(1);
      expect(r.duplicates[0]).toMatchObject({ size: 10, wastedBytes: 20 });
      expect(r.duplicates[0]!.files).toHaveLength(3);
    });

    it('grupos ordenados por wastedBytes (maior primeiro)', async () => {
      write('p1.txt', '12');
      write('p2.txt', '12');
      write('g1.txt', 'x'.repeat(500));
      write('g2.txt', 'x'.repeat(500));
      write('m1.txt', 'y'.repeat(50));
      write('m2.txt', 'y'.repeat(50));
      write('m3.txt', 'y'.repeat(50));
      const r = await result();
      expect(r.duplicates.map((g) => g.wastedBytes)).toEqual([500, 100, 2]);
      expect(r.duplicateBytes).toBe(602);
    });

    it('ficheiros de cada grupo vão do mais antigo para o mais recente', async () => {
      write('novo.txt', 'igual', new Date('2024-06-01T00:00:00Z'));
      write('velho.txt', 'igual', new Date('2020-01-01T00:00:00Z'));
      write('meio.txt', 'igual', new Date('2022-01-01T00:00:00Z'));
      const r = await result();
      expect(r.duplicates[0]!.files.map((f) => f.path)).toEqual([
        'velho.txt',
        'meio.txt',
        'novo.txt',
      ]);
    });

    it('dois grupos distintos com o mesmo tamanho ficam separados', async () => {
      write('a1.txt', 'aaaa');
      write('a2.txt', 'aaaa');
      write('b1.txt', 'bbbb');
      write('b2.txt', 'bbbb');
      expect((await result()).duplicates).toHaveLength(2);
    });

    it('.part não conta como cópia', async () => {
      write('a.txt', 'igual');
      write('b.txt.part', 'igual');
      expect((await result()).duplicates).toEqual([]);
    });

    it('o progresso de hashing chega ao total', async () => {
      write('a.txt', 'igual');
      write('b.txt', 'igual');
      const s = await finish();
      expect(s.bytesToHash).toBeGreaterThan(0);
      expect(s.hashedBytes).toBe(s.bytesToHash);
      expect(s.scannedFiles).toBe(2);
    });
  });

  describe('folders', () => {
    beforeEach(() => {
      write('raiz.txt', '1');
      write('A/a1.txt', '1234567890');
      write('A/fundo/a2.txt', '12345');
      write('A/fundo/mais/a3.txt', '123');
      write('B/b1.txt', '12345678901234567890');
      write('C/c1.txt', '12');
    });

    it('antes de analisar devolve lista vazia', () => {
      expect(service.folders(ctx, '')).toEqual([]);
    });

    it('na raiz devolve só subpastas diretas, ordenadas por bytes', async () => {
      await result();
      expect(service.folders(ctx, '')).toEqual([
        { path: 'B', bytes: 20, files: 1 },
        { path: 'A', bytes: 18, files: 3 },
        { path: 'C', bytes: 2, files: 1 },
      ]);
    });

    it('dentro de uma pasta devolve as suas subpastas diretas', async () => {
      await result();
      expect(service.folders(ctx, 'A')).toEqual([{ path: 'A/fundo', bytes: 8, files: 2 }]);
      expect(service.folders(ctx, 'A/fundo')).toEqual([
        { path: 'A/fundo/mais', bytes: 3, files: 1 },
      ]);
    });

    it('pasta sem subpastas ou inexistente devolve lista vazia', async () => {
      await result();
      expect(service.folders(ctx, 'B')).toEqual([]);
      expect(service.folders(ctx, 'nao-existe')).toEqual([]);
    });

    it('um prefixo parcial não é tomado por pasta (A não apanha AB)', async () => {
      write('AB/x.txt', '1');
      await result();
      expect(service.folders(ctx, 'A').map((f) => f.path)).toEqual(['A/fundo']);
    });

    it('é por espaço: outro contexto não vê estas pastas', async () => {
      await result();
      expect(service.folders({ userId: 9, space: 'personal' }, '')).toEqual([]);
    });
  });
});
