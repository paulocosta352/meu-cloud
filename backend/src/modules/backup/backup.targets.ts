import crypto from 'node:crypto';
import type fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  HeadObjectCommand,
  ListObjectsV2Command,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import SftpClient from 'ssh2-sftp-client';

/**
 * Um destino de backup: guarda objetos (bytes já encriptados) com nomes como "config",
 * "data/ab/ab12…" ou "snapshots/2026-…". As três implementações fazem o mesmo, cada uma no
 * seu sítio. Os nomes usam sempre "/".
 */
export interface BackupTarget {
  put(name: string, data: Buffer): Promise<void>;
  /** `null` se o objeto não existir. */
  get(name: string): Promise<Buffer | null>;
  /** Os nomes que começam por [prefix] (ex.: "snapshots/"). */
  list(prefix: string): Promise<string[]>;
  remove(name: string): Promise<void>;
  close(): Promise<void>;
}

export type TargetKind = 'folder' | 's3' | 'sftp';

export interface FolderSettings {
  path: string;
}

export interface S3Settings {
  /** Ex.: https://s3.eu-central-003.backblazeb2.com (vazio = AWS). */
  endpoint: string;
  region: string;
  bucket: string;
  /** Pasta dentro do bucket (pode ser vazia). */
  prefix: string;
}

export interface S3Secrets {
  accessKeyId: string;
  secretAccessKey: string;
}

export interface SftpSettings {
  host: string;
  port: number;
  username: string;
  path: string;
  /** Impressão digital da chave do servidor (SHA-256, base64), fixada na 1.ª ligação. */
  hostKey?: string;
}

export interface SftpSecrets {
  password?: string;
  privateKey?: string;
}

/** Cria o destino certo para o tipo. */
export function createTarget(
  kind: TargetKind,
  settings: FolderSettings | S3Settings | SftpSettings,
  secrets: Partial<S3Secrets & SftpSecrets>,
): BackupTarget {
  switch (kind) {
    case 'folder':
      return new FolderTarget((settings as FolderSettings).path);
    case 's3':
      return new S3Target(settings as S3Settings, {
        accessKeyId: secrets.accessKeyId ?? '',
        secretAccessKey: secrets.secretAccessKey ?? '',
      });
    case 'sftp':
      return new SftpTarget(settings as SftpSettings, secrets);
  }
}

// ---------------------------------------------------------------- pasta ou disco

export class FolderTarget implements BackupTarget {
  private readonly root: string;

  constructor(root: string) {
    this.root = path.resolve(root);
  }

  private file(name: string): string {
    const full = path.resolve(this.root, ...name.split('/'));
    if (!full.startsWith(this.root + path.sep)) throw new Error('nome inválido');
    return full;
  }

  async put(name: string, data: Buffer): Promise<void> {
    const file = this.file(name);
    await fsp.mkdir(path.dirname(file), { recursive: true });
    // Escreve ao lado e muda o nome: um corte a meio não deixa um objeto partido.
    const tmp = `${file}.${crypto.randomBytes(4).toString('hex')}.tmp`;
    await fsp.writeFile(tmp, data);
    await fsp.rename(tmp, file);
  }

  async get(name: string): Promise<Buffer | null> {
    try {
      return await fsp.readFile(this.file(name));
    } catch (err) {
      if ((err as NodeJS.ErrnoException).code === 'ENOENT') return null;
      throw err;
    }
  }

  async list(prefix: string): Promise<string[]> {
    const out: string[] = [];
    const walk = async (dir: string, rel: string) => {
      let entries: fs.Dirent[];
      try {
        entries = await fsp.readdir(dir, { withFileTypes: true });
      } catch {
        return;
      }
      for (const e of entries) {
        const name = rel ? `${rel}/${e.name}` : e.name;
        if (e.isDirectory()) await walk(path.join(dir, e.name), name);
        else if (e.isFile() && !e.name.endsWith('.tmp') && name.startsWith(prefix)) out.push(name);
      }
    };
    const top = prefix.split('/').slice(0, -1).join('/');
    await walk(top ? path.join(this.root, ...top.split('/')) : this.root, top);
    return out.sort();
  }

  async remove(name: string): Promise<void> {
    await fsp.rm(this.file(name), { force: true });
  }

  async close(): Promise<void> {}
}

// ---------------------------------------------------------------- S3 (B2, R2, Wasabi, AWS, MinIO)

export class S3Target implements BackupTarget {
  private readonly client: S3Client;
  private readonly settings: S3Settings;

  constructor(settings: S3Settings, secrets: S3Secrets) {
    this.settings = settings;
    this.client = new S3Client({
      region: settings.region || 'us-east-1',
      endpoint: settings.endpoint || undefined,
      // Com endpoint próprio (B2, R2, MinIO), o bucket vai no caminho: funciona em todos.
      forcePathStyle: Boolean(settings.endpoint),
      credentials: secrets,
    });
  }

  private key(name: string): string {
    const prefix = this.settings.prefix.replace(/^\/+|\/+$/g, '');
    return prefix ? `${prefix}/${name}` : name;
  }

  async put(name: string, data: Buffer): Promise<void> {
    await this.client.send(
      new PutObjectCommand({ Bucket: this.settings.bucket, Key: this.key(name), Body: data }),
    );
  }

  async get(name: string): Promise<Buffer | null> {
    try {
      const res = await this.client.send(
        new GetObjectCommand({ Bucket: this.settings.bucket, Key: this.key(name) }),
      );
      return Buffer.from(await res.Body!.transformToByteArray());
    } catch (err) {
      const e = err as { name?: string; $metadata?: { httpStatusCode?: number } };
      if (e.name === 'NoSuchKey' || e.$metadata?.httpStatusCode === 404) return null;
      throw err;
    }
  }

  async list(prefix: string): Promise<string[]> {
    const base = this.key('');
    const out: string[] = [];
    let token: string | undefined;
    do {
      const res = await this.client.send(
        new ListObjectsV2Command({
          Bucket: this.settings.bucket,
          Prefix: this.key(prefix),
          ContinuationToken: token,
        }),
      );
      for (const o of res.Contents ?? []) if (o.Key) out.push(o.Key.slice(base.length));
      token = res.IsTruncated ? res.NextContinuationToken : undefined;
    } while (token);
    return out.sort();
  }

  async remove(name: string): Promise<void> {
    await this.client.send(
      new DeleteObjectCommand({ Bucket: this.settings.bucket, Key: this.key(name) }),
    );
  }

  /** Só para confirmar que o bucket e as chaves funcionam. */
  async exists(name: string): Promise<boolean> {
    try {
      await this.client.send(
        new HeadObjectCommand({ Bucket: this.settings.bucket, Key: this.key(name) }),
      );
      return true;
    } catch {
      return false;
    }
  }

  async close(): Promise<void> {
    this.client.destroy();
  }
}

// ---------------------------------------------------------------- SFTP

/** Impressão digital de uma chave SSH (como o `ssh-keygen -lf`, sem o "SHA256:"). */
export function fingerprint(key: Buffer): string {
  return crypto.createHash('sha256').update(key).digest('base64').replace(/=+$/, '');
}

export class SftpTarget implements BackupTarget {
  private readonly client = new SftpClient();
  private connected: Promise<unknown> | null = null;
  private readonly settings: SftpSettings;
  private readonly secrets: SftpSecrets;
  /** A impressão digital vista na ligação (para fixar na 1.ª vez). */
  seenHostKey: string | null = null;

  constructor(settings: SftpSettings, secrets: SftpSecrets) {
    this.settings = settings;
    this.secrets = secrets;
  }

  private connect(): Promise<unknown> {
    this.connected ??= this.client.connect({
      host: this.settings.host,
      port: this.settings.port || 22,
      username: this.settings.username,
      password: this.secrets.password || undefined,
      privateKey: this.secrets.privateKey || undefined,
      readyTimeout: 20_000,
      // Sem isto, um servidor falso no meio podia receber o backup (encriptado) e a password.
      hostVerifier: (key: Buffer) => {
        this.seenHostKey = fingerprint(key);
        return !this.settings.hostKey || this.settings.hostKey === this.seenHostKey;
      },
    });
    return this.connected;
  }

  private file(name: string): string {
    if (name.split('/').some((p) => p === '..')) throw new Error('nome inválido');
    return path.posix.join(this.settings.path || '.', name);
  }

  async put(name: string, data: Buffer): Promise<void> {
    await this.connect();
    const file = this.file(name);
    await this.client.mkdir(path.posix.dirname(file), true);
    const tmp = `${file}.tmp`;
    await this.client.put(data, tmp);
    if (await this.client.exists(file)) await this.client.delete(file);
    await this.client.rename(tmp, file);
  }

  async get(name: string): Promise<Buffer | null> {
    await this.connect();
    const file = this.file(name);
    if (!(await this.client.exists(file))) return null;
    return (await this.client.get(file)) as Buffer;
  }

  async list(prefix: string): Promise<string[]> {
    await this.connect();
    const out: string[] = [];
    const walk = async (rel: string) => {
      const dir = this.file(rel || '.');
      if (!(await this.client.exists(dir))) return;
      for (const e of await this.client.list(dir)) {
        const name = rel ? `${rel}/${e.name}` : e.name;
        if (e.type === 'd') await walk(name);
        else if (e.type === '-' && !e.name.endsWith('.tmp') && name.startsWith(prefix))
          out.push(name);
      }
    };
    await walk(prefix.split('/').slice(0, -1).join('/'));
    return out.sort();
  }

  async remove(name: string): Promise<void> {
    await this.connect();
    const file = this.file(name);
    if (await this.client.exists(file)) await this.client.delete(file);
  }

  async close(): Promise<void> {
    if (this.connected) await this.client.end().catch(() => undefined);
  }
}
