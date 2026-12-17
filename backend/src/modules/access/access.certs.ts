import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import { promisify } from 'node:util';
import acme from 'acme-client';

const run = promisify(execFile);

/** Runs a program and returns its output. An interface so tests can fake it. */
export type Runner = (cmd: string, args: string[]) => Promise<{ stdout: string; stderr: string }>;

export const systemRunner: Runner = (cmd, args) =>
  run(cmd, args, { timeout: 120_000, windowsHide: true });

/** Dates and names of a PEM certificate. `null` if it can't be read. */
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

/** A certificate and its key, in files. */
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
  /** "Running" when connected. */
  backendState: string | null;
  /** This machine's Tailscale name (e.g. servidor.tailxxxx.ts.net). */
  hostname: string | null;
  /** Whether HTTPS is enabled in the Tailscale console (certificate domains exist). */
  httpsEnabled: boolean;
}

/** Tailscale binary (on Windows it isn't always on the PATH). */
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

  /** Requests (or renews) this machine's certificate and writes it to [files]. */
  async issue(hostname: string, files: CertFiles): Promise<void> {
    await this.exec(['cert', '--cert-file', files.cert, '--key-file', files.key, hostname]);
  }
}

// ---------------------------------------------------------------- Let's Encrypt (ACME)

/** Answers to HTTP-01 challenges (served on port 80 at /.well-known/acme-challenge/). */
export type Challenges = Map<string, string>;

export interface AcmeIssuer {
  issue(
    domain: string,
    email: string,
    challenges: Challenges,
  ): Promise<{ cert: string; key: string }>;
}

/**
 * Requests a certificate from Let's Encrypt: proves we own the domain by answering a challenge
 * at http://<domain>/.well-known/acme-challenge/<token> (so port 80 must be reachable
 * from the internet). The ACME account is kept for renewals.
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
