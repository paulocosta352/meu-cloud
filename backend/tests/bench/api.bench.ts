// Medição de performance do backend meu-cloud (app de teste com dados falsos).
// Correr a partir de backend/: node tests/bench/api.bench.ts [resultado.json]
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { performance } from 'node:perf_hooks';

import { createTestApp, API, DEFAULT_PASSWORD } from '../helpers/test-app.ts';

const ctx = await createTestApp();
const admin = await ctx.createUser('admin', 'admin');
const me = await ctx.createUser('ana', 'user');
for (let i = 0; i < 20; i++) await ctx.createUser('user' + i, 'user');

// Dados: 40 pastas x 125 ficheiros = 5000 ficheiros, mais uma pasta com 2000.
const dir = ctx.container.layout.userDir(me.user.id);
fs.mkdirSync(dir, { recursive: true });
for (let f = 0; f < 40; f++) {
  const d = path.join(dir, `pasta ${f}`, 'sub');
  fs.mkdirSync(d, { recursive: true });
  for (let i = 0; i < 125; i++)
    fs.writeFileSync(path.join(d, `documento ${i}.txt`), 'x'.repeat(100));
}
const big = path.join(dir, 'grande');
fs.mkdirSync(big);
for (let i = 0; i < 2000; i++) fs.writeFileSync(path.join(big, `foto ${i}.jpg`), 'y');

const h = me.auth;
const inj = (method: string, url: string, extra: { headers?: Record<string, string> } = {}) =>
  ctx.app.inject({ method, url: API + url, headers: { ...h, ...extra.headers } });

// 100 favoritos
for (let i = 0; i < 100; i++) {
  await inj('POST', `/favorites?space=personal&path=${encodeURIComponent(`grande/foto ${i}.jpg`)}`);
}

type Case = {
  name: string;
  run: () => Promise<{ body: string; headers: Record<string, unknown> }>;
};
const cases: Case[] = [
  {
    name: 'login',
    run: () =>
      ctx.app.inject({
        method: 'POST',
        url: API + '/auth/login',
        payload: { username: 'ana', password: DEFAULT_PASSWORD },
      }),
  },
  { name: 'auth/me', run: () => inj('GET', '/auth/me') },
  {
    name: 'storage (admin, 22 contas)',
    run: () => ctx.app.inject({ method: 'GET', url: API + '/storage', headers: admin.auth }),
  },
  { name: 'files raiz', run: () => inj('GET', '/files?space=personal&path=') },
  { name: 'files pasta 2000', run: () => inj('GET', '/files?space=personal&path=grande') },
  {
    name: 'files pasta 2000 (gzip, app)',
    run: () =>
      inj('GET', '/files?space=personal&path=grande', { headers: { 'accept-encoding': 'gzip' } }),
  },
  {
    name: 'files pasta 2000 (br, web)',
    run: () =>
      inj('GET', '/files?space=personal&path=grande', {
        headers: { 'accept-encoding': 'br, gzip' },
      }),
  },
  { name: 'recent (7000 fich.)', run: () => inj('GET', '/files/recent?space=personal') },
  {
    name: 'search "documento 1"',
    run: () => inj('GET', '/files/search?space=personal&path=&q=documento%201'),
  },
  { name: 'favorites (100)', run: () => inj('GET', '/favorites') },
  { name: 'trash', run: () => inj('GET', '/trash?space=personal') },
];

const N = Number(process.env.N ?? 15);
const out: Record<string, { ms: number; bytes: number; sent: number; enc: string }> = {};
for (const c of cases) {
  await c.run(); // aquecer
  const times: number[] = [];
  let last: { body: string; headers: Record<string, unknown>; rawPayload?: Buffer } | undefined;
  for (let i = 0; i < N; i++) {
    const t = performance.now();
    last = await c.run();
    times.push(performance.now() - t);
  }
  times.sort((a, b) => a - b);
  const raw = (last as { rawPayload: Buffer }).rawPayload;
  const enc = String(last!.headers['content-encoding'] ?? '-');
  const plain =
    enc === 'br' ? zlib.brotliDecompressSync(raw) : enc === 'gzip' ? zlib.gunzipSync(raw) : raw;
  out[c.name] = {
    ms: +times[Math.floor(N / 2)]!.toFixed(1),
    bytes: plain.length,
    sent: raw.length,
    enc,
  };
}

// Tamanho enviado com Accept-Encoding (para ver se há compressão)
for (const [name, url] of [
  ['files pasta 2000', '/files?space=personal&path=grande'],
  ['recent (7000 fich.)', '/files/recent?space=personal'],
] as const) {
  const r = await inj('GET', url, { headers: { 'accept-encoding': 'br, gzip' } });
  out[name + ' [br,gzip]'] = {
    ms: 0,
    bytes: out[name]!.bytes,
    sent: r.rawPayload.length,
    enc: String(r.headers['content-encoding'] ?? '-'),
  };
}

console.table(out);
if (process.argv[2]) fs.writeFileSync(process.argv[2], JSON.stringify(out, null, 2));
await ctx.close();
