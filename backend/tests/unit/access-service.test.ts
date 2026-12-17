import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import type { TLSSocket } from 'node:tls';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { SettingsFile } from '../../src/config/settings-file.ts';
import {
  Tailscale,
  type AcmeIssuer,
  type Challenges,
  type Runner,
} from '../../src/modules/access/access.certs.ts';
import {
  AccessService,
  allowedOnPublicDomain,
  isPrivateAddress,
  ipv6Prefix64,
  serverIpv6Prefixes,
  DEFAULT_ACCESS,
  type AccessSettings,
  type AccessStatus,
} from '../../src/modules/access/access.service.ts';
import { acquirePort80Lock } from '../helpers/port80-lock.ts';
import { makeCert, type PemPair } from '../helpers/certs.ts';

const TS_NAME = 'srv.test.ts.net';
const DOMAIN = 'cloud.exemplo.invalid'; // .invalid: never exists, DNS fails immediately

let tsPair: PemPair;
let domainPair: PemPair;

/** A free high port (opens and closes a server on port 0). */
function freePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const s = net.createServer();
    s.once('error', reject);
    s.listen(0, () => {
      const { port } = s.address() as net.AddressInfo;
      s.close(() => resolve(port));
    });
  });
}

/** Occupies port 80 (if possible) so the service can never open it in tests. */
function block80(): Promise<() => Promise<void>> {
  return new Promise((resolve) => {
    const s = net.createServer();
    s.once('error', () => resolve(async () => {})); // no permission or already taken: works just as well
    s.listen(80, () => resolve(() => new Promise<void>((r) => s.close(() => r()))));
  });
}

beforeAll(() => {
  tsPair = makeCert([TS_NAME], 30);
  domainPair = makeCert([DOMAIN], 30);
});

// Only one test file at a time touches port 80.
const releasePort80 = await acquirePort80Lock();
afterAll(() => releasePort80());

/** Can port 80 be opened here? (Without privileges, or if taken, its tests are skipped.) */
const port80Free = await new Promise<boolean>((resolve) => {
  const s = net.createServer();
  s.once('error', () => resolve(false));
  s.listen(80, () => s.close(() => resolve(true)));
});

interface TsConfig {
  /** Error thrown by every command (e.g. ENOENT). */
  fail?: Error;
  state: Record<string, unknown>;
  /** What `tailscale cert` writes to the files. */
  certPair: PemPair | { cert: string; key: string };
  certError?: Error;
}

let ctx: {
  dir: string;
  settingsFile: SettingsFile;
  svc: AccessService;
  ts: TsConfig;
  tsCalls: string[][];
  acmeCalls: Array<{ domain: string; email: string }>;
  acmeImpl: (challenges: Challenges) => Promise<PemPair>;
};

const readyState = () => ({
  BackendState: 'Running',
  Self: { DNSName: `${TS_NAME}.` },
  CertDomains: [TS_NAME],
});

function makeService(): void {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-access-'));
  const settingsFile = new SettingsFile(path.join(dir, 'config'));
  const ts: TsConfig = { state: readyState(), certPair: tsPair };
  const tsCalls: string[][] = [];
  const runner: Runner = async (_cmd, args) => {
    tsCalls.push(args);
    if (ts.fail) throw ts.fail;
    if (args[0] === 'status') return { stdout: JSON.stringify(ts.state), stderr: '' };
    if (args[0] === 'cert') {
      if (ts.certError) throw ts.certError;
      fs.writeFileSync(args[2]!, ts.certPair.cert);
      fs.writeFileSync(args[4]!, ts.certPair.key);
      return { stdout: '', stderr: '' };
    }
    throw new Error(`comando inesperado ${args.join(' ')}`);
  };
  const acmeCalls: Array<{ domain: string; email: string }> = [];
  const acme: AcmeIssuer = {
    issue: async (domain, email, challenges) => {
      acmeCalls.push({ domain, email });
      return ctx.acmeImpl(challenges);
    },
  };
  const svc = new AccessService({
    settings: settingsFile,
    certDir: path.join(dir, 'certs'),
    tailscale: new Tailscale(runner, 'linux'),
    acme,
  });
  ctx = {
    dir,
    settingsFile,
    svc,
    ts,
    tsCalls,
    acmeCalls,
    acmeImpl: async () => domainPair,
  };
}

beforeEach(makeService);
afterEach(async () => {
  await ctx.svc.stop();
  fs.rmSync(ctx.dir, { recursive: true, force: true });
});

const certPath = (which: 'tailscale' | 'domain', file: 'cert' | 'key') =>
  path.join(ctx.dir, 'certs', which, `${file}.pem`);

function placeCert(which: 'tailscale' | 'domain', pair: PemPair): void {
  fs.mkdirSync(path.dirname(certPath(which, 'cert')), { recursive: true });
  fs.writeFileSync(certPath(which, 'cert'), pair.cert);
  fs.writeFileSync(certPath(which, 'key'), pair.key);
}

const saveAccess = (changes: Partial<AccessSettings>) => ctx.settingsFile.save({ access: changes });

/** Waits for the background certificate request to finish. */
async function settled(which: 'tailscale' | 'domain'): Promise<AccessStatus> {
  for (let i = 0; i < 500; i++) {
    const s = await ctx.svc.status();
    if (s[which].state !== 'working') return s;
    await new Promise((r) => setTimeout(r, 10));
  }
  throw new Error('o pedido de certificado nunca acabou');
}

const handler: http.RequestListener = (_req, res) => res.end('ola');

/** Real HTTPS request to 127.0.0.1 with the chosen name (SNI); returns the certificate served. */
function httpsGet(port: number, servername: string) {
  return new Promise<{ body: string; sans: string }>((resolve, reject) => {
    const req = https.request(
      { host: '127.0.0.1', port, servername, path: '/', rejectUnauthorized: false },
      (res) => {
        const sans = (res.socket as TLSSocket).getPeerCertificate().subjectaltname ?? '';
        let body = '';
        res.on('data', (c: Buffer) => (body += c.toString()));
        res.on('end', () => resolve({ body, sans }));
      },
    );
    req.on('error', reject);
    req.end();
  });
}

describe('allowedOnPublicDomain', () => {
  it('deixa passar os links públicos e a saúde da API', () => {
    expect(allowedOnPublicDomain('GET', '/api/v1/public/links/abc')).toBe(true);
    expect(allowedOnPublicDomain('POST', '/api/v1/public/requests/abc/files')).toBe(true);
    expect(allowedOnPublicDomain('GET', '/api/v1/health')).toBe(true);
    expect(allowedOnPublicDomain('GET', '/api/v1/health?x=1')).toBe(true);
  });

  it('bloqueia o resto da API', () => {
    expect(allowedOnPublicDomain('GET', '/api/v1/files')).toBe(false);
    expect(allowedOnPublicDomain('POST', '/api/v1/auth/login')).toBe(false);
    expect(allowedOnPublicDomain('GET', '/api/v1/healthz')).toBe(false);
    expect(allowedOnPublicDomain('GET', '/api/v1/public')).toBe(false);
  });

  it('para a app web só deixa GET e HEAD', () => {
    expect(allowedOnPublicDomain('GET', '/s/abc')).toBe(true);
    expect(allowedOnPublicDomain('HEAD', '/main.dart.js')).toBe(true);
    expect(allowedOnPublicDomain('POST', '/s/abc')).toBe(false);
    expect(allowedOnPublicDomain('DELETE', '/')).toBe(false);
  });
});

describe('definições', () => {
  it('tem valores por defeito quando nada foi guardado', () => {
    expect(ctx.svc.settings).toEqual(DEFAULT_ACCESS);
    expect(DEFAULT_ACCESS).toEqual({
      tailscale: false,
      domain: null,
      email: null,
      domainPublicOnly: true,
      httpsPort: 443,
    });
  });

  it('guarda as alterações em settings.json, mantendo o resto', async () => {
    ctx.settingsFile.save({ jwtSecret: 'x'.repeat(40) });
    ctx.svc.setPublicOnly(false);
    await ctx.svc.setHttpsPort(8443);
    const saved = JSON.parse(fs.readFileSync(ctx.settingsFile.file, 'utf8'));
    expect(saved.access).toMatchObject({
      domainPublicOnly: false,
      httpsPort: 8443,
      tailscale: false,
    });
    expect(saved.jwtSecret).toBe('x'.repeat(40));
    // A new service reads what was saved.
    const again = new AccessService({ settings: ctx.settingsFile, certDir: ctx.dir });
    expect(again.settings.httpsPort).toBe(8443);
  });

  it('completa com os valores por defeito o que falta no ficheiro', () => {
    saveAccess({ domain: 'a.exemplo.pt' });
    expect(ctx.svc.settings).toEqual({ ...DEFAULT_ACCESS, domain: 'a.exemplo.pt' });
  });
});

describe('Tailscale', () => {
  it('dá erro quando a Tailscale não está instalada', async () => {
    ctx.ts.fail = Object.assign(new Error('x'), { code: 'ENOENT' });
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('error');
    expect(s.tailscale.error).toContain('não está instalada');
    expect(ctx.tsCalls.some((a) => a[0] === 'cert')).toBe(false);
  });

  it('dá erro quando a Tailscale está desligada', async () => {
    ctx.ts.state = { ...readyState(), BackendState: 'Stopped' };
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('error');
    expect(s.tailscale.error).toContain('desligada');
  });

  it('dá erro quando falta o nome da máquina', async () => {
    ctx.ts.state = { BackendState: 'Running', CertDomains: [TS_NAME] };
    ctx.svc.enableTailscale();
    expect((await settled('tailscale')).tailscale.state).toBe('error');
  });

  it('dá erro com instruções quando o HTTPS está desligado na Tailscale', async () => {
    ctx.ts.state = { ...readyState(), CertDomains: [] };
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('error');
    expect(s.tailscale.error).toContain('HTTPS Certificates');
  });

  it('mostra o erro do comando quando o pedido do certificado falha', async () => {
    ctx.ts.certError = Object.assign(new Error('falhou'), { stderr: 'rate limited\n' });
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('error');
    expect(s.tailscale.error).toBe('rate limited');
  });

  it('dá erro quando o certificado recebido é ilegível', async () => {
    ctx.ts.certPair = { cert: 'lixo', key: 'lixo' };
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('error');
    expect(s.tailscale.error).toContain('ilegível');
  });

  it('pede o certificado com o nome da máquina e fica pronta', async () => {
    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.tailscale.state).toBe('ok');
    expect(s.tailscale.error).toBeNull();
    expect(s.tailscale.hostname).toBe(TS_NAME);
    expect(s.tailscale.validTo).toBe(new Date(Date.parse(s.tailscale.validTo!)).toISOString());
    expect(s.publicUrl).toBe(`https://${TS_NAME}`);
    const issue = ctx.tsCalls.find((a) => a[0] === 'cert')!;
    expect(issue).toEqual([
      'cert',
      '--cert-file',
      certPath('tailscale', 'cert'),
      '--key-file',
      certPath('tailscale', 'key'),
      TS_NAME,
    ]);
    expect(JSON.parse(fs.readFileSync(ctx.settingsFile.file, 'utf8')).access.tailscale).toBe(true);
  });

  it('muda para "a pedir" logo ao ligar, antes de acabar', async () => {
    ctx.svc.enableTailscale();
    const s = await ctx.svc.status();
    expect(['working', 'ok']).toContain(s.tailscale.state);
    await settled('tailscale');
  });

  it('põe o HTTPS a escutar e responde pelo nome da Tailscale (SNI)', async () => {
    const port = await freePort();
    await ctx.svc.setHttpsPort(port);
    await ctx.svc.start(handler);
    expect((await ctx.svc.status()).https.listening).toBe(false); // no certificates yet

    ctx.svc.enableTailscale();
    const s = await settled('tailscale');
    expect(s.https).toEqual({ listening: true, port, error: null });
    const res = await httpsGet(port, TS_NAME);
    expect(res.body).toBe('ola');
    expect(res.sans).toContain(TS_NAME);
  });

  it('ao desligar guarda a opção, esquece o estado e fecha o HTTPS', async () => {
    const port = await freePort();
    await ctx.svc.setHttpsPort(port);
    await ctx.svc.start(handler);
    ctx.svc.enableTailscale();
    await settled('tailscale');

    await ctx.svc.disableTailscale();
    const s = await ctx.svc.status();
    expect(s.settings.tailscale).toBe(false);
    expect(s.tailscale.state).toBe('idle');
    expect(s.tailscale.validTo).toBeNull();
    expect(s.https.listening).toBe(false);
    expect(s.publicUrl).toBeNull();
    await expect(httpsGet(port, TS_NAME)).rejects.toThrow();
  });

  it('desligar sem nunca ter ligado não dá erro', async () => {
    await expect(ctx.svc.disableTailscale()).resolves.toBeUndefined();
  });

  it('ligar duas vezes seguidas só pede um certificado', async () => {
    ctx.svc.enableTailscale();
    ctx.svc.enableTailscale();
    await settled('tailscale');
    expect(ctx.tsCalls.filter((a) => a[0] === 'cert')).toHaveLength(1);
  });
});

describe('HTTPS: porta', () => {
  it('muda de porta e passa a escutar na nova', async () => {
    const first = await freePort();
    await ctx.svc.setHttpsPort(first);
    await ctx.svc.start(handler);
    ctx.svc.enableTailscale();
    await settled('tailscale');

    const second = await freePort();
    await ctx.svc.setHttpsPort(second);
    const s = await ctx.svc.status();
    expect(s.https).toEqual({ listening: true, port: second, error: null });
    expect((await httpsGet(second, TS_NAME)).body).toBe('ola');
    await expect(httpsGet(first, TS_NAME)).rejects.toThrow();
  });

  it('mostra o erro quando a porta já está ocupada', async () => {
    const blocker = net.createServer();
    await new Promise<void>((r) => blocker.listen(0, () => r()));
    const busy = (blocker.address() as net.AddressInfo).port;
    try {
      placeCert('tailscale', tsPair);
      saveAccess({ tailscale: true });
      await ctx.svc.setHttpsPort(busy);
      await ctx.svc.start(handler);
      const s = await ctx.svc.status();
      expect(s.https.listening).toBe(false);
      expect(s.https.error).toContain('EADDRINUSE');
    } finally {
      await new Promise<void>((r) => blocker.close(() => r()));
    }
  });

  it('start liga logo o HTTPS quando já há um certificado guardado', async () => {
    const port = await freePort();
    placeCert('tailscale', tsPair);
    saveAccess({ tailscale: true, httpsPort: port });
    await ctx.svc.start(handler);
    expect((await ctx.svc.status()).https.listening).toBe(true);
    expect((await httpsGet(port, TS_NAME)).sans).toContain(TS_NAME);
  });

  it('com um nome desconhecido usa o certificado que houver', async () => {
    const port = await freePort();
    placeCert('tailscale', tsPair);
    saveAccess({ tailscale: true, httpsPort: port });
    await ctx.svc.start(handler);
    expect((await httpsGet(port, 'desconhecido.exemplo')).sans).toContain(TS_NAME);
  });

  it('stop fecha o HTTPS', async () => {
    const port = await freePort();
    placeCert('tailscale', tsPair);
    saveAccess({ tailscale: true, httpsPort: port });
    await ctx.svc.start(handler);
    await ctx.svc.stop();
    expect((await ctx.svc.status()).https.listening).toBe(false);
    await expect(httpsGet(port, TS_NAME)).rejects.toThrow();
  });
});

describe('domínio público', () => {
  const input = { domain: DOMAIN, email: 'admin@exemplo.pt', publicOnly: true };

  it.each([
    'abc',
    'sem espaços.pt',
    'cloud..pt',
    '-x.exemplo.pt',
    'x.p',
    '',
    'http://a.pt',
    '192.168.1',
  ])('recusa o domínio inválido %j', async (domain) => {
    await expect(ctx.svc.setDomain({ ...input, domain })).rejects.toMatchObject({
      code: 'ACCESS_DOMAIN_INVALID',
      statusCode: 400,
    });
    expect(ctx.svc.settings.domain).toBeNull();
  });

  it('recusa nomes .ts.net (são da Tailscale)', async () => {
    await expect(
      ctx.svc.setDomain({ ...input, domain: 'srv.tailabc.ts.net' }),
    ).rejects.toMatchObject({ code: 'ACCESS_DOMAIN_INVALID' });
    expect(ctx.svc.settings.domain).toBeNull();
  });

  it('normaliza o domínio (espaços, maiúsculas, ponto final) e guarda o email', async () => {
    const unblock = await block80();
    try {
      await ctx.svc.setDomain({
        domain: `  Cloud.Exemplo.INVALID. `,
        email: ' admin@exemplo.pt ',
        publicOnly: false,
      });
      await settled('domain');
      expect(ctx.svc.settings).toMatchObject({
        domain: DOMAIN,
        email: 'admin@exemplo.pt',
        domainPublicOnly: false,
      });
    } finally {
      await unblock();
    }
  });

  it('dá erro "porta 80" quando não a consegue abrir, sem falar com a Let\'s Encrypt', async () => {
    const unblock = await block80();
    try {
      await ctx.svc.setDomain(input);
      const s = await settled('domain');
      expect(s.domain.state).toBe('error');
      expect(s.domain.error).toContain('porta 80');
      expect(s.domain.port80.listening).toBe(false);
      expect(ctx.acmeCalls).toEqual([]);
    } finally {
      await unblock();
    }
  });

  it('remover o domínio limpa a configuração e o estado', async () => {
    const unblock = await block80();
    try {
      await ctx.svc.setDomain(input);
      await settled('domain');
      await ctx.svc.removeDomain();
      const s = await ctx.svc.status();
      expect(s.settings.domain).toBeNull();
      expect(s.settings.email).toBeNull();
      expect(s.domain.state).toBe('idle');
      expect(s.domain.error).toBeNull();
      expect(s.domain.validTo).toBeNull();
    } finally {
      await unblock();
    }
  });

  it('remover sem domínio não dá erro', async () => {
    await expect(ctx.svc.removeDomain()).resolves.toBeUndefined();
  });

  describe.skipIf(!port80Free)('com a porta 80 livre', () => {
    it('pede o certificado, guarda-o e fica pronto', async () => {
      await ctx.svc.setDomain(input);
      const s = await settled('domain');
      expect(s.domain.state).toBe('ok');
      expect(s.domain.error).toBeNull();
      expect(s.domain.port80.listening).toBe(true);
      expect(s.domain.validTo).not.toBeNull();
      expect(ctx.acmeCalls).toEqual([{ domain: DOMAIN, email: 'admin@exemplo.pt' }]);
      expect(fs.readFileSync(certPath('domain', 'cert'), 'utf8')).toBe(domainPair.cert);
      expect(s.publicUrl).toBe(`https://${DOMAIN}`);
    });

    it("mostra o erro quando a Let's Encrypt recusa", async () => {
      ctx.acmeImpl = async () => {
        throw new Error('desafio falhou');
      };
      await ctx.svc.setDomain(input);
      const s = await settled('domain');
      expect(s.domain.state).toBe('error');
      expect(s.domain.error).toBe('desafio falhou');
      expect(s.publicUrl).toBeNull();
    });

    it('escolhe o certificado pelo nome pedido quando há domínio e Tailscale', async () => {
      const port = await freePort();
      await ctx.svc.setHttpsPort(port);
      await ctx.svc.start(handler);
      ctx.svc.enableTailscale();
      await ctx.svc.setDomain(input);
      await settled('tailscale');
      await settled('domain');
      expect((await httpsGet(port, DOMAIN)).sans).toContain(DOMAIN);
      expect((await httpsGet(port, TS_NAME)).sans).toContain(TS_NAME);
      expect((await httpsGet(port, DOMAIN.toUpperCase())).sans).toContain(DOMAIN);
    });

    it("a porta 80 responde ao desafio da Let's Encrypt e manda o resto para HTTPS", async () => {
      let release!: () => void;
      const gate = new Promise<void>((r) => (release = r));
      let asking!: () => void;
      const asked = new Promise<void>((r) => (asking = r));
      ctx.acmeImpl = async (challenges) => {
        challenges.set('token123', 'token123.chave');
        asking();
        await gate;
        challenges.delete('token123');
        return domainPair;
      };
      const get = (url: string, host?: string) =>
        new Promise<{ status: number; body: string; location?: string }>((resolve, reject) => {
          http
            .get(
              { host: '127.0.0.1', port: 80, path: url, headers: host ? { host } : {} },
              (res) => {
                let body = '';
                res.on('data', (c: Buffer) => (body += c.toString()));
                res.on('end', () =>
                  resolve({ status: res.statusCode!, body, location: res.headers.location }),
                );
              },
            )
            .on('error', reject);
        });
      await ctx.svc.setHttpsPort(8443);
      await ctx.svc.setDomain(input);
      await asked;
      expect(await get('/.well-known/acme-challenge/token123')).toMatchObject({
        status: 200,
        body: 'token123.chave',
      });
      expect((await get('/.well-known/acme-challenge/outro')).status).toBe(404);
      expect(await get('/ficheiros?a=1', DOMAIN + ':80')).toMatchObject({
        status: 301,
        location: `https://${DOMAIN}:8443/ficheiros?a=1`,
      });
      release();
      expect((await settled('domain')).domain.state).toBe('ok');
    });

    it('depois de remover o domínio a porta 80 fecha e o certificado deixa de ser usado', async () => {
      const port = await freePort();
      await ctx.svc.setHttpsPort(port);
      await ctx.svc.start(handler);
      await ctx.svc.setDomain(input);
      expect((await settled('domain')).https.listening).toBe(true);
      await ctx.svc.removeDomain();
      const s = await ctx.svc.status();
      expect(s.domain.port80.listening).toBe(false);
      expect(s.https.listening).toBe(false);
    });
  });
});

describe('isRestrictedHost', () => {
  it('é verdade só para o domínio configurado quando está "só públicos"', () => {
    saveAccess({ domain: 'cloud.exemplo.pt', domainPublicOnly: true });
    expect(ctx.svc.isRestrictedHost('cloud.exemplo.pt')).toBe(true);
    expect(ctx.svc.isRestrictedHost('CLOUD.Exemplo.PT')).toBe(true);
    expect(ctx.svc.isRestrictedHost('outro.exemplo.pt')).toBe(false);
    expect(ctx.svc.isRestrictedHost('localhost')).toBe(false);
  });

  it('é falso quando o interruptor "só públicos" está desligado', () => {
    saveAccess({ domain: 'cloud.exemplo.pt', domainPublicOnly: false });
    expect(ctx.svc.isRestrictedHost('cloud.exemplo.pt')).toBe(false);
  });

  it('é falso quando não há domínio', () => {
    expect(ctx.svc.isRestrictedHost('cloud.exemplo.pt')).toBe(false);
  });

  it('quem vem da internet fica restrito mesmo com outro Host (não se contorna)', () => {
    saveAccess({ domain: 'cloud.exemplo.pt', domainPublicOnly: true });
    ctx.svc.localIpv6Prefixes = () => new Set();
    expect(ctx.svc.isRestrictedHost('1.2.3.4', '203.0.113.9')).toBe(true);
    expect(ctx.svc.isRestrictedHost('localhost', '::ffff:8.8.8.8')).toBe(true);
    expect(ctx.svc.isRestrictedHost('localhost', '2001:db8::1')).toBe(true);
    // Local network and Tailscale: full access via the other names.
    expect(ctx.svc.isRestrictedHost('192.168.1.10', '192.168.1.50')).toBe(false);
    expect(ctx.svc.isRestrictedHost('servidor', '100.101.2.3')).toBe(false);
    expect(ctx.svc.isRestrictedHost('servidor', 'fd7a:115c:a1e0::1')).toBe(false);
  });

  it('em casa com IPv6, os aparelhos do mesmo prefixo /64 do servidor têm acesso completo', () => {
    saveAccess({ domain: 'cloud.exemplo.pt', domainPublicOnly: true });
    ctx.svc.localIpv6Prefixes = () => new Set(['2001:0db8:0012:0034']);
    expect(ctx.svc.isRestrictedHost('servidor', '2001:db8:12:34::abcd')).toBe(false);
    expect(ctx.svc.isRestrictedHost('servidor', '2001:db8:12:34:1:2:3:4')).toBe(false);
    // Any other prefix is the internet.
    expect(ctx.svc.isRestrictedHost('servidor', '2001:db8:12:35::abcd')).toBe(true);
    expect(ctx.svc.isRestrictedHost('servidor', '2a00:1450::1')).toBe(true);
  });
});

describe('ipv6Prefix64 e serverIpv6Prefixes', () => {
  it('normaliza o prefixo /64, com e sem ::', () => {
    expect(ipv6Prefix64('2001:db8:12:34::1')).toBe('2001:0db8:0012:0034');
    expect(ipv6Prefix64('2001:DB8:12:34:5:6:7:8')).toBe('2001:0db8:0012:0034');
    expect(ipv6Prefix64('2001:db8::1')).toBe('2001:0db8:0000:0000');
    expect(ipv6Prefix64('fe80::1%eth0')).toBe('fe80:0000:0000:0000');
    expect(ipv6Prefix64('192.168.1.1')).toBeNull();
    expect(ipv6Prefix64('::ffff:8.8.8.8')).toBeNull();
    expect(ipv6Prefix64('1:2:3')).toBeNull();
    expect(ipv6Prefix64('zz::1')).toBeNull();
  });

  it('usa só os IPv6 globais do servidor', () => {
    const info = (address: string, family: 'IPv4' | 'IPv6', internal = false) =>
      ({ address, family, internal, netmask: '', mac: '', cidr: null }) as os.NetworkInterfaceInfo;
    const prefixes = serverIpv6Prefixes({
      eth0: [
        info('192.168.1.10', 'IPv4'),
        info('fe80::1', 'IPv6'),
        info('2001:db8:12:34::10', 'IPv6'),
      ],
      lo: [info('::1', 'IPv6', true)],
      tailscale0: [info('fd7a:115c:a1e0::5', 'IPv6')],
    });
    expect([...prefixes]).toEqual(['2001:0db8:0012:0034']);
  });
});

describe('isPrivateAddress', () => {
  it('distingue a rede local, a própria máquina e a Tailscale da internet', () => {
    for (const ip of [
      '10.0.0.1',
      '127.0.0.1',
      '172.16.0.1',
      '172.31.255.1',
      '192.168.0.2',
      '169.254.1.1',
      '100.64.0.1',
      '100.127.0.1',
      '::1',
      'fe80::1',
      'fd00::1',
      '::ffff:192.168.1.2',
    ]) {
      expect(isPrivateAddress(ip), ip).toBe(true);
    }
    for (const ip of [
      '8.8.8.8',
      '172.32.0.1',
      '100.128.0.1',
      '100.63.0.1',
      '2001:db8::1',
      '::ffff:1.1.1.1',
    ]) {
      expect(isPrivateAddress(ip), ip).toBe(false);
    }
  });
});

describe('publicUrl', () => {
  it('é null sem nada configurado', () => {
    expect(ctx.svc.publicUrl()).toBeNull();
  });

  it('usa o domínio, e não a Tailscale, quando os dois têm certificado', () => {
    saveAccess({ domain: DOMAIN, tailscale: true });
    placeCert('domain', domainPair);
    placeCert('tailscale', tsPair);
    expect(ctx.svc.publicUrl()).toBe(`https://${DOMAIN}`);
  });

  it('acrescenta a porta ao endereço quando não é a 443', () => {
    saveAccess({ domain: DOMAIN, httpsPort: 8443 });
    placeCert('domain', domainPair);
    expect(ctx.svc.publicUrl()).toBe(`https://${DOMAIN}:8443`);
  });

  it('ignora o domínio sem certificado e cai para a Tailscale', () => {
    saveAccess({ domain: DOMAIN, tailscale: true });
    placeCert('tailscale', tsPair);
    expect(ctx.svc.publicUrl()).toBe(`https://${TS_NAME}`);
  });

  it('com a Tailscale usa o nome dado (ou o do certificado) e a porta', () => {
    saveAccess({ tailscale: true, httpsPort: 9443 });
    placeCert('tailscale', tsPair);
    expect(ctx.svc.publicUrl('outro.ts.net')).toBe('https://outro.ts.net:9443');
    expect(ctx.svc.publicUrl()).toBe(`https://${TS_NAME}:9443`);
  });

  it('é null quando a Tailscale está ligada mas ainda sem certificado', () => {
    saveAccess({ tailscale: true });
    expect(ctx.svc.publicUrl()).toBeNull();
  });

  it('é null quando há certificado mas a Tailscale está desligada', () => {
    placeCert('tailscale', tsPair);
    expect(ctx.svc.publicUrl()).toBeNull();
  });

  it('ignora um certificado corrompido', () => {
    saveAccess({ domain: DOMAIN });
    placeCert('domain', { cert: 'lixo', key: 'lixo' });
    expect(ctx.svc.publicUrl()).toBeNull();
  });
});

describe('renew', () => {
  const issues = () => ctx.tsCalls.filter((a) => a[0] === 'cert').length;

  it('não pede nada quando o certificado ainda está longe de expirar', async () => {
    saveAccess({ tailscale: true });
    placeCert('tailscale', tsPair); // 30 days; renews with fewer than 14 left
    await ctx.svc.renew();
    await settled('tailscale');
    expect(issues()).toBe(0);
  });

  it('renova quando faltam menos de 14 dias para expirar', async () => {
    saveAccess({ tailscale: true });
    placeCert('tailscale', tsPair);
    await ctx.svc.renew(Date.now() + 20 * 86_400_000);
    expect((await settled('tailscale')).tailscale.state).toBe('ok');
    expect(issues()).toBe(1);
  });

  it('pede o certificado quando falta (ainda não havia nenhum)', async () => {
    saveAccess({ tailscale: true });
    await ctx.svc.renew();
    await settled('tailscale');
    expect(issues()).toBe(1);
  });

  it('pede de novo quando o certificado guardado está ilegível', async () => {
    saveAccess({ tailscale: true });
    placeCert('tailscale', { cert: 'lixo', key: 'lixo' });
    await ctx.svc.renew();
    await settled('tailscale');
    expect(issues()).toBe(1);
  });

  it('não faz nada quando a Tailscale está desligada nas definições', async () => {
    await ctx.svc.renew();
    expect(issues()).toBe(0);
  });

  it('não renova o domínio sem email', async () => {
    saveAccess({ domain: DOMAIN, email: null });
    await ctx.svc.renew();
    expect(ctx.acmeCalls).toEqual([]);
  });

  it('renova o domínio quando faltam menos de 30 dias (e dá erro se a porta 80 faltar)', async () => {
    const unblock = await block80();
    try {
      saveAccess({ domain: DOMAIN, email: 'a@exemplo.pt' });
      placeCert('domain', domainPair); // 30 days: already inside the 30-day window
      await ctx.svc.renew(Date.now() + 86_400_000);
      const s = await settled('domain');
      expect(s.domain.state).toBe('error');
    } finally {
      await unblock();
    }
  });
});

describe('status', () => {
  it('descreve o estado inicial sem nada ligado', async () => {
    const s = await ctx.svc.status();
    expect(s.settings).toEqual(DEFAULT_ACCESS);
    expect(s.https).toEqual({ listening: false, port: 443, error: null });
    expect(s.tailscale).toMatchObject({
      installed: true,
      backendState: 'Running',
      hostname: TS_NAME,
      httpsEnabled: true,
      state: 'idle',
      error: null,
      validTo: null,
    });
    expect(s.domain).toEqual({
      state: 'idle',
      error: null,
      validTo: null,
      port80: { listening: false, error: null },
      resolvesTo: [],
    });
    expect(s.publicUrl).toBeNull();
  });

  it('tolera a falha do DNS: resolvesTo fica vazio', async () => {
    saveAccess({ domain: 'nao-existe.exemplo.invalid' });
    const s = await ctx.svc.status();
    expect(s.domain.resolvesTo).toEqual([]);
  });

  it('indica que a Tailscale não está instalada sem rebentar', async () => {
    ctx.ts.fail = Object.assign(new Error('x'), { code: 'ENOENT' });
    const s = await ctx.svc.status();
    expect(s.tailscale.installed).toBe(false);
    expect(s.tailscale.hostname).toBeNull();
  });
});
