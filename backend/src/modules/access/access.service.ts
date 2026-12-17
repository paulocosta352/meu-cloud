import dns from 'node:dns/promises';
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import os from 'node:os';
import path from 'node:path';
import tls from 'node:tls';
import type { SettingsFile } from '../../config/settings-file.ts';
import { AppError } from '../../errors/app-error.ts';
import {
  certInfo,
  LetsEncrypt,
  readCert,
  Tailscale,
  type AcmeIssuer,
  type CertFiles,
  type Challenges,
  type TailscaleState,
} from './access.certs.ts';

/** O que o admin escolheu no ecrã "Acesso" (guardado em settings.json). */
export interface AccessSettings {
  /** HTTPS pelo nome da Tailscale (ex.: https://servidor.tailxxxx.ts.net). */
  tailscale: boolean;
  /** Domínio público (ex.: cloud.exemplo.pt) com certificado Let's Encrypt. */
  domain: string | null;
  /** Email para a Let's Encrypt (avisos de certificados a expirar). */
  email: string | null;
  /** Pelo domínio público só se abrem links públicos e pedidos de ficheiros (sem login). */
  domainPublicOnly: boolean;
  httpsPort: number;
}

export const DEFAULT_ACCESS: AccessSettings = {
  tailscale: false,
  domain: null,
  email: null,
  domainPublicOnly: true,
  httpsPort: 443,
};

type JobState = 'idle' | 'working' | 'ok' | 'error';

interface CertStatus {
  state: JobState;
  error: string | null;
  validTo: string | null;
}

export interface AccessStatus {
  settings: AccessSettings;
  https: { listening: boolean; port: number; error: string | null };
  tailscale: TailscaleState & CertStatus;
  domain: CertStatus & {
    /** O porto 80 tem de estar aberto (e reencaminhado no router) para a Let's Encrypt. */
    port80: { listening: boolean; error: string | null };
    /** Para onde aponta o domínio (para comparar com o IP público de casa). */
    resolvesTo: string[];
  };
  /** O endereço para os links públicos (domínio, senão Tailscale, senão `null`). */
  publicUrl: string | null;
}

/** Caminhos que o domínio público deixa passar quando está "só para links públicos". */
export function allowedOnPublicDomain(method: string, url: string): boolean {
  const pathOnly = url.split('?')[0] ?? '';
  if (pathOnly.startsWith('/api/')) {
    return pathOnly.startsWith('/api/v1/public/') || pathOnly === '/api/v1/health';
  }
  // A app web (para abrir /s/<token> e /r/<token>) e os ficheiros dela.
  return method === 'GET' || method === 'HEAD';
}

/**
 * Endereço da rede local, da própria máquina ou da Tailscale (100.64.0.0/10 e
 * fd7a:115c:a1e0::/48)? Tudo o resto é a internet.
 */
export function isPrivateAddress(raw: string): boolean {
  const ip = raw.toLowerCase().replace(/^::ffff:/, '');
  const v4 = /^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/.exec(ip);
  if (v4) {
    const a = Number(v4[1]);
    const b = Number(v4[2]);
    return (
      a === 10 ||
      a === 127 ||
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 169 && b === 254) ||
      (a === 100 && b >= 64 && b <= 127)
    );
  }
  return (
    ip === '::1' ||
    ip.startsWith('fe80:') ||
    // fc00::/7 (inclui a Tailscale fd7a:115c:a1e0::)
    /^f[cd][0-9a-f]{2}:/.test(ip)
  );
}

/** Os 4 primeiros grupos (o prefixo /64) de um IPv6, por extenso; null se não for IPv6. */
export function ipv6Prefix64(raw: string): string | null {
  const ip = raw.toLowerCase().split('%')[0]!;
  if (!ip.includes(':') || ip.startsWith('::ffff:')) return null;
  const [head = '', tail] = ip.split('::');
  const left = head ? head.split(':') : [];
  const right = tail !== undefined && tail !== '' ? tail.split(':') : [];
  const missing = 8 - left.length - right.length;
  if (missing < 0 || (tail === undefined && missing !== 0)) return null;
  const groups = [...left, ...Array<string>(missing).fill('0'), ...right];
  if (groups.some((g) => !/^[0-9a-f]{1,4}$/.test(g))) return null;
  return groups
    .slice(0, 4)
    .map((g) => g.padStart(4, '0'))
    .join(':');
}

/** Prefixos /64 dos IPv6 globais do próprio servidor (as redes IPv6 de casa). */
export function serverIpv6Prefixes(
  interfaces: NodeJS.Dict<os.NetworkInterfaceInfo[]> = os.networkInterfaces(),
): Set<string> {
  const prefixes = new Set<string>();
  for (const list of Object.values(interfaces)) {
    for (const info of list ?? []) {
      if (info.family !== 'IPv6' || info.internal || isPrivateAddress(info.address)) continue;
      const prefix = ipv6Prefix64(info.address);
      if (prefix) prefixes.add(prefix);
    }
  }
  return prefixes;
}

const DOMAIN_RE = /^(?=.{4,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/;
const RENEW_TAILSCALE_DAYS = 14;
const RENEW_DOMAIN_DAYS = 30;

function describe(err: unknown): string {
  const e = err as { stderr?: string; message?: string };
  return (e.stderr?.trim() || e.message || String(err)).slice(0, 400);
}

interface AccessDeps {
  settings: SettingsFile;
  certDir: string;
  tailscale?: Tailscale;
  acme?: AcmeIssuer;
  log?: (message: string, err?: unknown) => void;
}

/**
 * Acesso de fora de casa, com HTTPS, sem programas extra:
 *  - Tailscale: certificado da própria Tailscale para o nome da máquina;
 *  - domínio público: certificado Let's Encrypt, pedido e renovado pelo servidor.
 * Um único servidor HTTPS (porta 443) escolhe o certificado pelo nome pedido (SNI) e passa
 * os pedidos à mesma app que serve o HTTP. A porta 80 responde aos desafios da Let's Encrypt
 * e manda o resto para HTTPS.
 */
export class AccessService {
  private readonly deps: AccessDeps;
  private readonly tailscale: Tailscale;
  private readonly acme: AcmeIssuer;
  private readonly challenges: Challenges = new Map();
  private readonly contexts = new Map<string, tls.SecureContext>();
  private handler: http.RequestListener | null = null;
  private httpsServer: https.Server | null = null;
  private httpsPort = 0;
  private httpsError: string | null = null;
  private port80: http.Server | null = null;
  private port80Error: string | null = null;
  private renewTimer: NodeJS.Timeout | null = null;
  private readonly jobs: Record<'tailscale' | 'domain', { state: JobState; error: string | null }> =
    {
      tailscale: { state: 'idle', error: null },
      domain: { state: 'idle', error: null },
    };

  constructor(deps: AccessDeps) {
    this.deps = deps;
    this.tailscale = deps.tailscale ?? new Tailscale();
    this.acme = deps.acme ?? new LetsEncrypt(path.join(deps.certDir, 'acme-account.pem'));
  }

  get settings(): AccessSettings {
    return { ...DEFAULT_ACCESS, ...this.deps.settings.read().access };
  }

  private save(changes: Partial<AccessSettings>): AccessSettings {
    const next = { ...this.settings, ...changes };
    this.deps.settings.save({ access: next });
    return next;
  }

  private files(which: 'tailscale' | 'domain'): CertFiles {
    const dir = path.join(this.deps.certDir, which);
    return { cert: path.join(dir, 'cert.pem'), key: path.join(dir, 'key.pem') };
  }

  // ------------------------------------------------------------ servidores

  /** Liga o HTTPS (e a porta 80, com domínio) à app. Chamado depois de a app arrancar. */
  async start(handler: http.RequestListener): Promise<void> {
    this.handler = handler;
    const s = this.settings;
    if (s.tailscale) this.loadContext('tailscale');
    if (s.domain) {
      this.loadContext('domain');
      await this.listen80();
    }
    await this.listenHttps();
    // Renovações: verifica duas vezes por dia.
    this.renewTimer = setInterval(() => void this.renew(), 12 * 3_600_000);
    this.renewTimer.unref();
    void this.renew();
  }

  async stop(): Promise<void> {
    if (this.renewTimer) clearInterval(this.renewTimer);
    this.renewTimer = null;
    await Promise.all([this.closeHttps(), this.close80()]);
    this.handler = null;
  }

  /** Lê o certificado do disco e passa a usá-lo para os nomes que ele tem. */
  private loadContext(which: 'tailscale' | 'domain'): boolean {
    const pair = readCert(this.files(which));
    const info = pair && certInfo(pair.cert);
    if (!pair || !info) return false;
    const context = tls.createSecureContext({ cert: pair.cert, key: pair.key });
    for (const name of info.names) this.contexts.set(name.toLowerCase(), context);
    return true;
  }

  private dropContext(which: 'tailscale' | 'domain'): void {
    const pair = readCert(this.files(which));
    const info = pair && certInfo(pair.cert);
    for (const name of info?.names ?? []) this.contexts.delete(name.toLowerCase());
  }

  private async listenHttps(): Promise<void> {
    const port = this.settings.httpsPort;
    if (!this.handler) return;
    if (this.contexts.size === 0) {
      await this.closeHttps();
      return;
    }
    if (this.httpsServer && this.httpsPort === port) return;
    await this.closeHttps();
    const server = https.createServer(
      {
        // O certificado certo para o nome pedido; sem nome conhecido, o primeiro que houver.
        SNICallback: (servername, cb) =>
          cb(
            null,
            this.contexts.get(servername.toLowerCase()) ?? this.contexts.values().next().value,
          ),
      },
      this.handler,
    );
    try {
      await new Promise<void>((resolve, reject) => {
        server.once('error', reject);
        server.listen(port, () => resolve());
      });
      this.httpsServer = server;
      this.httpsPort = port;
      this.httpsError = null;
    } catch (err) {
      this.httpsError = describe(err);
      this.deps.log?.('Não foi possível ligar o HTTPS', err);
    }
  }

  private async closeHttps(): Promise<void> {
    const server = this.httpsServer;
    this.httpsServer = null;
    if (server) await new Promise<void>((resolve) => server.close(() => resolve()));
  }

  /** Porta 80: desafios da Let's Encrypt e "vai para HTTPS". */
  private async listen80(): Promise<void> {
    if (this.port80) return;
    const server = http.createServer((req, res) => {
      const url = req.url ?? '/';
      const prefix = '/.well-known/acme-challenge/';
      if (url.startsWith(prefix)) {
        const answer = this.challenges.get(url.slice(prefix.length));
        res.writeHead(answer ? 200 : 404, { 'content-type': 'text/plain' });
        res.end(answer ?? '');
        return;
      }
      const host = (req.headers.host ?? '').replace(/:\d+$/, '');
      const port = this.settings.httpsPort;
      res.writeHead(301, { location: `https://${host}${port === 443 ? '' : `:${port}`}${url}` });
      res.end();
    });
    try {
      await new Promise<void>((resolve, reject) => {
        server.once('error', reject);
        server.listen(80, () => resolve());
      });
      this.port80 = server;
      this.port80Error = null;
    } catch (err) {
      this.port80Error = describe(err);
    }
  }

  private async close80(): Promise<void> {
    const server = this.port80;
    this.port80 = null;
    if (server) await new Promise<void>((resolve) => server.close(() => resolve()));
  }

  // ------------------------------------------------------------ certificados

  private writeCert(which: 'tailscale' | 'domain', pair: { cert: string; key: string }): void {
    const files = this.files(which);
    fs.mkdirSync(path.dirname(files.cert), { recursive: true });
    fs.writeFileSync(files.key, pair.key, { mode: 0o600 });
    fs.writeFileSync(files.cert, pair.cert);
  }

  private async issueTailscale(): Promise<void> {
    const state = await this.tailscale.state();
    if (!state.installed) throw new AppError('ACCESS_TAILSCALE_MISSING');
    if (state.backendState !== 'Running' || !state.hostname) {
      throw new AppError('ACCESS_TAILSCALE_OFF');
    }
    if (!state.httpsEnabled) throw new AppError('ACCESS_TAILSCALE_HTTPS_OFF');
    const files = this.files('tailscale');
    fs.mkdirSync(path.dirname(files.cert), { recursive: true });
    await this.tailscale.issue(state.hostname, files);
    if (!this.loadContext('tailscale')) throw new Error('certificado da Tailscale ilegível');
  }

  private async issueDomain(): Promise<void> {
    const { domain, email } = this.settings;
    if (!domain || !email) return;
    await this.listen80();
    if (!this.port80)
      throw new AppError('ACCESS_PORT80_BUSY', { params: { reason: this.port80Error ?? '' } });
    const pair = await this.acme.issue(domain, email, this.challenges);
    this.writeCert('domain', pair);
    if (!this.loadContext('domain')) throw new Error('certificado ilegível');
  }

  /** Corre um pedido de certificado em segundo plano; o estado vê-se em [status]. */
  private launch(which: 'tailscale' | 'domain', work: () => Promise<void>): void {
    const job = this.jobs[which];
    if (job.state === 'working') return;
    job.state = 'working';
    job.error = null;
    void work()
      .then(async () => {
        await this.listenHttps();
        job.state = 'ok';
      })
      .catch((err: unknown) => {
        job.state = 'error';
        job.error = err instanceof AppError ? err.message : describe(err);
        this.deps.log?.(`Falha no certificado (${which})`, err);
      });
  }

  /** Renova o que estiver perto de expirar (ou em falta). */
  async renew(now = Date.now()): Promise<void> {
    const s = this.settings;
    const due = (which: 'tailscale' | 'domain', days: number) => {
      const pair = readCert(this.files(which));
      const info = pair && certInfo(pair.cert);
      return !info || Date.parse(info.validTo) - now < days * 86_400_000;
    };
    if (s.tailscale && due('tailscale', RENEW_TAILSCALE_DAYS)) {
      this.launch('tailscale', () => this.issueTailscale());
    }
    if (s.domain && s.email && due('domain', RENEW_DOMAIN_DAYS)) {
      this.launch('domain', () => this.issueDomain());
    }
  }

  // ------------------------------------------------------------ o que o ecrã faz

  enableTailscale(): void {
    this.save({ tailscale: true });
    this.launch('tailscale', () => this.issueTailscale());
  }

  async disableTailscale(): Promise<void> {
    this.save({ tailscale: false });
    this.dropContext('tailscale');
    this.jobs.tailscale = { state: 'idle', error: null };
    await this.listenHttps();
  }

  async setDomain(input: { domain: string; email: string; publicOnly: boolean }): Promise<void> {
    const domain = input.domain.trim().toLowerCase().replace(/\.$/, '');
    if (!DOMAIN_RE.test(domain)) throw new AppError('ACCESS_DOMAIN_INVALID');
    if (domain.endsWith('.ts.net')) throw new AppError('ACCESS_DOMAIN_INVALID');
    const previous = this.settings.domain;
    if (previous && previous !== domain) this.dropContext('domain');
    this.save({ domain, email: input.email.trim(), domainPublicOnly: input.publicOnly });
    this.launch('domain', () => this.issueDomain());
  }

  setPublicOnly(publicOnly: boolean): void {
    this.save({ domainPublicOnly: publicOnly });
  }

  async removeDomain(): Promise<void> {
    this.dropContext('domain');
    this.save({ domain: null, email: null });
    this.jobs.domain = { state: 'idle', error: null };
    await this.close80();
    await this.listenHttps();
  }

  async setHttpsPort(port: number): Promise<void> {
    this.save({ httpsPort: port });
    await this.listenHttps();
  }

  /** Pedido feito pelo domínio público, que está "só para links públicos"? */
  isRestrictedHost(hostname: string, remoteAddress?: string): boolean {
    const s = this.settings;
    if (!s.domain || !s.domainPublicOnly) return false;
    // O Host é escrito por quem pede: sozinho não chega (bastava mandar outro nome ou o
    // IP). Quem vem da internet (IP público) fica SEMPRE só com os links públicos.
    if (remoteAddress !== undefined && !this.isLocalAddress(remoteAddress)) return true;
    return hostname.toLowerCase() === s.domain;
  }

  /**
   * Endereço da rede de casa: privado, ou um IPv6 global com o mesmo prefixo /64 do
   * servidor (em casa com IPv6, os aparelhos usam endereços globais desse prefixo).
   */
  private isLocalAddress(ip: string): boolean {
    if (isPrivateAddress(ip)) return true;
    const prefix = ipv6Prefix64(ip);
    return prefix !== null && this.localIpv6Prefixes().has(prefix);
  }

  /** Prefixos IPv6 da rede de casa (substituível nos testes). */
  localIpv6Prefixes: () => Set<string> = () => serverIpv6Prefixes();

  private hasCert(which: 'tailscale' | 'domain'): boolean {
    const pair = readCert(this.files(which));
    return Boolean(pair && certInfo(pair.cert));
  }

  /** Endereço para os links públicos: o domínio (se tiver certificado), senão a Tailscale. */
  publicUrl(tailscaleHost?: string | null): string | null {
    const s = this.settings;
    const suffix = s.httpsPort === 443 ? '' : `:${s.httpsPort}`;
    if (s.domain && this.hasCert('domain')) return `https://${s.domain}${suffix}`;
    if (s.tailscale && this.hasCert('tailscale')) {
      const name = tailscaleHost ?? certInfo(readCert(this.files('tailscale'))!.cert)?.names[0];
      if (name) return `https://${name}${suffix}`;
    }
    return null;
  }

  async status(): Promise<AccessStatus> {
    const s = this.settings;
    const ts = await this.tailscale.state();
    const cert = (which: 'tailscale' | 'domain') => {
      const pair = readCert(this.files(which));
      return (pair && certInfo(pair.cert)?.validTo) ?? null;
    };
    let resolvesTo: string[] = [];
    if (s.domain) {
      try {
        resolvesTo = await dns.resolve4(s.domain);
      } catch {
        resolvesTo = [];
      }
    }
    return {
      settings: s,
      https: { listening: this.httpsServer != null, port: s.httpsPort, error: this.httpsError },
      tailscale: { ...ts, ...this.jobs.tailscale, validTo: s.tailscale ? cert('tailscale') : null },
      domain: {
        ...this.jobs.domain,
        validTo: s.domain ? cert('domain') : null,
        port80: { listening: this.port80 != null, error: this.port80Error },
        resolvesTo,
      },
      publicUrl: this.publicUrl(ts.hostname),
    };
  }
}
