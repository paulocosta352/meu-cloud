import fs from 'node:fs';
import path from 'node:path';
import sharp from 'sharp';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('miniaturas', () => {
  let t: TestContext;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
  });
  afterEach(() => t.close());

  const anaFile = (name: string) => path.join(t.container.layout.userDir(ana.user.id), name);
  const writeImage = async (name: string, width: number, height: number) => {
    fs.mkdirSync(path.dirname(anaFile(name)), { recursive: true });
    await sharp({
      create: { width, height, channels: 3, background: { r: 200, g: 50, b: 50 } },
    })
      .jpeg()
      .toFile(anaFile(name));
  };
  const thumb = (query: string) =>
    t.app.inject({ url: `${API}/files/thumbnail?${query}`, headers: ana.auth });
  const cacheFiles = () => {
    const dir = path.join(t.container.layout.systemDir, 'thumbnails');
    return fs.existsSync(dir)
      ? fs.readdirSync(dir, { recursive: true }).filter((f) => String(f).endsWith('.webp'))
      : [];
  };

  it('foto: devolve WebP reduzido, mantendo a proporção', async () => {
    await writeImage('foto.jpg', 2000, 1000);
    const res = await thumb('path=foto.jpg&size=256');
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toBe('image/webp');
    expect(res.headers['cache-control']).toContain('private');
    const meta = await sharp(res.rawPayload).metadata();
    expect(meta.format).toBe('webp');
    expect(meta.width).toBe(256);
    expect(meta.height).toBe(128);
  });

  it('não aumenta imagens mais pequenas do que o tamanho pedido', async () => {
    await writeImage('pequena.jpg', 50, 40);
    const meta = await sharp((await thumb('path=pequena.jpg&size=512')).rawPayload).metadata();
    expect(meta.width).toBe(50);
  });

  it('guarda em cache: o segundo pedido não gera outra vez', async () => {
    await writeImage('foto.jpg', 300, 300);
    await thumb('path=foto.jpg');
    expect(cacheFiles()).toHaveLength(1);
    const again = await thumb('path=foto.jpg');
    expect(again.statusCode).toBe(200);
    expect(cacheFiles()).toHaveLength(1);
  });

  it('tamanhos diferentes têm entradas diferentes na cache', async () => {
    await writeImage('foto.jpg', 600, 600);
    await thumb('path=foto.jpg&size=128');
    await thumb('path=foto.jpg&size=512');
    expect(cacheFiles()).toHaveLength(2);
  });

  it('ficheiro que não é imagem nem vídeo -> 415 PREVIEW_UNAVAILABLE', async () => {
    fs.mkdirSync(path.dirname(anaFile('a.txt')), { recursive: true });
    fs.writeFileSync(anaFile('a.txt'), 'texto');
    const res = await thumb('path=a.txt');
    expect(res.statusCode).toBe(415);
    expect(res.json().error.code).toBe('PREVIEW_UNAVAILABLE');
  });

  it('imagem danificada -> 415', async () => {
    fs.mkdirSync(path.dirname(anaFile('x.jpg')), { recursive: true });
    fs.writeFileSync(anaFile('x.jpg'), 'isto não é um jpeg');
    expect((await thumb('path=x.jpg')).statusCode).toBe(415);
  });

  it('vídeo sem ffmpeg configurado -> 415 (a app mostra o ícone)', async () => {
    fs.mkdirSync(path.dirname(anaFile('v.mp4')), { recursive: true });
    fs.writeFileSync(anaFile('v.mp4'), 'falso');
    expect((await thumb('path=v.mp4')).statusCode).toBe(415);
  });

  it('tamanho não permitido -> 400', async () => {
    await writeImage('foto.jpg', 10, 10);
    expect((await thumb('path=foto.jpg&size=300')).statusCode).toBe(400);
  });

  it('ficheiro inexistente -> 404; sem sessão -> 401', async () => {
    expect((await thumb('path=nada.jpg')).statusCode).toBe(404);
    const res = await t.app.inject({ url: `${API}/files/thumbnail?path=x.jpg` });
    expect(res.statusCode).toBe(401);
  });
});
