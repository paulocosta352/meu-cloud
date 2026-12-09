import { execFile } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { promisify } from 'node:util';
import { AppError } from '../../errors/app-error.ts';
import type { SettingsFile } from '../../config/settings-file.ts';

const run = promisify(execFile);

/** Manifesto publicado pelo CI (packaging/release-manifest.mjs). */
export interface UpdateManifest {
  schema: number;
  version: string;
  publishedAt: string;
  notes: string;
  assets: Record<string, { file: string; url: string; size: number; sha256: string }>;
}

/** Como o servidor foi instalado: diz que instalador usar (ou que não se atualiza sozinho). */
export type InstallKind = 'windows' | 'deb' | 'macos' | 'manual';

export interface UpdatesSettings {
  /** Instalar sozinho de madrugada (por defeito não: o admin carrega em Atualizar). */
  auto: boolean;
}

export interface UpdateStatus {
  currentVersion: string;
  latest: { version: string; publishedAt: string; notes: string } | null;
  updateAvailable: boolean;
  /** Este servidor sabe instalar sozinho (instalado por .exe, .deb ou .pkg). */
  canInstall: boolean;
  installKind: InstallKind;
  auto: boolean;
  checkedAt: string | null;
  state: 'idle' | 'checking' | 'downloading' | 'installing' | 'failed';
  error: string | null;
}

/** Chave pública Ed25519 (SPKI, DER base64) das versões oficiais. A privada só existe no CI. */
export const OFFICIAL_PUBLIC_KEY = 'MCowBQYDK2VwAyEAAE40AJYDYasbvp+WuQbtyVwREOm97WlB/6sudqSXgBQ=';
export const OFFICIAL_MANIFEST_URL =
  'https://github.com/paulocosta352/meu-cloud-releases/releases/latest/download/latest.json';

/** Compara versões x.y.z (o que vier depois de "-" é pré-versão, que conta como mais antiga). */
export function compareVersions(a: string, b: string): number {
  const parse = (v: string) => {
    const [main = '', pre] = v.replace(/^v/, '').split('-', 2);
    return { nums: main.split('.').map((n) => Number.parseInt(n, 10) || 0), pre };
  };
  const x = parse(a);
  const y = parse(b);
  for (let i = 0; i < 3; i++) {
    const d = (x.nums[i] ?? 0) - (y.nums[i] ?? 0);
    if (d !== 0) return Math.sign(d);
  }
  if (x.pre && !y.pre) return -1;
  if (!x.pre && y.pre) return 1;
  return (x.pre ?? '').localeCompare(y.pre ?? '');
}

/** Plataforma no manifesto (igual a platformOf em packaging/release-manifest.mjs). */
export function platformKey(kind: InstallKind, arch: string = process.arch): string | null {
  const a = arch === 'x64' ? 'x64' : arch === 'arm64' ? 'arm64' : null;
  if (!a) return null;
  if (kind === 'windows') return a === 'x64' ? 'windows-x64' : null;
  if (kind === 'deb') return `linux-deb-${a}`;
  if (kind === 'macos') return `macos-${a}`;
  return null;
}

/** Descobre como o servidor foi instalado, pelo sítio onde o Node incluído está. */
export function detectInstallKind(execPath: string = process.execPath): InstallKind {
  const exists = (p: string) => fs.existsSync(p);
  if (process.platform === 'win32') {
    const root = path.dirname(path.dirname(execPath)); // <app>\node\node.exe
    return exists(path.join(root, 'service', 'MeuCloudService.exe')) ? 'windows' : 'manual';
  }
  if (process.platform === 'linux') {
    return execPath.startsWith('/opt/meu-cloud/') && exists('/var/lib/dpkg/info/meu-cloud.list')
      ? 'deb'
      : 'manual';
  }
  if (process.platform === 'darwin') {
    return exists('/Library/LaunchDaemons/pt.meucloud.server.plist') ? 'macos' : 'manual';
  }
  return 'manual';
}

/** Versão a correr: o VERSION do pacote instalado; em desenvolvimento, o package.json. */
export function readCurrentVersion(backendDir: string = process.cwd()): string {
  for (const file of [path.join(backendDir, '..', '..', 'VERSION')]) {
    try {
      const v = fs.readFileSync(file, 'utf8').trim();
      if (v) return v;
    } catch {
      /* não instalado: segue */
    }
  }
  try {
    const pkg = JSON.parse(fs.readFileSync(path.join(backendDir, 'package.json'), 'utf8'));
    return String(pkg.version ?? '0.0.0');
  } catch {
    return '0.0.0';
  }
}

/**
 * Lança o instalador FORA do serviço: o instalador para e reinicia o serviço, o que mataria
 * este processo e os filhos dele (o instalador ficava a meio).
 */
export async function launchInstaller(kind: InstallKind, file: string): Promise<void> {
  if (kind === 'deb') {
    await run('systemd-run', [
      '--unit=meu-cloud-update',
      '--collect',
      '--quiet',
      '/usr/bin/env',
      'DEBIAN_FRONTEND=noninteractive',
      'dpkg',
      '-i',
      file,
    ]);
  } else if (kind === 'windows') {
    const task = 'MeuCloudUpdate';
    const cmd = `"${file}" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`;
    await run('schtasks', [
      '/Create',
      '/F',
      '/TN',
      task,
      '/SC',
      'ONCE',
      '/ST',
      '00:00',
      '/RU',
      'SYSTEM',
      '/RL',
      'HIGHEST',
      '/TR',
      cmd,
    ]);
    await run('schtasks', ['/Run', '/TN', task]);
  } else if (kind === 'macos') {
    await run('launchctl', ['remove', 'pt.meucloud.update']).catch(() => undefined);
    await run('launchctl', [
      'submit',
      '-l',
      'pt.meucloud.update',
      '--',
      '/usr/sbin/installer',
      '-pkg',
      file,
      '-target',
      '/',
    ]);
  } else {
    throw new AppError('UPDATE_NOT_SUPPORTED');
  }
}

export interface UpdatesServiceOptions {
  settings: SettingsFile;
  /** Pasta onde se descarrega o instalador (apagada e recriada em cada atualização). */
  downloadDir: string;
  manifestUrl?: string;
  publicKey?: string;
  currentVersion?: string;
  installKind?: InstallKind;
  arch?: string;
  fetch?: typeof fetch;
  launch?: (kind: InstallKind, file: string) => Promise<void>;
  now?: () => Date;
}

/**
 * Atualizações do servidor: lê o manifesto assinado do repositório público, confirma a
 * assinatura Ed25519 e o SHA-256 do instalador, e corre o instalador do sistema.
 * Por defeito só avisa; com `auto` instala sozinho de madrugada (04:00–05:00).
 */
export class UpdatesService {
  private readonly o: Required<Omit<UpdatesServiceOptions, 'settings' | 'downloadDir'>> &
    Pick<UpdatesServiceOptions, 'settings' | 'downloadDir'>;
  private latest: UpdateManifest | null = null;
  private checkedAt: Date | null = null;
  private state: UpdateStatus['state'] = 'idle';
  private error: string | null = null;

  constructor(options: UpdatesServiceOptions) {
    this.o = {
      manifestUrl: OFFICIAL_MANIFEST_URL,
      publicKey: OFFICIAL_PUBLIC_KEY,
      currentVersion: readCurrentVersion(),
      installKind: detectInstallKind(),
      arch: process.arch,
      fetch: globalThis.fetch,
      launch: launchInstaller,
      now: () => new Date(),
      ...options,
    };
  }

  get settings(): UpdatesSettings {
    return { auto: false, ...this.o.settings.read().updates };
  }

  setAuto(auto: boolean): UpdateStatus {
    this.o.settings.save({ updates: { ...this.settings, auto } });
    return this.status();
  }

  status(): UpdateStatus {
    const latest = this.latest;
    const updateAvailable =
      latest !== null && compareVersions(latest.version, this.o.currentVersion) > 0;
    return {
      currentVersion: this.o.currentVersion,
      latest: latest && {
        version: latest.version,
        publishedAt: latest.publishedAt,
        notes: latest.notes,
      },
      updateAvailable,
      canInstall: this.asset(latest) !== null,
      installKind: this.o.installKind,
      auto: this.settings.auto,
      checkedAt: this.checkedAt?.toISOString() ?? null,
      state: this.state,
      error: this.error,
    };
  }

  /** Descarrega e confirma o manifesto. Recusa tudo o que não venha assinado pela chave oficial. */
  async check(): Promise<UpdateStatus> {
    if (this.busy) return this.status();
    this.state = 'checking';
    try {
      const [json, sig] = await Promise.all([
        this.download(this.o.manifestUrl),
        this.download(`${this.o.manifestUrl}.sig`),
      ]);
      const key = crypto.createPublicKey({
        key: Buffer.from(this.o.publicKey, 'base64'),
        format: 'der',
        type: 'spki',
      });
      const ok = crypto.verify(null, json, key, Buffer.from(sig.toString('utf8').trim(), 'base64'));
      if (!ok) throw new AppError('UPDATE_BAD_SIGNATURE');
      const manifest = JSON.parse(json.toString('utf8')) as UpdateManifest;
      if (manifest.schema !== 1 || typeof manifest.version !== 'string') {
        throw new AppError('UPDATE_BAD_SIGNATURE');
      }
      this.latest = manifest;
      this.checkedAt = this.o.now();
      this.state = 'idle';
      this.error = null;
    } catch (err) {
      this.fail(err);
      throw err instanceof AppError ? err : new AppError('UPDATE_CHECK_FAILED');
    }
    return this.status();
  }

  /**
   * Descarrega o instalador do sistema, confirma o SHA-256 do manifesto assinado e lança-o.
   * Responde logo; o serviço reinicia sozinho quando o instalador acaba.
   */
  async install(): Promise<UpdateStatus> {
    if (this.busy) throw new AppError('UPDATE_IN_PROGRESS');
    if (!this.latest) await this.check();
    const status = this.status();
    if (!status.updateAvailable) throw new AppError('UPDATE_NONE');
    const asset = this.asset(this.latest);
    if (!asset) throw new AppError('UPDATE_NOT_SUPPORTED');

    this.state = 'downloading';
    this.error = null;
    try {
      const bytes = await this.download(asset.url);
      const hash = crypto.createHash('sha256').update(bytes).digest('hex');
      if (bytes.length !== asset.size || hash !== asset.sha256) {
        throw new AppError('UPDATE_BAD_SIGNATURE');
      }
      fs.rmSync(this.o.downloadDir, { recursive: true, force: true });
      fs.mkdirSync(this.o.downloadDir, { recursive: true, mode: 0o700 });
      // Só o nome do ficheiro (vem do manifesto assinado, mas nunca se confia num caminho).
      const file = path.join(this.o.downloadDir, path.basename(asset.file));
      fs.writeFileSync(file, bytes, { mode: 0o600 });
      this.state = 'installing';
      await this.o.launch(this.o.installKind, file);
    } catch (err) {
      this.fail(err);
      throw err instanceof AppError ? err : new AppError('UPDATE_INSTALL_FAILED');
    }
    return this.status();
  }

  /**
   * Chamado de hora a hora: procura versões uma vez por dia e, com `auto`, instala
   * entre as 04:00 e as 05:00 (hora do servidor). Nunca lança erros.
   */
  async tick(): Promise<void> {
    const now = this.o.now();
    const dayMs = 24 * 3_600_000;
    try {
      if (!this.checkedAt || now.getTime() - this.checkedAt.getTime() >= dayMs - 3_600_000) {
        await this.check();
      }
      if (this.settings.auto && now.getHours() === 4 && this.status().updateAvailable) {
        await this.install();
      }
    } catch {
      /* fica registado em state/error; tenta-se outra vez na próxima hora ou no próximo dia */
    }
  }

  private get busy(): boolean {
    return this.state === 'checking' || this.state === 'downloading' || this.state === 'installing';
  }

  private asset(manifest: UpdateManifest | null) {
    const key = platformKey(this.o.installKind, this.o.arch);
    return (key && manifest?.assets[key]) || null;
  }

  private fail(err: unknown): void {
    this.state = 'failed';
    this.error = err instanceof AppError ? err.code : String((err as Error)?.message ?? err);
  }

  private async download(url: string): Promise<Buffer> {
    const res = await this.o.fetch(url, {
      redirect: 'follow',
      headers: { 'User-Agent': 'meu-cloud-updater' },
      signal: AbortSignal.timeout(10 * 60_000),
    });
    if (!res.ok) throw new AppError('UPDATE_CHECK_FAILED');
    return Buffer.from(await res.arrayBuffer());
  }
}

export const DEFAULT_DOWNLOAD_DIR = (configDir: string) => path.join(configDir, 'updates');
