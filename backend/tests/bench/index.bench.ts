// Correr a partir de backend/: node tests/bench/index.bench.ts [resultado.json]
// Tempo dos índices (fotos e texto) com base de dados em ficheiro (commits reais no disco).
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { performance } from 'node:perf_hooks';

import { createTestApp, API } from '../helpers/test-app.ts';

const dbDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bench-db-'));
const ctx = await createTestApp({ databaseFile: path.join(dbDir, 'db.sqlite') });
const me = await ctx.createUser('ana', 'user');
const dir = ctx.container.layout.userDir(me.user.id);
fs.mkdirSync(dir, { recursive: true });
for (let f = 0; f < 20; f++) {
  const d = path.join(dir, `album ${f}`);
  fs.mkdirSync(d, { recursive: true });
  for (let i = 0; i < 100; i++) {
    fs.writeFileSync(path.join(d, `foto ${i}.jpg`), 'nao-e-jpeg');
    fs.writeFileSync(path.join(d, `nota ${i}.txt`), `texto numero ${i} da pasta ${f}`);
  }
}

async function timeScan(prefix: string): Promise<number> {
  const t = performance.now();
  await ctx.app.inject({
    method: 'POST',
    url: `${API}/${prefix}/scan?space=personal`,
    headers: me.auth,
  });
  for (;;) {
    const r = await ctx.app.inject({
      method: 'GET',
      url: `${API}/${prefix}/status?space=personal`,
      headers: me.auth,
    });
    const s = r.json();
    if (s.state === 'done' || s.state === 'failed') {
      if (s.state === 'failed') console.error(prefix, s);
      return +(performance.now() - t).toFixed(0);
    }
    await new Promise((r) => setTimeout(r, 5));
  }
}

const out = {
  'índice de fotos (2000 novas)': await timeScan('photos'),
  'índice de texto (2000 novos)': await timeScan('content'),
};
console.table(out);
if (process.argv[2]) fs.writeFileSync(process.argv[2], JSON.stringify(out, null, 2));
await ctx.close();
fs.rmSync(dbDir, { recursive: true, force: true });
