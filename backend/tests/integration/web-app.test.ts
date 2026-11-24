import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext } from '../helpers/test-app.ts';

const INDEX = '<!doctype html><title>meu-cloud</title>';

describe('interface web servida pelo backend', () => {
  let webDir: string;
  let t: TestContext;

  beforeEach(async () => {
    webDir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-web-'));
    fs.writeFileSync(path.join(webDir, 'index.html'), INDEX);
    fs.writeFileSync(path.join(webDir, 'main.dart.js'), 'console.log(1);');
    t = await createTestApp({ webDir });
  });
  afterEach(async () => {
    await t.close();
    fs.rmSync(webDir, { recursive: true, force: true });
  });

  it('GET / devolve o index.html', async () => {
    const res = await t.app.inject({ url: '/' });
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toContain('text/html');
    expect(res.body).toBe(INDEX);
  });

  it('serve os assets com o tipo certo', async () => {
    const res = await t.app.inject({ url: '/main.dart.js' });
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toContain('javascript');
    expect(res.body).toBe('console.log(1);');
  });

  it('GET fora de /api desconhecido devolve index.html com Cache-Control no-cache', async () => {
    const res = await t.app.inject({ url: '/pastas/fotos?x=1' });
    expect(res.statusCode).toBe(200);
    expect(res.body).toBe(INDEX);
    expect(res.headers['cache-control']).toBe('no-cache');
  });

  it('/api/* inexistente continua a devolver ROUTE_NOT_FOUND em JSON', async () => {
    const res = await t.app.inject({ url: `${API}/nao-existe` });
    expect(res.statusCode).toBe(404);
    expect(res.json().error.code).toBe('ROUTE_NOT_FOUND');
  });

  it('POST fora de /api para rota inexistente -> ROUTE_NOT_FOUND', async () => {
    const res = await t.app.inject({ method: 'POST', url: '/qualquer' });
    expect(res.statusCode).toBe(404);
    expect(res.json().error.code).toBe('ROUTE_NOT_FOUND');
  });

  it('a API continua a funcionar com a web ativa', async () => {
    const ana = await t.createUser('ana');
    const res = await t.app.inject({ url: `${API}/files`, headers: ana.auth });
    expect(res.statusCode).toBe(200);
  });
});

describe('sem interface web compilada', () => {
  it('GET / -> ROUTE_NOT_FOUND em JSON (pasta inexistente)', async () => {
    const t = await createTestApp();
    try {
      const res = await t.app.inject({ url: '/' });
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('ROUTE_NOT_FOUND');
    } finally {
      await t.close();
    }
  });

  it('pasta existe mas sem index.html -> não serve o site', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-web-vazio-'));
    fs.writeFileSync(path.join(dir, 'main.dart.js'), 'x');
    const t = await createTestApp({ webDir: dir });
    try {
      const res = await t.app.inject({ url: '/main.dart.js' });
      expect(res.statusCode).toBe(404);
      expect(res.json().error.code).toBe('ROUTE_NOT_FOUND');
    } finally {
      await t.close();
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});
