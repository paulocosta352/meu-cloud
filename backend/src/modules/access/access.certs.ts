import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import { promisify } from 'node:util';
import acme from 'acme-client';

const run = promisify(execFile);

/** Corre um programa e devolve o que escreveu. Interface para os testes poderem fingir. */
export type Runner = (cmd: string, args: string[]) => Promise<{ stdout: string; stderr: string }>;

export const systemRunner: Runner = (cmd, args) =>
  run(cmd, args, { timeout: 120_000, windowsHide: true });

/** Datas e nomes de um certificado PEM. `null` se não se conseguir ler. */
export function certInfo(pem: string): { validTo: string; names: string[] } | null {
  try {
    const x = new crypto.X509Certificate(pem);
    const names = (x.subjectAltName ?? '')
      .split(',')
      .map((s) => s.trim())
      .filter((s) => s.startsWith('DNS:'))
      .map((s) => s.slice(4));
    return { validTo: new Date(x.validTo).toISOString(), names };
  } catch {
    return null;
  }
}

/** Um certificado e a chave dele, em ficheiros. */
export interface CertFiles {
  cert: string;
  key: string;
}

export function readCert(files: CertFiles): { cert: string; key: string } | null {
  try {
    return { cert: fs.readFileSync(files.cert, 'utf8'), key: fs.readFileSync(files.key, 'utf8') };
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- Tailscale

export interface TailscaleState {
  installed: boolean;
  /** "Running" quando está ligado. */
  backendState: string | null;
  /** Nome desta máquina na Tailscale (ex.: servidor.tailxxxx.ts.net). */
  hostname: string | null;
  /** Se o HTTPS está ligado na consola da Tailscale (há domínios para certificados). */
  httpsEnabled: boolean;
}

/** Programa da Tailscale (no Windows nem sempre está no PATH). */
function tailscaleCommands(platform: NodeJS.Platform): string[] {
  if (platform === 'win32') return ['tailscale', 'C:\\Program Files\\Tailscale\\tailscale.exe'];
  if (platform === 'darwin') {
    return ['tailscale', '/Applications/Tailscale.app/Contents/MacOS/Tailscale'];
  }
  return ['tailscale'];
}

export class Tailscale {
  private readonly runner: Runner;
  private readonly platform: NodeJS.Platform;

  constructor(runner: Runner = systemRunner, platform: NodeJS.Platform = process.platform) {
    this.runner = runner;
    this.platform = platform;
  }

  private async exec(args: string[]): Promise<{ stdout: string; stderr: string }> {
    let last: unknown;
    for (const cmd of tailscaleCommands(this.platform)) {
      try {
        return await this.runner(cmd, args);
      } catch (err) {
        last = err;
        if ((err as NodeJS.ErrnoException).code !== 'ENOENT') throw err;
      }
    }
    throw last;
  }

  async state(): Promise<TailscaleState> {
    try {
      const { stdout } = await this.exec(['status', '--json']);
      const data = JSON.parse(stdout) as {
        BackendState?: string;
        Self?: { DNSName?: string };
        CertDomains?: string[] | null;
      };
      const hostname = data.Self?.DNSName?.replace(/\.$/, '') || null;
      return {
        installed: true,
        backendState: data.BackendState ?? null,
        hostname,
        httpsEnabled: (data.CertDomains ?? []).length > 0,
      };
    } catch (err) {
      const missing = (err as NodeJS.ErrnoException).code === 'ENOENT';
      return { installed: !missing, backendState: null, hostname: null, httpsEnabled: false };
    }
  }

  /** Pede (ou renova) o certificado desta máquina e grava-o em [files]. */
  async issue(hostname: string, files: CertFiles): Promise<void> {
    await this.exec(['cert', '--cert-file', files.cert, '--key-file', files.key, hostname]);
  }
}

// ---------------------------------------------------------------- Let's Encrypt (ACME)

/** Respostas aos desafios HTTP-01 (servidas na porta 80 em /.well-known/acme-challenge/). */
export type Challenges = Map<string, string>;

export interface AcmeIssuer {
  issue(
    domain: string,
    email: string,
    challenges: Challenges,
  ): Promise<{ cert: string; key: string }>;
}

/**
 * Pede um certificado à Let's Encrypt: prova que o domínio é nosso respondendo a um desafio
 * em http://<domínio>/.well-known/acme-challenge/<token> (por isso a porta 80 tem de chegar
 * cá a partir da internet). A conta ACME fica guardada para as renovações.
 */
export class LetsEncrypt implements AcmeIssuer {
  private readonly accountKeyFile: string;
  private readonly directoryUrl: string;

  constructor(accountKeyFile: string, staging = false) {
    this.accountKeyFile = accountKeyFile;
    this.directoryUrl = staging
      ? acme.directory.letsencrypt.staging
      : acme.directory.letsencrypt.production;
  }

  private async accountKey(): Promise<Buffer> {
    try {
      return fs.readFileSync(this.accountKeyFile);
    } catch {
      const key = await acme.crypto.createPrivateKey();
      fs.writeFileSync(this.accountKeyFile, key, { mode: 0o600 });
      return key;
    }
  }

  async issue(domain: string, email: string, challenges: Challenges) {
    const client = new acme.Client({
      directoryUrl: this.directoryUrl,
      accountKey: await this.accountKey(),
    });
    const [key, csr] = await acme.crypto.createCsr({ commonName: domain });
    const cert = await client.auto({
      csr,
      email,
      termsOfServiceAgreed: true,
      challengePriority: ['http-01'],
      challengeCreateFn: async (_authz, challenge, keyAuthorization) => {
        challenges.set(challenge.token, keyAuthorization);
      },
      challengeRemoveFn: async (_authz, challenge) => {
        challenges.delete(challenge.token);
      },
    });
    return { cert, key: key.toString() };
  }
}
