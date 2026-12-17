import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import {
  BackupRepo,
  backupFile,
  restoreFile,
  snapshotIdFor,
  walk,
  WrongPasswordError,
  type Snapshot,
  type SnapshotEntry,
} from '../../src/modules/backup/backup.engine.ts';
import { MAX_CHUNK } from '../../src/modules/backup/backup.chunker.ts';
import { FolderTarget, type BackupTarget } from '../../src/modules/backup/backup.targets.ts';

const KDF = { N: 1024, r: 8, p: 1 };
const PASSWORD = 'password-do-backup';

/** In-memory destination that counts uploads. */
class MemoryTarget implements BackupTarget {
  readonly objects = new Map<string, Buffer>();
  puts: string[] = [];
  async put(name: string, data: Buffer) {
    this.puts.push(name);
    this.objects.set(name, Buffer.from(data));
  }
  async get(name: string) {
    return this.objects.get(name) ?? null;
  }
  async list(prefix: string) {
    return [...this.objects.keys()].filter((n) => n.startsWith(prefix)).sort();
  }
  async remove(name: string) {
    this.objects.delete(name);
  }
  async close() {}
}

const snapshot = (entries: SnapshotEntry[], createdAt = '2026-01-01T00:00:00.000Z'): Snapshot => ({
  version: 1,
  createdAt,
  externals: {},
  entries,
});

describe('BackupRepo.openOrCreate', () => {
  it('cria a configuração num destino vazio', async () => {
    const target = new MemoryTarget();
    const { created } = await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    expect(created).toBe(true);
    expect(target.objects.has('config')).toBe(true);
  });

  it('a configuração não contém a password', async () => {
    const target = new MemoryTarget();
    await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    expect(target.objects.get('config')!.toString()).not.toContain(PASSWORD);
  });

  it('reabre com a mesma password e lê o que lá estava', async () => {
    const target = new MemoryTarget();
    const first = await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    const { id } = await first.repo.putChunk(Buffer.from('conteudo'));
    const second = await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    expect(second.created).toBe(false);
    expect((await second.repo.readChunk(id)).toString()).toBe('conteudo');
  });

  it('lança WrongPasswordError com a password errada', async () => {
    const target = new MemoryTarget();
    await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    await expect(BackupRepo.openOrCreate(target, 'password-errada-1', KDF)).rejects.toBeInstanceOf(
      WrongPasswordError,
    );
  });

  it('não altera a configuração ao reabrir', async () => {
    const target = new MemoryTarget();
    await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    const before = target.objects.get('config')!;
    await BackupRepo.openOrCreate(target, PASSWORD, KDF);
    expect(target.objects.get('config')!.equals(before)).toBe(true);
    expect(target.puts).toEqual(['config']);
  });
});

describe('BackupRepo.putChunk e blocos', () => {
  let target: MemoryTarget;
  let repo: BackupRepo;
  beforeEach(async () => {
    target = new MemoryTarget();
    repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
    await repo.loadKnown();
  });

  it('envia um bloco novo e diz que foi enviado', async () => {
    const res = await repo.putChunk(Buffer.from('abc'));
    expect(res.uploaded).toBe(true);
    expect(target.objects.has(`data/${res.id.slice(0, 2)}/${res.id}`)).toBe(true);
  });

  it('o mesmo conteúdo só é enviado uma vez', async () => {
    const a = await repo.putChunk(Buffer.from('igual'));
    const b = await repo.putChunk(Buffer.from('igual'));
    expect(b.id).toBe(a.id);
    expect(b.uploaded).toBe(false);
    expect(target.puts.filter((n) => n.startsWith('data/'))).toHaveLength(1);
  });

  it('o bloco guardado no destino não contém o texto original', async () => {
    await repo.putChunk(Buffer.from('texto-secreto-no-bloco'));
    for (const [name, bytes] of target.objects) {
      if (name.startsWith('data/'))
        expect(bytes.includes(Buffer.from('texto-secreto'))).toBe(false);
    }
  });

  it('hasChunk reflete os blocos conhecidos', async () => {
    const { id } = await repo.putChunk(Buffer.from('x'));
    expect(repo.hasChunk(id)).toBe(true);
    expect(repo.hasChunk('0'.repeat(64))).toBe(false);
  });

  it('loadKnown lê os blocos que já estão no destino', async () => {
    const { id } = await repo.putChunk(Buffer.from('x'));
    const again = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
    expect(again.hasChunk(id)).toBe(false);
    expect((await again.loadKnown()).has(id)).toBe(true);
    expect((await again.putChunk(Buffer.from('x'))).uploaded).toBe(false);
  });

  it('se o envio falhar, o bloco não fica como conhecido (e pode voltar a tentar-se)', async () => {
    const original = target.put.bind(target);
    target.put = async () => {
      throw new Error('sem rede');
    };
    await expect(repo.putChunk(Buffer.from('falha'))).rejects.toThrow('sem rede');
    target.put = original;
    expect((await repo.putChunk(Buffer.from('falha'))).uploaded).toBe(true);
  });

  it('readChunk de um bloco em falta lança', async () => {
    await expect(repo.readChunk('f'.repeat(64))).rejects.toThrow('bloco em falta');
  });

  it('readChunk de um bloco trocado de nome lança', async () => {
    const a = await repo.putChunk(Buffer.from('aaa'));
    const b = await repo.putChunk(Buffer.from('bbb'));
    const nameA = `data/${a.id.slice(0, 2)}/${a.id}`;
    const nameB = `data/${b.id.slice(0, 2)}/${b.id}`;
    target.objects.set(nameA, target.objects.get(nameB)!);
    await expect(repo.readChunk(a.id)).rejects.toThrow();
  });
});

describe('snapshots', () => {
  let target: MemoryTarget;
  let repo: BackupRepo;
  beforeEach(async () => {
    target = new MemoryTarget();
    repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
  });

  it('escreve e lê um snapshot', async () => {
    const snap = snapshot([{ p: 'cloud/a.txt', s: 1, m: 2, c: ['abc'] }]);
    await repo.writeSnapshot('2026-01-01', snap);
    expect(await repo.readSnapshot('2026-01-01')).toEqual(snap);
  });

  it('ler um snapshot inexistente devolve null', async () => {
    expect(await repo.readSnapshot('nao-existe')).toBeNull();
  });

  it('o snapshot no destino não mostra os nomes dos ficheiros', async () => {
    await repo.writeSnapshot('s1', snapshot([{ p: 'cloud/segredo-nome.txt', s: 1, m: 2, c: [] }]));
    expect(target.objects.get('snapshots/s1')!.includes(Buffer.from('segredo-nome'))).toBe(false);
  });

  it('lista os snapshots do mais antigo para o mais recente', async () => {
    await repo.writeSnapshot('2026-03', snapshot([]));
    await repo.writeSnapshot('2026-01', snapshot([]));
    await repo.writeSnapshot('2026-02', snapshot([]));
    expect(await repo.listSnapshots()).toEqual(['2026-01', '2026-02', '2026-03']);
  });

  it('listar sem snapshots devolve lista vazia', async () => {
    expect(await repo.listSnapshots()).toEqual([]);
  });

  it('snapshotIdFor não tem ":" nem "." e ordena por data', () => {
    const a = snapshotIdFor(new Date('2026-01-02T03:04:05.678Z'));
    const b = snapshotIdFor(new Date('2026-01-03T00:00:00.000Z'));
    expect(a).toBe('2026-01-02T03-04-05-678Z');
    expect(a).not.toMatch(/[:.]/);
    expect(a < b).toBe(true);
  });
});

describe('BackupRepo.prune', () => {
  let target: MemoryTarget;
  let repo: BackupRepo;
  beforeEach(async () => {
    target = new MemoryTarget();
    repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
    await repo.loadKnown();
  });

  const dataBlocks = () => [...target.objects.keys()].filter((n) => n.startsWith('data/'));

  it('mantém os N mais recentes e apaga os antigos', async () => {
    for (const id of ['s1', 's2', 's3']) await repo.writeSnapshot(id, snapshot([]));
    const res = await repo.prune(2);
    expect(res.snapshots).toBe(1);
    expect(await repo.listSnapshots()).toEqual(['s2', 's3']);
  });

  it('só apaga os blocos que nenhum snapshot guardado usa', async () => {
    const velho = (await repo.putChunk(Buffer.from('so-no-velho'))).id;
    const comum = (await repo.putChunk(Buffer.from('em-ambos'))).id;
    const novo = (await repo.putChunk(Buffer.from('so-no-novo'))).id;
    await repo.writeSnapshot(
      's1',
      snapshot([
        { p: 'cloud/a', s: 1, m: 1, c: [velho] },
        { p: 'cloud/b', s: 1, m: 1, c: [comum] },
      ]),
    );
    await repo.writeSnapshot(
      's2',
      snapshot([
        { p: 'cloud/b', s: 1, m: 1, c: [comum] },
        { p: 'cloud/c', s: 1, m: 1, c: [novo] },
      ]),
    );
    const res = await repo.prune(1);
    expect(res).toEqual({ snapshots: 1, chunks: 1 });
    const left = dataBlocks().map((n) => n.slice(n.lastIndexOf('/') + 1));
    expect(left.sort()).toEqual([comum, novo].sort());
    expect(repo.hasChunk(velho)).toBe(false);
  });

  it('com keep maior do que os snapshots existentes não apaga snapshots', async () => {
    await repo.writeSnapshot('s1', snapshot([]));
    const res = await repo.prune(10);
    expect(res.snapshots).toBe(0);
    expect(await repo.listSnapshots()).toEqual(['s1']);
  });

  it('apaga blocos órfãos mesmo sem apagar snapshots', async () => {
    await repo.putChunk(Buffer.from('orfao'));
    await repo.writeSnapshot('s1', snapshot([]));
    expect((await repo.prune(5)).chunks).toBe(1);
    expect(dataBlocks()).toEqual([]);
  });
});

describe('backupFile / restoreFile', () => {
  let dir: string;
  let target: MemoryTarget;
  let repo: BackupRepo;
  beforeEach(async () => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-engine-'));
    target = new MemoryTarget();
    repo = (await BackupRepo.openOrCreate(target, PASSWORD, KDF)).repo;
    await repo.loadKnown();
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  async function roundTrip(content: Buffer) {
    const from = path.join(dir, 'origem.bin');
    fs.writeFileSync(from, content);
    let read = 0;
    let sent = 0;
    const ids = await backupFile(repo, from, (r, s) => {
      read += r;
      sent += s;
    });
    const to = path.join(dir, 'sub', 'destino.bin');
    await restoreFile(repo, { p: 'x', s: content.length, m: 1_700_000_000_000, c: ids }, to);
    return { ids, read, sent, restored: fs.readFileSync(to), to };
  }

  it('ficheiro vazio não tem blocos e restaura vazio', async () => {
    const r = await roundTrip(Buffer.alloc(0));
    expect(r.ids).toEqual([]);
    expect(r.restored.length).toBe(0);
  });

  it('ficheiro pequeno (< 4 MB) fica num bloco', async () => {
    const content = Buffer.from('ficheiro pequeno');
    const r = await roundTrip(content);
    expect(r.ids).toHaveLength(1);
    expect(r.restored.equals(content)).toBe(true);
    expect(r.read).toBe(content.length);
    expect(r.sent).toBe(content.length);
  });

  it('ficheiro com o tamanho máximo de um bloco (sem cortes no conteúdo) fica num só bloco', async () => {
    const content = Buffer.alloc(MAX_CHUNK, 3);
    const r = await roundTrip(content);
    expect(r.ids).toHaveLength(1);
    expect(r.restored.equals(content)).toBe(true);
  });

  it('ficheiro com o máximo + 1 byte fica em dois blocos', async () => {
    const content = Buffer.alloc(MAX_CHUNK + 1, 5);
    const r = await roundTrip(content);
    expect(r.ids).toHaveLength(2);
    expect(r.restored.equals(content)).toBe(true);
  });

  it('ficheiro grande com blocos repetidos guarda cada bloco igual uma vez e restaura bem', async () => {
    const a = Buffer.alloc(MAX_CHUNK, 1);
    const b = Buffer.alloc(MAX_CHUNK, 2);
    const content = Buffer.concat([a, b, a, a, Buffer.from('fim')]);
    const r = await roundTrip(content);
    expect(r.ids).toHaveLength(5);
    expect(r.ids[0]).toBe(r.ids[2]);
    expect(r.ids[0]).toBe(r.ids[3]);
    expect(new Set(r.ids).size).toBe(3);
    expect(target.puts.filter((n) => n.startsWith('data/'))).toHaveLength(3);
    expect(r.sent).toBe(MAX_CHUNK * 2 + 3);
    expect(r.read).toBe(content.length);
    expect(r.restored.equals(content)).toBe(true);
  });

  it('o 2.º envio do mesmo ficheiro não envia nada', async () => {
    const from = path.join(dir, 'f.bin');
    fs.writeFileSync(from, 'conteudo');
    await backupFile(repo, from, () => undefined);
    let sent = 0;
    await backupFile(repo, from, (_r, s) => (sent += s));
    expect(sent).toBe(0);
  });

  it('restoreFile repõe a data de modificação', async () => {
    const r = await roundTrip(Buffer.from('x'));
    expect(Math.floor(fs.statSync(r.to).mtimeMs)).toBe(1_700_000_000_000);
  });

  it('restoreFile não deixa ficheiros temporários', async () => {
    const r = await roundTrip(Buffer.from('x'));
    expect(fs.readdirSync(path.dirname(r.to))).toEqual(['destino.bin']);
  });

  it('backupFile de um ficheiro inexistente lança ENOENT', async () => {
    await expect(backupFile(repo, path.join(dir, 'nada'), () => undefined)).rejects.toMatchObject({
      code: 'ENOENT',
    });
  });

  it('restoreFile falha se faltar um bloco', async () => {
    await expect(
      restoreFile(repo, { p: 'x', s: 1, m: 1, c: ['e'.repeat(64)] }, path.join(dir, 'out')),
    ).rejects.toThrow('bloco em falta');
  });

  it('funciona com um FolderTarget a sério', async () => {
    const destDir = path.join(dir, 'repo');
    const real = (await BackupRepo.openOrCreate(new FolderTarget(destDir), PASSWORD, KDF)).repo;
    await real.loadKnown();
    const from = path.join(dir, 'f.txt');
    fs.writeFileSync(from, 'em disco');
    const ids = await backupFile(real, from, () => undefined);
    await restoreFile(real, { p: 'x', s: 8, m: 1, c: ids }, path.join(dir, 'volta.txt'));
    expect(fs.readFileSync(path.join(dir, 'volta.txt'), 'utf8')).toBe('em disco');
  });
});

describe('walk', () => {
  let root: string;
  beforeEach(() => {
    root = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-walk-'));
  });
  afterEach(() => fs.rmSync(root, { recursive: true, force: true }));

  it('lista ficheiros com caminhos relativos em "/"', async () => {
    fs.mkdirSync(path.join(root, 'a', 'b'), { recursive: true });
    fs.writeFileSync(path.join(root, 'a', 'b', 'f.txt'), '123');
    fs.writeFileSync(path.join(root, 'g.txt'), '1');
    const out = await walk(root, () => false);
    expect(out.map((f) => f.rel).sort()).toEqual(['a/b/f.txt', 'g.txt']);
    const f = out.find((x) => x.rel === 'a/b/f.txt')!;
    expect(f).toMatchObject({ dir: false, size: 3, full: path.join(root, 'a', 'b', 'f.txt') });
    expect(f.mtimeMs).toBeGreaterThan(0);
  });

  it('inclui pastas vazias (mas não a raiz)', async () => {
    fs.mkdirSync(path.join(root, 'vazia'));
    fs.mkdirSync(path.join(root, 'cheia'));
    fs.writeFileSync(path.join(root, 'cheia', 'x'), 'x');
    const out = await walk(root, () => false);
    expect(out.filter((f) => f.dir).map((f) => f.rel)).toEqual(['vazia']);
  });

  it('a raiz vazia devolve lista vazia', async () => {
    expect(await walk(root, () => false)).toEqual([]);
  });

  it('skip deixa de fora ficheiros e pastas inteiras', async () => {
    fs.mkdirSync(path.join(root, 'trash'));
    fs.writeFileSync(path.join(root, 'trash', 'lixo'), 'x');
    fs.writeFileSync(path.join(root, 'fica.txt'), 'x');
    fs.writeFileSync(path.join(root, 'sai.txt'), 'x');
    const out = await walk(root, (rel) => rel === 'trash' || rel === 'sai.txt');
    expect(out.map((f) => f.rel)).toEqual(['fica.txt']);
  });

  it('uma pasta inexistente devolve lista vazia', async () => {
    expect(await walk(path.join(root, 'nada'), () => false)).toEqual([]);
  });
});
