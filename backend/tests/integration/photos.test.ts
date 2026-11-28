import fs from 'node:fs';
import path from 'node:path';
import sharp from 'sharp';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('fotos (rotas)', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  const get = (who: TestUser | null, url: string) =>
    t.app.inject({ method: 'GET', url: `${API}${url}`, headers: who ? who.auth : {} });
  const post = (who: TestUser | null, url: string) =>
    t.app.inject({ method: 'POST', url: `${API}${url}`, headers: who ? who.auth : {} });
  const paths = (res: { json(): { items: { path: string }[] } }) =>
    res.json().items.map((i) => i.path);

  const dirOf = (who: TestUser | 'shared') =>
    who === 'shared' ? t.container.layout.sharedDir : t.container.layout.userDir(who.user.id);

  const video = (who: TestUser | 'shared', rel: string, when: string) => {
    const full = path.join(dirOf(who), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, 'video');
    fs.utimesSync(full, new Date(when), new Date(when));
  };
  const photo = async (who: TestUser | 'shared', rel: string) => {
    const full = path.join(dirOf(who), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    await sharp({ create: { width: 8, height: 8, channels: 3, background: '#f00' } })
      .jpeg()
      .withExif({
        IFD0: { Make: 'X' },
        IFD2: { DateTimeOriginal: '2019:07:04 10:00:00' },
        IFD3: {
          GPSLatitudeRef: 'N',
          GPSLatitude: '38/1 43/1 0/1',
          GPSLongitudeRef: 'W',
          GPSLongitude: '9/1 8/1 0/1',
        },
      })
      .toFile(full);
  };

  const scan = async (who: TestUser, query = '') => {
    const started = await post(who, `/photos/scan${query}`);
    expect(started.statusCode).toBe(202);
    for (let i = 0; i < 500; i++) {
      const body = (await get(who, `/photos/status${query}`)).json();
      if (body.state === 'done' || body.state === 'failed') return body;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('o scan não terminou');
  };

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  it.each([
    ['GET', '/photos'],
    ['GET', '/photos/status'],
    ['GET', '/photos/months'],
    ['GET', '/photos/places'],
    ['POST', '/photos/scan'],
  ])('%s %s sem sessão dá 401', async (method, url) => {
    const res = await t.app.inject({ method: method as 'GET' | 'POST', url: `${API}${url}` });
    expect(res.statusCode).toBe(401);
  });

  it('o estado inicial é idle', async () => {
    const res = await get(ana, '/photos/status');
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ state: 'idle', indexed: 0 });
  });

  it('POST /photos/scan responde 202 e o estado chega a done', async () => {
    video(ana, 'v.mp4', '2020-05-05T10:00:00Z');
    const status = await scan(ana);
    expect(status.state).toBe('done');
    expect(status.indexed).toBe(1);
  });

  it('GET /photos devolve a cronologia com mimeType, data e local', async () => {
    await photo(ana, 'a.jpg');
    video(ana, 'v.mp4', '2020-05-05T10:00:00Z');
    await scan(ana);
    const res = await get(ana, '/photos');
    const body = res.json();
    expect(body.total).toBe(2);
    expect(paths(res)).toEqual(['v.mp4', 'a.jpg']);
    const a = body.items[1];
    expect(a).toMatchObject({ kind: 'image', mimeType: 'image/jpeg' });
    expect(a.takenAt.slice(0, 4)).toBe('2019');
    expect(a.lat).toBeCloseTo(38.717, 2);
    expect(a.lon).toBeCloseTo(-9.133, 2);
  });

  it('GET /photos filtra por ano e por ano e mês', async () => {
    video(ana, 'a.mp4', '2019-07-04T12:00:00Z');
    video(ana, 'b.mp4', '2019-08-04T12:00:00Z');
    video(ana, 'c.mp4', '2021-01-04T12:00:00Z');
    await scan(ana);
    expect((await get(ana, '/photos?year=2019')).json().total).toBe(2);
    expect(paths(await get(ana, '/photos?year=2019&month=8'))).toEqual(['b.mp4']);
  });

  it('GET /photos com month sem year ignora o mês e devolve tudo', async () => {
    video(ana, 'a.mp4', '2019-07-04T12:00:00Z');
    video(ana, 'c.mp4', '2021-01-04T12:00:00Z');
    await scan(ana);
    const res = await get(ana, '/photos?month=7');
    expect(res.statusCode).toBe(200);
    expect(res.json().total).toBe(2);
  });

  it('GET /photos pagina com limit e offset', async () => {
    for (let i = 1; i <= 3; i++) video(ana, `v${i}.mp4`, `2020-0${i}-01T12:00:00Z`);
    await scan(ana);
    const res = await get(ana, '/photos?limit=2&offset=2');
    expect(res.json().total).toBe(3);
    expect(paths(res)).toEqual(['v1.mp4']);
  });

  it.each([
    'limit=0',
    'limit=501',
    'limit=abc',
    'offset=-1',
    'month=0',
    'month=13',
    'year=1700',
    'space=outro',
  ])('GET /photos?%s dá 400', async (query) => {
    expect((await get(ana, `/photos?${query}`)).statusCode).toBe(400);
  });

  it('GET /photos ignora parâmetros desconhecidos (o Fastify remove-os)', async () => {
    expect((await get(ana, '/photos?extra=1')).statusCode).toBe(200);
  });

  it.each(['limit=1', 'limit=500'])('GET /photos?%s é aceite', async (query) => {
    expect((await get(ana, `/photos?${query}`)).statusCode).toBe(200);
  });

  it('GET /photos/months lista os meses, o mais recente primeiro', async () => {
    video(ana, 'a.mp4', '2019-07-04T12:00:00Z');
    video(ana, 'b.mp4', '2019-07-05T12:00:00Z');
    video(ana, 'c.mp4', '2021-01-04T12:00:00Z');
    await scan(ana);
    const body = (await get(ana, '/photos/months')).json();
    expect(body.months).toEqual([
      { year: 2021, month: 1, count: 1 },
      { year: 2019, month: 7, count: 2 },
    ]);
  });

  it('GET /photos/places devolve só as fotos com local', async () => {
    await photo(ana, 'com.jpg');
    video(ana, 'v.mp4', '2020-05-05T10:00:00Z');
    await scan(ana);
    const body = (await get(ana, '/photos/places')).json();
    expect(body.places.map((p: { path: string }) => p.path)).toEqual(['com.jpg']);
  });

  it('cada pessoa só vê as suas fotos', async () => {
    video(ana, 'ana.mp4', '2020-05-05T10:00:00Z');
    video(rui, 'rui.mp4', '2020-05-05T10:00:00Z');
    await scan(ana);
    await scan(rui);
    expect(paths(await get(ana, '/photos'))).toEqual(['ana.mp4']);
    expect(paths(await get(rui, '/photos'))).toEqual(['rui.mp4']);
    expect((await get(rui, '/photos/months')).json().months).toHaveLength(1);
  });

  it('o scan de uma pessoa não altera o estado da outra', async () => {
    video(ana, 'ana.mp4', '2020-05-05T10:00:00Z');
    await scan(ana);
    expect((await get(rui, '/photos/status')).json().state).toBe('idle');
  });

  it('?space=shared usa o espaço partilhado, igual para todos', async () => {
    video('shared', 'comum.mp4', '2020-05-05T10:00:00Z');
    video(ana, 'ana.mp4', '2020-05-05T10:00:00Z');
    await scan(ana, '?space=shared');
    expect(paths(await get(rui, '/photos?space=shared'))).toEqual(['comum.mp4']);
    expect((await get(ana, '/photos')).json().total).toBe(0);
  });
});
