import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { SettingsFile } from '../../src/config/settings-file.ts';
import { Tailscale, type Runner } from '../../src/modules/access/access.certs.ts';
import { acquirePort80Lock } from '../helpers/port80-lock.ts';
import { makeCert, type PemPair } from '../helpers/certs.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

const BASE = `${API}/admin/access`;
const TS_NAME = 'srv.test.ts.net';
const DOMAIN = 'cloud.exemplo.invalid';

let tsPair: PemPair;
let domainPair: PemPair;
beforeAll(() => {
  tsPair = makeCert([TS_NAME], 30);
  domainPair = makeCert([DOMAIN], 30);
});

/** Ocupa a porta 80 (se der) para o serviço nunca a abrir a sério nos testes. */
function block80(): Promise<() => Promise<void>> {
  return new Promise((resolve) => {
    const s = net.createServer();
    s.once('error', () => resolve(async () => {}));
    s.listen(80, () => resolve(() => new Promise<void>((r) => s.close(() => r()))));
  });
}

/** Tailscale falsa: "ligada, com HTTPS", e o `cert` escreve o certificado de teste. */
function readyTailscale(): Tailscale {
  const runner: Runner = async (_cmd, args) => {
    if (args[0] === 'status') {
      return {
        stdout: JSON.stringify({
          BackendState: 'Running',
          Self: { DNSName: `${TS_NAME}.` },
          CertDomains: [TS_NAME],
        }),
        stderr: '',
      };
    }
    fs.writeFileSync(args[2]!, tsPair.cert);
    fs.writeFileSync(args[4]!, tsPair.key);
    return { stdout: '', stderr: '' };
  };
  return new Tailscale(runner, 'linux');
}

// Só um ficheiro de teste de cada vez mexe na porta 80.
const releasePort80 = await acquirePort80Lock();
afterAll(() => releasePort80());

describe('acesso de fora de casa (rotas)', () => {
  let t: TestContext;
  let admin: TestUser;
  let ana: TestUser;
  let configDir: string;
  let unblock: () => Promise<void>;

  const req = (
    who: TestUser | null,
    method: 'GET' | 'PUT' | 'PATCH' | 'DELETE',
    url: string,
    payload?: object,
  ) =>
    t.app.inject({
      method,
      url: `${BASE}${url}`,
      headers: { ...who?.auth },
      ...(payload ? { payload } : {}),
    });

  const settled = async (which: 'tailscale' | 'domain') => {
    for (let i = 0; i < 500; i++) {
      const body = (await req(admin, 'GET', '')).json();
      if (body[which].state !== 'working') return body;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('o pedido de certificado nunca acabou');
  };

  async function start(tailscale?: Tailscale) {
    t = await createTestApp({}, tailscale ? { access: { tailscale } } : {});
    admin = await t.createUser('admin', 'admin');
    ana = await t.createUser('ana');
    configDir = path.join(t.storageDir, '..', `${path.basename(t.storageDir)}-config`);
  }

  beforeEach(async () => {
    unblock = await block80();
  });
  afterEach(async () => {
    await t.close();
    fs.rmSync(configDir, { recursive: true, force: true });
    await unblock();
  });

  describe('permissões', () => {
    beforeEach(() => start());

    it.each([
      ['GET', ''],
      ['PUT', '/tailscale'],
      ['PUT', '/domain'],
      ['DELETE', '/domain'],
      ['PATCH', ''],
    ] as const)('%s %s sem sessão dá 401', async (method, url) => {
      expect((await req(null, method, url)).statusCode).toBe(401);
    });

    it.each([
      ['GET', ''],
      ['PUT', '/tailscale'],
      ['PUT', '/domain'],
      ['DELETE', '/domain'],
      ['PATCH', ''],
    ] as const)('%s %s com utilizador normal dá 403', async (method, url) => {
      expect((await req(ana, method, url)).statusCode).toBe(403);
    });

    it('um utilizador normal não consegue mudar nada', async () => {
      await req(ana, 'PATCH', '', { httpsPort: 9999 });
      expect(t.container.accessService.settings.httpsPort).toBe(443);
    });
  });

  describe('GET', () => {
    beforeEach(() => start());

    it('devolve o estado inicial para o admin', async () => {
      const res = await req(admin, 'GET', '');
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.settings).toEqual({
        tailscale: false,
        domain: null,
        email: null,
        domainPublicOnly: true,
        httpsPort: 443,
      });
      expect(body.https).toEqual({ listening: false, port: 443, error: null });
      expect(body.tailscale).toMatchObject({ installed: false, state: 'idle' });
      expect(body.domain).toMatchObject({ state: 'idle', resolvesTo: [] });
      expect(body.publicUrl).toBeNull();
    });
  });

  describe('Tailscale', () => {
    it('sem Tailscale instalada o pedido é aceite e o estado mostra o erro', async () => {
      await start();
      const res = await req(admin, 'PUT', '/tailscale', { enabled: true });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.tailscale).toBe(true);
      const body = await settled('tailscale');
      expect(body.tailscale.state).toBe('error');
      expect(body.tailscale.error).toContain('não está instalada');
    });

    it('com Tailscale pronta acaba com certificado e endereço público', async () => {
      await start(readyTailscale());
      expect((await req(admin, 'PUT', '/tailscale', { enabled: true })).statusCode).toBe(200);
      const body = await settled('tailscale');
      expect(body.tailscale.state).toBe('ok');
      expect(body.tailscale.validTo).toEqual(expect.any(String));
      expect(body.publicUrl).toBe(`https://${TS_NAME}`);
    });

    it('desligar devolve o estado já sem a Tailscale', async () => {
      await start(readyTailscale());
      await req(admin, 'PUT', '/tailscale', { enabled: true });
      await settled('tailscale');
      const res = await req(admin, 'PUT', '/tailscale', { enabled: false });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.tailscale).toBe(false);
      expect(res.json().tailscale.state).toBe('idle');
      expect(res.json().publicUrl).toBeNull();
    });

    it.each([{}, { enabled: 'sim' }])('recusa o corpo inválido %j', async (payload) => {
      await start();
      const res = await req(admin, 'PUT', '/tailscale', payload);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
    });
  });

  describe('domínio', () => {
    beforeEach(() => start());

    it('guarda o domínio e o email e devolve o estado', async () => {
      const res = await req(admin, 'PUT', '/domain', {
        domain: DOMAIN,
        email: 'admin@exemplo.pt',
        publicOnly: false,
      });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings).toMatchObject({
        domain: DOMAIN,
        email: 'admin@exemplo.pt',
        domainPublicOnly: false,
      });
      await settled('domain');
    });

    it('"só públicos" fica ligado quando não é indicado', async () => {
      await req(admin, 'PUT', '/domain', { domain: DOMAIN, email: 'admin@exemplo.pt' });
      expect(t.container.accessService.settings.domainPublicOnly).toBe(true);
      await settled('domain');
    });

    it('com a porta 80 indisponível o estado do domínio mostra o erro', async () => {
      await req(admin, 'PUT', '/domain', { domain: DOMAIN, email: 'admin@exemplo.pt' });
      const body = await settled('domain');
      expect(body.domain.state).toBe('error');
      expect(body.domain.error).toContain('porta 80');
    });

    it('um domínio .ts.net dá ACCESS_DOMAIN_INVALID', async () => {
      const res = await req(admin, 'PUT', '/domain', {
        domain: 'srv.tailabc.ts.net',
        email: 'admin@exemplo.pt',
      });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('ACCESS_DOMAIN_INVALID');
    });

    it('um domínio mal formado dá ACCESS_DOMAIN_INVALID', async () => {
      const res = await req(admin, 'PUT', '/domain', { domain: 'sem ponto', email: 'a@b.pt' });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('ACCESS_DOMAIN_INVALID');
    });

    it.each([
      ['email inválido', { domain: DOMAIN, email: 'isto-nao-e-email' }],
      ['sem email', { domain: DOMAIN }],
      ['sem domínio', { email: 'a@b.pt' }],
      ['domínio curto demais', { domain: 'a.p', email: 'a@b.pt' }],
      ['publicOnly não booleano', { domain: DOMAIN, email: 'a@b.pt', publicOnly: 'sim' }],
    ])('recusa o corpo inválido: %s', async (_nome, payload) => {
      const res = await req(admin, 'PUT', '/domain', payload);
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
      expect(t.container.accessService.settings.domain).toBeNull();
    });

    it('DELETE remove o domínio', async () => {
      await req(admin, 'PUT', '/domain', { domain: DOMAIN, email: 'admin@exemplo.pt' });
      await settled('domain');
      const res = await req(admin, 'DELETE', '/domain');
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.domain).toBeNull();
      expect(res.json().settings.email).toBeNull();
      expect(res.json().domain.state).toBe('idle');
    });

    it('DELETE sem domínio configurado também responde 200', async () => {
      expect((await req(admin, 'DELETE', '/domain')).statusCode).toBe(200);
    });
  });

  describe('PATCH', () => {
    beforeEach(() => start());

    it('muda o interruptor "só públicos"', async () => {
      const res = await req(admin, 'PATCH', '', { domainPublicOnly: false });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.domainPublicOnly).toBe(false);
      const again = await req(admin, 'GET', '');
      expect(again.json().settings.domainPublicOnly).toBe(false);
    });

    it('muda a porta HTTPS', async () => {
      const res = await req(admin, 'PATCH', '', { httpsPort: 8443 });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.httpsPort).toBe(8443);
      expect(res.json().https.port).toBe(8443);
    });

    it('aceita os limites 1 e 65535', async () => {
      expect((await req(admin, 'PATCH', '', { httpsPort: 1 })).statusCode).toBe(200);
      expect((await req(admin, 'PATCH', '', { httpsPort: 65535 })).statusCode).toBe(200);
    });

    it.each([0, 65536, -1, 1.5, 'abc', null])('recusa a porta %j', async (httpsPort) => {
      const res = await req(admin, 'PATCH', '', { httpsPort });
      expect(res.statusCode).toBe(400);
      expect(res.json().error.code).toBe('VALIDATION_ERROR');
      expect(t.container.accessService.settings.httpsPort).toBe(443);
    });

    it('ignora campos desconhecidos (não mexem nas definições)', async () => {
      const res = await req(admin, 'PATCH', '', { domain: 'x.pt' });
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.domain).toBeNull();
    });

    it('um corpo vazio não muda nada', async () => {
      const res = await req(admin, 'PATCH', '', {});
      expect(res.statusCode).toBe(200);
      expect(res.json().settings.httpsPort).toBe(443);
    });
  });

  describe('endereço público', () => {
    const url = `${API}/access/public-url`;

    it('exige sessão', async () => {
      await start();
      expect((await t.app.inject({ url })).statusCode).toBe(401);
    });

    it('um utilizador normal vê null quando nada está configurado', async () => {
      await start();
      const res = await t.app.inject({ url, headers: ana.auth });
      expect(res.statusCode).toBe(200);
      expect(res.json()).toEqual({ publicUrl: null });
    });

    it('um utilizador normal vê o endereço quando há certificado', async () => {
      await start(readyTailscale());
      await req(admin, 'PUT', '/tailscale', { enabled: true });
      await settled('tailscale');
      const res = await t.app.inject({ url, headers: ana.auth });
      expect(res.json()).toEqual({ publicUrl: `https://${TS_NAME}` });
    });

    it('o endereço leva a porta quando não é a 443', async () => {
      await start(readyTailscale());
      await req(admin, 'PUT', '/tailscale', { enabled: true });
      await settled('tailscale');
      await req(admin, 'PATCH', '', { httpsPort: 8443 });
      const res = await t.app.inject({ url, headers: admin.auth });
      expect(res.json()).toEqual({ publicUrl: `https://${TS_NAME}:8443` });
    });

    it('com domínio com certificado, o endereço é o do domínio', async () => {
      await start();
      new SettingsFile(configDir).save({ access: { domain: DOMAIN, email: 'a@b.pt' } });
      const dir = path.join(configDir, 'certs', 'domain');
      fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(path.join(dir, 'cert.pem'), domainPair.cert);
      fs.writeFileSync(path.join(dir, 'key.pem'), domainPair.key);
      const res = await t.app.inject({ url, headers: ana.auth });
      expect(res.json()).toEqual({ publicUrl: `https://${DOMAIN}` });
    });
  });

  describe('domínio público "só para links públicos" (hook da app)', () => {
    const host = { host: DOMAIN };
    const get = (url: string, headers: Record<string, string> = {}) =>
      t.app.inject({ url, headers });

    beforeEach(async () => {
      await start();
      new SettingsFile(configDir).save({
        access: { domain: DOMAIN, email: 'a@b.pt', domainPublicOnly: true },
      });
    });

    it('pelo domínio, /auth/me e /files dão 404 mesmo com sessão', async () => {
      for (const url of [`${API}/auth/me`, `${API}/files`]) {
        const res = await get(url, { ...host, ...ana.auth });
        expect(res.statusCode).toBe(404);
        expect(res.json().error.code).toBe('ROUTE_NOT_FOUND');
      }
    });

    it('pelo domínio, o login e a área de admin também ficam bloqueados', async () => {
      const login = await t.app.inject({
        method: 'POST',
        url: `${API}/auth/login`,
        headers: host,
        payload: { username: 'ana', password: 'x' },
      });
      expect(login.statusCode).toBe(404);
      expect((await get(`${BASE}`, { ...host, ...admin.auth })).statusCode).toBe(404);
    });

    it('pelo domínio, a saúde da API continua a responder', async () => {
      expect((await get(`${API}/health`, host)).statusCode).toBe(200);
    });

    it('pelo domínio, os links públicos não são bloqueados', async () => {
      const res = await get(`${API}/public/token-que-nao-existe`, host);
      expect(res.json().error?.code).not.toBe('ROUTE_NOT_FOUND');
    });

    it('pelo domínio, os pedidos de ficheiros públicos não são bloqueados', async () => {
      const res = await get(`${API}/public/requests/token-que-nao-existe`, host);
      expect(res.json().error?.code).not.toBe('ROUTE_NOT_FOUND');
    });

    it('o nome do domínio com porta e maiúsculas também é restrito', async () => {
      const res = await get(`${API}/files`, { host: `${DOMAIN.toUpperCase()}:8443`, ...ana.auth });
      expect(res.statusCode).toBe(404);
    });

    it('outro Host não é afetado', async () => {
      expect((await get(`${API}/files`, { host: 'localhost', ...ana.auth })).statusCode).toBe(200);
      expect(
        (await get(`${API}/auth/me`, { host: 'outro.exemplo.pt', ...ana.auth })).statusCode,
      ).toBe(200);
    });

    it('sem Host especial (acesso normal) tudo funciona', async () => {
      expect((await get(`${API}/files`, ana.auth)).statusCode).toBe(200);
    });

    it('com "só públicos" desligado, o domínio deixa de bloquear', async () => {
      expect((await req(admin, 'PATCH', '', { domainPublicOnly: false })).statusCode).toBe(200);
      const res = await get(`${API}/files`, { ...host, ...ana.auth });
      expect(res.statusCode).toBe(200);
    });

    it('com "só públicos" desligado o admin gere o acesso pelo domínio', async () => {
      await req(admin, 'PATCH', '', { domainPublicOnly: false });
      expect((await get(BASE, { ...host, ...admin.auth })).statusCode).toBe(200);
    });
  });
});
