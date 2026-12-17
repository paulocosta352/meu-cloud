import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import sharp from 'sharp';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { openDatabase, type Database } from '../../src/database/database.ts';
import { PhotosService, readExif } from '../../src/modules/photos/photos.service.ts';
import type { PhotosStatus } from '../../src/modules/photos/photos.service.ts';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';

/** Creates a JPEG with optional EXIF (date and/or Lisbon GPS). */
async function makeJpeg(file: string, opts: { date?: string; gps?: boolean; color?: string } = {}) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  let img = sharp({
    create: { width: 8, height: 8, channels: 3, background: opts.color ?? '#f00' },
  }).jpeg();
  if (opts.date || opts.gps) {
    img = img.withExif({
      IFD0: { Make: 'X' },
      ...(opts.date ? { IFD2: { DateTimeOriginal: opts.date } } : {}),
      ...(opts.gps
        ? {
            IFD3: {
              GPSLatitudeRef: 'N',
              GPSLatitude: '38/1 43/1 0/1',
              GPSLongitudeRef: 'W',
              GPSLongitude: '9/1 8/1 0/1',
            },
          }
        : {}),
    });
  }
  await img.toFile(file);
}

describe('readExif', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-exif-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('lê a data e o local de uma foto com EXIF', async () => {
    const f = path.join(dir, 'a.jpg');
    await makeJpeg(f, { date: '2019:07:04 10:00:00', gps: true });
    const exif = await readExif(f);
    expect(exif.takenAt).toBeInstanceOf(Date);
    expect(exif.takenAt!.getFullYear()).toBe(2019);
    expect(exif.takenAt!.getMonth()).toBe(6);
    expect(exif.lat).toBeCloseTo(38.717, 2);
    expect(exif.lon).toBeCloseTo(-9.133, 2);
  });

  it('lê só a data quando não há GPS', async () => {
    const f = path.join(dir, 'a.jpg');
    await makeJpeg(f, { date: '2019:07:04 10:00:00' });
    const exif = await readExif(f);
    expect(exif.takenAt).toBeInstanceOf(Date);
    expect(exif.lat).toBeUndefined();
    expect(exif.lon).toBeUndefined();
  });

  it('devolve vazio sem EXIF', async () => {
    const f = path.join(dir, 'a.jpg');
    await makeJpeg(f);
    expect(await readExif(f)).toEqual({});
  });

  it('devolve vazio com um ficheiro estragado', async () => {
    const f = path.join(dir, 'a.jpg');
    fs.writeFileSync(f, 'isto não é uma imagem');
    expect(await readExif(f)).toEqual({});
  });

  it('devolve vazio com um ficheiro inexistente', async () => {
    expect(await readExif(path.join(dir, 'nao-existe.jpg'))).toEqual({});
  });
});

describe('PhotosService', () => {
  let tmp: string;
  let layout: StorageLayout;
  let db: Database;
  let service: PhotosService;
  const ana: SpaceContext = { userId: 1, space: 'personal' };
  const rui: SpaceContext = { userId: 2, space: 'personal' };
  const shared: SpaceContext = { userId: 1, space: 'shared' };

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-photos-'));
    layout = new StorageLayout(path.join(tmp, 'storage'), true);
    layout.initialize();
    db = openDatabase(':memory:');
    service = new PhotosService(db, layout);
  });
  afterEach(() => {
    db.close();
    fs.rmSync(tmp, { recursive: true, force: true });
  });

  const root = (c: SpaceContext) => layout.spaceRoot(c.space, c.userId);
  const jpeg = async (c: SpaceContext, rel: string, opts = {}) =>
    makeJpeg(path.join(await root(c), rel), opts);
  const write = async (c: SpaceContext, rel: string, content: string | Buffer, mtime?: Date) => {
    const full = path.join(await root(c), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    if (mtime) fs.utimesSync(full, mtime, mtime);
    return full;
  };

  const finish = async (c: SpaceContext): Promise<PhotosStatus> => {
    await service.scan(c);
    for (let i = 0; i < 500; i++) {
      const s = service.status(c);
      if (s.state === 'done' || s.state === 'failed') return s;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('o scan não terminou');
  };
  const all = (c: SpaceContext) => service.timeline(c, { limit: 500, offset: 0 });

  describe('scan', () => {
    it('indexa imagens e vídeos e ignora o resto', async () => {
      await jpeg(ana, 'a.jpg', { date: '2019:07:04 10:00:00' });
      await write(ana, 'filme.mp4', 'video');
      await write(ana, 'notas.txt', 'texto');
      await write(ana, 'musica.mp3', 'x');
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.indexed).toBe(2);
      const { items } = all(ana);
      expect(items.map((i) => i.path).sort()).toEqual(['a.jpg', 'filme.mp4']);
      expect(items.find((i) => i.path === 'filme.mp4')!.kind).toBe('video');
    });

    it('percorre subpastas e usa caminhos com /', async () => {
      await jpeg(ana, 'viagens/2019/a.jpg');
      await finish(ana);
      expect(all(ana).items[0]!.path).toBe('viagens/2019/a.jpg');
    });

    it('ignora ficheiros .part e atalhos', async () => {
      await jpeg(ana, 'a.jpg');
      await write(ana, 'b.jpg.part', 'meio enviado');
      const target = await write(ana, 'alvo.txt', 'x');
      try {
        fs.symlinkSync(target, path.join(await root(ana), 'atalho.jpg'));
      } catch {
        // no symlink permission on this system: the rest of the test is still valid
      }
      await finish(ana);
      expect(all(ana).items.map((i) => i.path)).toEqual(['a.jpg']);
    });

    it('um vídeo usa a data do ficheiro', async () => {
      const when = new Date('2021-03-05T12:00:00Z');
      await write(ana, 'v.mp4', 'video', when);
      await finish(ana);
      expect(all(ana).items[0]!.takenAt).toBe(when.toISOString());
      expect(all(ana).items[0]!.lat).toBeNull();
    });

    it('uma foto sem EXIF usa a data do ficheiro', async () => {
      await jpeg(ana, 'a.jpg');
      const when = new Date('2020-01-02T03:04:05Z');
      fs.utimesSync(path.join(await root(ana), 'a.jpg'), when, when);
      await finish(ana);
      expect(all(ana).items[0]!.takenAt).toBe(when.toISOString());
    });

    it('uma foto com EXIF usa a data do EXIF e guarda o local', async () => {
      await jpeg(ana, 'a.jpg', { date: '2019:07:04 10:00:00', gps: true });
      await finish(ana);
      const item = all(ana).items[0]!;
      expect(item.takenAt.slice(0, 4)).toBe('2019');
      expect(item.lat).toBeCloseTo(38.717, 2);
      expect(item.lon).toBeCloseTo(-9.133, 2);
    });

    it('na segunda passagem só relê o que mudou', async () => {
      await jpeg(ana, 'a.jpg', { date: '2019:07:04 10:00:00' });
      await jpeg(ana, 'b.jpg', { date: '2018:01:01 10:00:00' });
      await finish(ana);
      const query = 'SELECT path, taken_at FROM photo_index ORDER BY path';
      const before = db.prepare(query).all();
      // Changes the EXIF date without changing file size or mtime: if it re-read, the date would change.
      const full = path.join(await root(ana), 'a.jpg');
      const stat = fs.statSync(full);
      const bytes = fs.readFileSync(full);
      const idx = bytes.indexOf(Buffer.from('2019:07:04'));
      expect(idx).toBeGreaterThan(0);
      bytes.write('2000:01:01', idx);
      fs.writeFileSync(full, bytes);
      fs.utimesSync(full, stat.atime, stat.mtime);
      await finish(ana);
      expect(db.prepare(query).all()).toEqual(before);
    });

    it('volta a ler uma foto cujo conteúdo mudou', async () => {
      await jpeg(ana, 'a.jpg', { date: '2019:07:04 10:00:00' });
      await finish(ana);
      await jpeg(ana, 'a.jpg', { date: '2015:02:03 10:00:00', gps: true });
      await finish(ana);
      const item = all(ana).items[0]!;
      expect(item.takenAt.slice(0, 4)).toBe('2015');
      expect(item.lat).not.toBeNull();
    });

    it('volta a ler quando só a data de modificação muda', async () => {
      await write(ana, 'v.mp4', 'video', new Date('2020-01-01T00:00:00Z'));
      await finish(ana);
      await write(ana, 'v.mp4', 'video', new Date('2022-02-02T00:00:00Z'));
      await finish(ana);
      expect(all(ana).items[0]!.takenAt).toBe('2022-02-02T00:00:00.000Z');
    });

    it('o que desapareceu sai do índice', async () => {
      await jpeg(ana, 'a.jpg');
      await jpeg(ana, 'b.jpg');
      await finish(ana);
      fs.rmSync(path.join(await root(ana), 'a.jpg'));
      const s = await finish(ana);
      expect(s.indexed).toBe(1);
      expect(all(ana).items.map((i) => i.path)).toEqual(['b.jpg']);
    });

    it('uma foto que mudou de nome aparece com o nome novo', async () => {
      await jpeg(ana, 'a.jpg');
      await finish(ana);
      const dir = await root(ana);
      fs.renameSync(path.join(dir, 'a.jpg'), path.join(dir, 'nova.jpg'));
      await finish(ana);
      expect(all(ana).items.map((i) => i.path)).toEqual(['nova.jpg']);
    });

    it('a pasta vazia dá um índice vazio e estado done', async () => {
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.indexed).toBe(0);
      expect(s.finishedAt).not.toBeNull();
    });

    it('com um scan a correr devolve o mesmo estado', async () => {
      await jpeg(ana, 'a.jpg');
      const first = await service.scan(ana);
      const second = await service.scan(ana);
      expect(first.state).toBe('scanning');
      expect(second).toBe(first);
      await finish(ana);
    });
  });

  describe('espaços', () => {
    it('o espaço de cada pessoa é separado', async () => {
      await jpeg(ana, 'ana.jpg');
      await jpeg(rui, 'rui.jpg');
      await finish(ana);
      await finish(rui);
      expect(all(ana).items.map((i) => i.path)).toEqual(['ana.jpg']);
      expect(all(rui).items.map((i) => i.path)).toEqual(['rui.jpg']);
    });

    it('o espaço partilhado é separado do pessoal e igual para todos', async () => {
      await jpeg(ana, 'pessoal.jpg');
      await jpeg(shared, 'comum.jpg');
      await finish(ana);
      await finish(shared);
      expect(all(ana).items.map((i) => i.path)).toEqual(['pessoal.jpg']);
      expect(all(shared).items.map((i) => i.path)).toEqual(['comum.jpg']);
      expect(all({ userId: 2, space: 'shared' }).items.map((i) => i.path)).toEqual(['comum.jpg']);
    });

    it('o estado de cada espaço é independente', async () => {
      await jpeg(ana, 'a.jpg');
      await finish(ana);
      expect(service.status(ana).state).toBe('done');
      expect(service.status(rui).state).toBe('idle');
    });
  });

  describe('status', () => {
    it('sem scan é idle e mostra quantas fotos já estão indexadas', async () => {
      await jpeg(ana, 'a.jpg');
      await finish(ana);
      const fresh = new PhotosService(db, layout);
      const s = fresh.status(ana);
      expect(s.state).toBe('idle');
      expect(s.indexed).toBe(1);
      expect(s.finishedAt).toBeNull();
    });

    it('sem nada indexado é idle com 0', () => {
      expect(service.status(ana)).toMatchObject({ state: 'idle', indexed: 0, scannedFiles: 0 });
    });

    it('durante o scan é scanning e no fim done com o total', async () => {
      await jpeg(ana, 'a.jpg');
      await jpeg(ana, 'b.jpg');
      const started = await service.scan(ana);
      expect(started.state).toBe('scanning');
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.scannedFiles).toBe(2);
      expect(s.indexed).toBe(2);
    });
  });

  describe('months', () => {
    it('agrupa por ano e mês, do mais recente para o mais antigo', async () => {
      await write(ana, 'a.mp4', 'x', new Date('2019-07-04T12:00:00Z'));
      await write(ana, 'b.mp4', 'x', new Date('2019-07-20T12:00:00Z'));
      await write(ana, 'c.mp4', 'x', new Date('2021-01-10T12:00:00Z'));
      await write(ana, 'd.mp4', 'x', new Date('2019-12-10T12:00:00Z'));
      await finish(ana);
      expect(service.months(ana)).toEqual([
        { year: 2021, month: 1, count: 1 },
        { year: 2019, month: 12, count: 1 },
        { year: 2019, month: 7, count: 2 },
      ]);
    });

    it('sem fotos devolve lista vazia', () => {
      expect(service.months(ana)).toEqual([]);
    });
  });

  describe('timeline', () => {
    beforeEach(async () => {
      await write(ana, 'a.mp4', 'x', new Date('2019-07-04T12:00:00Z'));
      await write(ana, 'b.mp4', 'x', new Date('2019-07-20T12:00:00Z'));
      await write(ana, 'c.mp4', 'x', new Date('2021-01-10T12:00:00Z'));
      await write(ana, 'd.mp4', 'x', new Date('2019-12-10T12:00:00Z'));
      await finish(ana);
    });
    const names = (r: { items: { path: string }[] }) => r.items.map((i) => i.path);

    it('ordena da mais recente para a mais antiga', () => {
      expect(names(all(ana))).toEqual(['c.mp4', 'd.mp4', 'b.mp4', 'a.mp4']);
    });

    it('filtra por ano', () => {
      const r = service.timeline(ana, { year: 2019, limit: 50, offset: 0 });
      expect(names(r)).toEqual(['d.mp4', 'b.mp4', 'a.mp4']);
      expect(r.total).toBe(3);
    });

    it('filtra por ano e mês', () => {
      const r = service.timeline(ana, { year: 2019, month: 7, limit: 50, offset: 0 });
      expect(names(r)).toEqual(['b.mp4', 'a.mp4']);
      expect(r.total).toBe(2);
    });

    it('um mês sem fotos dá lista vazia e total 0', () => {
      const r = service.timeline(ana, { year: 2019, month: 8, limit: 50, offset: 0 });
      expect(r).toEqual({ items: [], total: 0 });
    });

    it('pagina com limit e offset e mantém o total', () => {
      const p1 = service.timeline(ana, { limit: 2, offset: 0 });
      const p2 = service.timeline(ana, { limit: 2, offset: 2 });
      expect(names(p1)).toEqual(['c.mp4', 'd.mp4']);
      expect(names(p2)).toEqual(['b.mp4', 'a.mp4']);
      expect(p1.total).toBe(4);
      expect(p2.total).toBe(4);
    });

    it('um offset para lá do fim dá lista vazia com o total certo', () => {
      const r = service.timeline(ana, { limit: 2, offset: 10 });
      expect(r.items).toEqual([]);
      expect(r.total).toBe(4);
    });

    it('cada item traz o mimeType', () => {
      expect(all(ana).items[0]!.mimeType).toBe('video/mp4');
    });
  });

  describe('places', () => {
    it('devolve só as fotos com local', async () => {
      await jpeg(ana, 'com.jpg', { date: '2019:07:04 10:00:00', gps: true });
      await jpeg(ana, 'sem.jpg', { date: '2019:07:05 10:00:00' });
      await write(ana, 'v.mp4', 'x');
      await finish(ana);
      const places = service.places(ana);
      expect(places.map((p) => p.path)).toEqual(['com.jpg']);
      expect(places[0]!.mimeType).toBe('image/jpeg');
    });

    it('respeita o limite e não mistura pessoas', async () => {
      await jpeg(ana, 'a.jpg', { gps: true });
      await jpeg(ana, 'b.jpg', { gps: true });
      await jpeg(rui, 'r.jpg', { gps: true });
      await finish(ana);
      await finish(rui);
      expect(service.places(ana, 1)).toHaveLength(1);
      expect(service.places(ana)).toHaveLength(2);
      expect(service.places(rui).map((p) => p.path)).toEqual(['r.jpg']);
    });
  });
});
