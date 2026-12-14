import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SettingsFile } from '../../src/config/settings-file.ts';
import {
  compareVersions,
  launchInstaller,
  platformKey,
  UpdatesService,
  type InstallKind,
  type UpdateManifest,
} from '../../src/modules/updates/updates.service.ts';

// SEGURANÇA: o fetch e o instalador são sempre falsos. Nada de rede nem de processos reais.

const keys = crypto.generateKeyPairSync('ed25519');
const PUBLIC = keys.publicKey.export({ type: 'spki', format: 'der' }).toString('base64');
const OTHER = crypto.generateKeyPairSync('ed25519');

const INSTALLER = Buffer.from('conteudo-do-instalador');
const URL_MANIFEST = 'https://exemplo.test/latest.json';
const URL_ASSET = 'https://exemplo.test/instalador.deb';

function manifestWith(over: Partial<UpdateManifest['assets'][string]> = {}, version = '2.0.0') {
  const manifest: UpdateManifest = {
    schema: 1,
    version,
    publishedAt: '2026-12-01T00:00:00.000Z',
    notes: 'novidades',
    assets: {
      'linux-deb-x64': {
        file: 'meu-cloud_2.0.0_amd64.deb',
        url: URL_ASSET,
        size: INSTALLER.length,
        sha256: crypto.createHash('sha256').update(INSTALLER).digest('hex'),
        ...over,
      },
    },
  };
  return manifest;
}

function sign(json: Buffer, key = keys.privateKey) {
  return crypto.sign(null, json, key).toString('base64');
}

function response(body: Buffer | string, ok = true) {
  const bytes = Buffer.from(body);
  return {
    ok,
    arrayBuffer: async () => bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length),
  } as Response;
}

describe('compareVersions', () => {
  it('compara números e não texto (1.10.0 > 1.9.0)', () => {
    expect(compareVersions('1.10.0', '1.9.0')).toBe(1);
    expect(compareVersions('1.9.0', '1.10.0')).toBe(-1);
  });

  it('devolve 0 para versões iguais, ignorando o prefixo v', () => {
    expect(compareVersions('v1.2.3', '1.2.3')).toBe(0);
  });

  it('trata uma pré-versão como mais antiga que a final', () => {
    expect(compareVersions('1.0.0-beta', '1.0.0')).toBe(-1);
    expect(compareVersions('1.0.0', '1.0.0-beta')).toBe(1);
  });

  it('completa versões curtas com zeros', () => {
    expect(compareVersions('1.2', '1.2.0')).toBe(0);
  });
});

describe('platformKey', () => {
  it.each([
    ['windows', 'x64', 'windows-x64'],
    ['windows', 'arm64', null],
    ['deb', 'x64', 'linux-deb-x64'],
    ['deb', 'arm64', 'linux-deb-arm64'],
    ['macos', 'arm64', 'macos-arm64'],
    ['manual', 'x64', null],
    ['deb', 'ia32', null],
  ] as [InstallKind, string, string | null][])('%s/%s -> %s', (kind, arch, expected) => {
    expect(platformKey(kind, arch)).toBe(expected);
  });
});

describe('launchInstaller', () => {
  it('recusa instalações manuais sem executar nada', async () => {
    await expect(launchInstaller('manual', '/tmp/x')).rejects.toMatchObject({
      code: 'UPDATE_NOT_SUPPORTED',
    });
  });
});

describe('UpdatesService', () => {
  let dir: string;
  let settings: SettingsFile;
  let now: Date;
  let files: Map<string, Buffer | string>;
  let fetched: string[];
  let launched: { kind: InstallKind; file: string }[];

  const fakeFetch = (async (url: string) => {
    fetched.push(url);
    const body = files.get(url);
    return body === undefined ? response('', false) : response(body);
  }) as unknown as typeof fetch;

  function publish(manifest: UpdateManifest, signer = keys.privateKey) {
    const json = Buffer.from(JSON.stringify(manifest));
    files.set(URL_MANIFEST, json);
    files.set(`${URL_MANIFEST}.sig`, sign(json, signer) + '\n');
    files.set(URL_ASSET, INSTALLER);
  }

  function make({
    launch,
    ...over
  }: { currentVersion?: string; launch?: () => Promise<void> } = {}) {
    return new UpdatesService({
      settings,
      downloadDir: path.join(dir, 'updates'),
      manifestUrl: URL_MANIFEST,
      publicKey: PUBLIC,
      currentVersion: '1.0.0',
      installKind: 'deb',
      arch: 'x64',
      fetch: fakeFetch,
      launch: async (kind, file) => {
        launched.push({ kind, file });
        await launch?.();
      },
      now: () => now,
      ...over,
    });
  }

  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'upd-'));
    settings = new SettingsFile(path.join(dir, 'config'));
    now = new Date(2026, 11, 14, 12, 0, 0);
    files = new Map();
    fetched = [];
    launched = [];
  });

  afterEach(() => {
    fs.rmSync(dir, { recursive: true, force: true });
  });

  describe('check', () => {
    it('aceita um manifesto bem assinado e indica que há atualização', async () => {
      publish(manifestWith());
      const status = await make().check();
      expect(status).toMatchObject({
        updateAvailable: true,
        canInstall: true,
        state: 'idle',
        error: null,
        latest: { version: '2.0.0', notes: 'novidades' },
        checkedAt: now.toISOString(),
      });
    });

    it('indica que não há atualização quando a versão é a mesma', async () => {
      publish(manifestWith({}, '1.0.0'));
      expect((await make().check()).updateAvailable).toBe(false);
    });

    it('indica que não há atualização quando a versão publicada é mais antiga', async () => {
      publish(manifestWith({}, '0.9.0'));
      expect((await make().check()).updateAvailable).toBe(false);
    });

    it('rejeita um manifesto assinado com outra chave', async () => {
      publish(manifestWith(), OTHER.privateKey);
      const svc = make();
      await expect(svc.check()).rejects.toMatchObject({ code: 'UPDATE_BAD_SIGNATURE' });
      expect(svc.status()).toMatchObject({
        state: 'failed',
        error: 'UPDATE_BAD_SIGNATURE',
        latest: null,
      });
    });

    it('rejeita um manifesto alterado depois de assinado', async () => {
      publish(manifestWith());
      const json = files.get(URL_MANIFEST) as Buffer;
      files.set(URL_MANIFEST, Buffer.from(json.toString().replace('2.0.0', '9.9.9')));
      await expect(make().check()).rejects.toMatchObject({ code: 'UPDATE_BAD_SIGNATURE' });
    });

    it('rejeita um manifesto com schema desconhecido, mesmo bem assinado', async () => {
      publish({ ...manifestWith(), schema: 2 });
      await expect(make().check()).rejects.toMatchObject({ code: 'UPDATE_BAD_SIGNATURE' });
    });

    it('devolve UPDATE_CHECK_FAILED quando o download falha', async () => {
      const svc = make(); // sem ficheiros publicados: o fetch falso responde 404
      await expect(svc.check()).rejects.toMatchObject({ code: 'UPDATE_CHECK_FAILED' });
      expect(svc.status().state).toBe('failed');
    });

    it('devolve UPDATE_CHECK_FAILED quando o fetch lança uma exceção', async () => {
      const boom = new UpdatesService({
        settings,
        downloadDir: dir,
        publicKey: PUBLIC,
        fetch: (async () => {
          throw new Error('sem rede');
        }) as unknown as typeof fetch,
      });
      await expect(boom.check()).rejects.toMatchObject({ code: 'UPDATE_CHECK_FAILED' });
      expect(boom.status().state).toBe('failed');
    });

    it('sem instalador para esta plataforma não deixa instalar', async () => {
      publish(manifestWith());
      const svc = new UpdatesService({
        settings,
        downloadDir: dir,
        manifestUrl: URL_MANIFEST,
        publicKey: PUBLIC,
        currentVersion: '1.0.0',
        installKind: 'manual',
        fetch: fakeFetch,
      });
      expect((await svc.check()).canInstall).toBe(false);
      await expect(svc.install()).rejects.toMatchObject({ code: 'UPDATE_NOT_SUPPORTED' });
    });
  });

  describe('install', () => {
    it('descarrega, grava o instalador na pasta e lança-o', async () => {
      publish(manifestWith());
      const svc = make();
      const status = await svc.install();
      expect(launched).toHaveLength(1);
      expect(launched[0]!.kind).toBe('deb');
      expect(launched[0]!.file).toBe(path.join(dir, 'updates', 'meu-cloud_2.0.0_amd64.deb'));
      expect(fs.readFileSync(launched[0]!.file)).toEqual(INSTALLER);
      expect(status.state).toBe('installing');
    });

    it('rejeita um instalador com SHA-256 diferente e não o lança', async () => {
      publish(manifestWith({ sha256: 'a'.repeat(64) }));
      const svc = make();
      await expect(svc.install()).rejects.toMatchObject({ code: 'UPDATE_BAD_SIGNATURE' });
      expect(launched).toHaveLength(0);
      expect(fs.existsSync(path.join(dir, 'updates'))).toBe(false);
      expect(svc.status().state).toBe('failed');
    });

    it('rejeita um instalador com tamanho diferente do manifesto', async () => {
      publish(manifestWith({ size: INSTALLER.length + 1 }));
      await expect(make().install()).rejects.toMatchObject({ code: 'UPDATE_BAD_SIGNATURE' });
      expect(launched).toHaveLength(0);
    });

    it('nunca escreve fora da pasta de descarga com nomes com ../', async () => {
      publish(manifestWith({ file: '../../fora.deb' }));
      await make().install();
      expect(launched[0]!.file).toBe(path.join(dir, 'updates', 'fora.deb'));
      expect(fs.existsSync(path.join(dir, 'fora.deb'))).toBe(false);
    });

    it('nunca escreve fora da pasta de descarga com separadores no nome', async () => {
      publish(manifestWith({ file: 'sub/pasta/x.deb' }));
      await make().install();
      expect(path.dirname(launched[0]!.file)).toBe(path.join(dir, 'updates'));
    });

    it('responde UPDATE_NONE quando já está atualizado', async () => {
      publish(manifestWith({}, '1.0.0'));
      await expect(make().install()).rejects.toMatchObject({ code: 'UPDATE_NONE' });
      expect(launched).toHaveLength(0);
    });

    it('procura a versão por si quando ainda não foi verificada', async () => {
      publish(manifestWith());
      await make().install();
      expect(fetched).toContain(URL_MANIFEST);
    });

    it('converte falhas do instalador em UPDATE_INSTALL_FAILED', async () => {
      publish(manifestWith());
      const svc = make({
        launch: async () => {
          throw new Error('dpkg falhou');
        },
      });
      await expect(svc.install()).rejects.toMatchObject({ code: 'UPDATE_INSTALL_FAILED' });
      expect(svc.status().state).toBe('failed');
    });

    it('recusa uma segunda instalação enquanto a primeira decorre', async () => {
      publish(manifestWith());
      let release!: () => void;
      const svc = make({ launch: () => new Promise<void>((r) => (release = r)) });
      const first = svc.install();
      await vi.waitFor(() => expect(launched).toHaveLength(1));
      await expect(svc.install()).rejects.toMatchObject({ code: 'UPDATE_IN_PROGRESS' });
      release();
      await first;
    });
  });

  describe('setAuto', () => {
    it('guarda a opção e reflete-a no estado', () => {
      const svc = make();
      expect(svc.status().auto).toBe(false);
      expect(svc.setAuto(true).auto).toBe(true);
      expect(make().settings.auto).toBe(true);
    });
  });

  describe('tick (verificação diária e instalação às 04:00)', () => {
    it('procura versões na primeira chamada', async () => {
      publish(manifestWith());
      await make().tick();
      expect(fetched).toContain(URL_MANIFEST);
    });

    it('não volta a procurar na hora seguinte', async () => {
      publish(manifestWith());
      const svc = make();
      await svc.tick();
      const count = fetched.length;
      now = new Date(now.getTime() + 3_600_000);
      await svc.tick();
      expect(fetched).toHaveLength(count);
    });

    it('volta a procurar passadas ~23 horas', async () => {
      publish(manifestWith());
      const svc = make();
      await svc.tick();
      const count = fetched.length;
      now = new Date(now.getTime() + 23 * 3_600_000);
      await svc.tick();
      expect(fetched.length).toBeGreaterThan(count);
    });

    it('com auto ligado instala às 04:00', async () => {
      publish(manifestWith());
      now = new Date(2026, 11, 14, 4, 5, 0);
      const svc = make();
      svc.setAuto(true);
      await svc.tick();
      expect(launched).toHaveLength(1);
    });

    it('com auto ligado não instala fora das 04:00', async () => {
      publish(manifestWith());
      for (const hour of [3, 5, 12]) {
        now = new Date(2026, 11, 14, hour, 5, 0);
        const svc = make();
        svc.setAuto(true);
        await svc.tick();
      }
      expect(launched).toHaveLength(0);
    });

    it('com auto desligado não instala às 04:00', async () => {
      publish(manifestWith());
      now = new Date(2026, 11, 14, 4, 5, 0);
      await make().tick();
      expect(launched).toHaveLength(0);
    });

    it('às 04:00 não instala se não houver versão nova', async () => {
      publish(manifestWith({}, '1.0.0'));
      now = new Date(2026, 11, 14, 4, 5, 0);
      const svc = make();
      svc.setAuto(true);
      await svc.tick();
      expect(launched).toHaveLength(0);
    });

    it('nunca lança erros (falha de rede fica no estado)', async () => {
      const svc = make();
      await expect(svc.tick()).resolves.toBeUndefined();
      expect(svc.status().state).toBe('failed');
    });
  });
});
