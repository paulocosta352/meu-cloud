import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import {
  certInfo,
  readCert,
  Tailscale,
  type Runner,
} from '../../src/modules/access/access.certs.ts';
import { makeCert, type PemPair } from '../helpers/certs.ts';

let pair: PemPair;
beforeAll(() => {
  pair = makeCert(['srv.test.ts.net', 'outro.test.ts.net'], 30);
});

describe('certInfo', () => {
  it('lê os nomes (SANs) e a data de validade de um certificado válido', () => {
    const info = certInfo(pair.cert);
    expect(info?.names).toEqual(['srv.test.ts.net', 'outro.test.ts.net']);
    const days = (Date.parse(info!.validTo) - Date.now()) / 86_400_000;
    expect(days).toBeGreaterThan(29);
    expect(days).toBeLessThan(31);
  });

  it('devolve null para texto que não é um certificado', () => {
    expect(certInfo('isto não é um PEM')).toBeNull();
    expect(certInfo('')).toBeNull();
  });
});

describe('readCert', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-readcert-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('lê o certificado e a chave dos ficheiros', () => {
    const files = { cert: path.join(dir, 'c.pem'), key: path.join(dir, 'k.pem') };
    fs.writeFileSync(files.cert, pair.cert);
    fs.writeFileSync(files.key, pair.key);
    expect(readCert(files)).toEqual(pair);
  });

  it('devolve null quando os ficheiros não existem', () => {
    expect(readCert({ cert: path.join(dir, 'x'), key: path.join(dir, 'y') })).toBeNull();
  });

  it('devolve null quando só falta a chave', () => {
    const files = { cert: path.join(dir, 'c.pem'), key: path.join(dir, 'k.pem') };
    fs.writeFileSync(files.cert, pair.cert);
    expect(readCert(files)).toBeNull();
  });
});

function enoent(): Error {
  return Object.assign(new Error('spawn tailscale ENOENT'), { code: 'ENOENT' });
}

const status = (over: Record<string, unknown> = {}) =>
  JSON.stringify({
    BackendState: 'Running',
    Self: { DNSName: 'srv.test.ts.net.' },
    CertDomains: ['srv.test.ts.net'],
    ...over,
  });

function runnerWith(stdout: string, calls: Array<[string, string[]]> = []): Runner {
  return async (cmd, args) => {
    calls.push([cmd, args]);
    return { stdout, stderr: '' };
  };
}

describe('Tailscale.state', () => {
  it('lê o estado quando está ligada e com HTTPS, sem o ponto final do nome', async () => {
    const calls: Array<[string, string[]]> = [];
    const ts = new Tailscale(runnerWith(status(), calls), 'linux');
    expect(await ts.state()).toEqual({
      installed: true,
      backendState: 'Running',
      hostname: 'srv.test.ts.net',
      httpsEnabled: true,
    });
    expect(calls).toEqual([['tailscale', ['status', '--json']]]);
  });

  it('indica que está desligada quando o estado não é Running', async () => {
    const ts = new Tailscale(runnerWith(status({ BackendState: 'Stopped' })), 'linux');
    const s = await ts.state();
    expect(s.installed).toBe(true);
    expect(s.backendState).toBe('Stopped');
  });

  it('indica HTTPS desligado quando CertDomains está vazio', async () => {
    const ts = new Tailscale(runnerWith(status({ CertDomains: [] })), 'linux');
    expect((await ts.state()).httpsEnabled).toBe(false);
  });

  it('indica HTTPS desligado quando CertDomains é null', async () => {
    const ts = new Tailscale(runnerWith(status({ CertDomains: null })), 'linux');
    expect((await ts.state()).httpsEnabled).toBe(false);
  });

  it('não tem nome de máquina quando a resposta não traz Self', async () => {
    const ts = new Tailscale(runnerWith('{"BackendState":"Running"}'), 'linux');
    expect((await ts.state()).hostname).toBeNull();
  });

  it('indica que não está instalada quando o programa não existe (ENOENT)', async () => {
    const ts = new Tailscale(async () => Promise.reject(enoent()), 'linux');
    expect(await ts.state()).toEqual({
      installed: false,
      backendState: null,
      hostname: null,
      httpsEnabled: false,
    });
  });

  it('continua instalada quando o comando falha por outro motivo', async () => {
    const ts = new Tailscale(async () => Promise.reject(new Error('daemon parado')), 'linux');
    const s = await ts.state();
    expect(s.installed).toBe(true);
    expect(s.backendState).toBeNull();
  });

  it('continua instalada quando a resposta não é JSON', async () => {
    const ts = new Tailscale(runnerWith('lixo'), 'linux');
    expect((await ts.state()).installed).toBe(true);
  });

  it('no Windows tenta o 2.º caminho quando o 1.º dá ENOENT', async () => {
    const calls: string[] = [];
    const ts = new Tailscale(async (cmd) => {
      calls.push(cmd);
      if (cmd === 'tailscale') throw enoent();
      return { stdout: status(), stderr: '' };
    }, 'win32');
    const s = await ts.state();
    expect(s.installed).toBe(true);
    expect(calls).toEqual(['tailscale', 'C:\\Program Files\\Tailscale\\tailscale.exe']);
  });

  it('no Windows dá não instalada quando nenhum dos caminhos existe', async () => {
    const calls: string[] = [];
    const ts = new Tailscale(async (cmd) => {
      calls.push(cmd);
      throw enoent();
    }, 'win32');
    expect((await ts.state()).installed).toBe(false);
    expect(calls).toHaveLength(2);
  });

  it('no Linux só tenta um caminho', async () => {
    const calls: string[] = [];
    const ts = new Tailscale(async (cmd) => {
      calls.push(cmd);
      throw enoent();
    }, 'linux');
    await ts.state();
    expect(calls).toEqual(['tailscale']);
  });

  it('no macOS tenta também o caminho da aplicação', async () => {
    const calls: string[] = [];
    const ts = new Tailscale(async (cmd) => {
      calls.push(cmd);
      throw enoent();
    }, 'darwin');
    await ts.state();
    expect(calls).toEqual(['tailscale', '/Applications/Tailscale.app/Contents/MacOS/Tailscale']);
  });

  it('não tenta o 2.º caminho quando o erro não é ENOENT', async () => {
    const calls: string[] = [];
    const ts = new Tailscale(async (cmd) => {
      calls.push(cmd);
      throw new Error('falhou');
    }, 'win32');
    await ts.state();
    expect(calls).toEqual(['tailscale']);
  });
});

describe('Tailscale.issue', () => {
  it('passa ao comando os ficheiros e o nome da máquina', async () => {
    const calls: Array<[string, string[]]> = [];
    const ts = new Tailscale(runnerWith('', calls), 'linux');
    await ts.issue('srv.test.ts.net', { cert: '/x/cert.pem', key: '/x/key.pem' });
    expect(calls).toEqual([
      [
        'tailscale',
        ['cert', '--cert-file', '/x/cert.pem', '--key-file', '/x/key.pem', 'srv.test.ts.net'],
      ],
    ]);
  });

  it('propaga o erro do comando', async () => {
    const ts = new Tailscale(async () => Promise.reject(new Error('sem permissão')), 'linux');
    await expect(ts.issue('a.ts.net', { cert: 'c', key: 'k' })).rejects.toThrow('sem permissão');
  });
});
