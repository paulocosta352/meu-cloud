import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
// @ts-expect-error -- untyped .mjs packaging script
import { buildManifest, platformOf } from '../../../packaging/release-manifest.mjs';

describe('release-manifest.mjs', () => {
  let dir: string;

  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rm-'));
  });

  afterEach(() => {
    fs.rmSync(dir, { recursive: true, force: true });
  });

  const put = (name: string, content: string) => fs.writeFileSync(path.join(dir, name), content);
  const sha = (s: string) => crypto.createHash('sha256').update(s).digest('hex');

  it.each([
    ['MeuCloud-Setup-1.2.0-x64.exe', 'windows-x64'],
    ['meu-cloud_1.2.0_amd64.deb', 'linux-deb-x64'],
    ['meu-cloud_1.2.0_arm64.deb', 'linux-deb-arm64'],
    ['meu-cloud-1.2.0-linux-amd64.tar.gz', 'linux-tar-x64'],
    ['MeuCloud-1.2.0-macos-arm64.pkg', 'macos-arm64'],
    ['MeuCloud-1.2.0-macos-x86_64.pkg', 'macos-x64'],
    ['latest.json', null],
    ['leia-me.txt', null],
  ])('platformOf(%s) = %s', (file, expected) => {
    expect(platformOf(file)).toBe(expected);
  });

  it('gera o manifesto com ficheiros, tamanhos, hashes e URLs certos', () => {
    put('meu-cloud_1.2.0_amd64.deb', 'deb-bytes');
    put('MeuCloud-Setup-1.2.0-x64.exe', 'exe');
    put('ignorado.txt', 'x');
    const now = new Date('2026-12-14T10:00:00Z');
    const m = buildManifest({
      dir,
      version: '1.2.0',
      baseUrl: 'https://x.test/v1.2.0',
      notes: 'notas',
      now,
    });
    expect(m).toEqual({
      schema: 1,
      version: '1.2.0',
      publishedAt: now.toISOString(),
      notes: 'notas',
      assets: {
        'linux-deb-x64': {
          file: 'meu-cloud_1.2.0_amd64.deb',
          url: 'https://x.test/v1.2.0/meu-cloud_1.2.0_amd64.deb',
          size: 9,
          sha256: sha('deb-bytes'),
        },
        'windows-x64': {
          file: 'MeuCloud-Setup-1.2.0-x64.exe',
          url: 'https://x.test/v1.2.0/MeuCloud-Setup-1.2.0-x64.exe',
          size: 3,
          sha256: sha('exe'),
        },
      },
    });
  });

  it('falha quando não há nenhum instalador na pasta', () => {
    put('leia-me.txt', 'x');
    expect(() => buildManifest({ dir, version: '1', baseUrl: 'u', notes: '' })).toThrow(
      /Nenhum instalador/,
    );
  });

  // Spawns Node in a separate process: with the whole suite in parallel it can exceed 5 s.
  it(
    'o script assina o latest.json de forma verificável com a chave pública',
    { timeout: 30_000 },
    async () => {
      const { execFileSync } = await import('node:child_process');
      put('meu-cloud_1.2.0_amd64.deb', 'deb-bytes');
      const { privateKey, publicKey } = crypto.generateKeyPairSync('ed25519');
      const script = path.resolve(__dirname, '../../../packaging/release-manifest.mjs');
      execFileSync(
        process.execPath,
        [script, '--dir', dir, '--version', 'v1.2.0', '--base-url', 'https://x.test/d/'],
        {
          env: {
            ...process.env,
            UPDATE_SIGNING_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
          },
          stdio: 'pipe',
        },
      );
      const json = fs.readFileSync(path.join(dir, 'latest.json'));
      const sig = fs.readFileSync(path.join(dir, 'latest.json.sig'), 'utf8').trim();
      expect(crypto.verify(null, json, publicKey, Buffer.from(sig, 'base64'))).toBe(true);
      const manifest = JSON.parse(json.toString());
      expect(manifest.version).toBe('1.2.0');
      expect(manifest.assets['linux-deb-x64'].url).toBe(
        'https://x.test/d/meu-cloud_1.2.0_amd64.deb',
      );
      // A single changed byte invalidates the signature.
      const tampered = Buffer.from(json.toString().replace('1.2.0', '9.9.9'));
      expect(crypto.verify(null, tampered, publicKey, Buffer.from(sig, 'base64'))).toBe(false);
    },
  );

  it('o script falha sem a variável UPDATE_SIGNING_KEY', async () => {
    const { execFileSync } = await import('node:child_process');
    put('meu-cloud_1.2.0_amd64.deb', 'x');
    const script = path.resolve(__dirname, '../../../packaging/release-manifest.mjs');
    const env = { ...process.env };
    delete env.UPDATE_SIGNING_KEY;
    expect(() =>
      execFileSync(process.execPath, [script, '--dir', dir, '--version', '1', '--base-url', 'u'], {
        env,
        stdio: 'pipe',
      }),
    ).toThrow();
  });
});
