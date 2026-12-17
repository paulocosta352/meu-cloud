import crypto from 'node:crypto';
import { promisify } from 'node:util';

const scrypt = promisify(crypto.scrypt) as (
  password: string,
  salt: Buffer,
  keylen: number,
  options: crypto.ScryptOptions,
) => Promise<Buffer>;

/** scrypt parameters (password → key). High N = guessing the password is expensive. */
export const KDF = { N: 2 ** 17, r: 8, p: 1, maxmem: 256 * 1024 * 1024 } as const;

/** Header of each encrypted object: "MCB1" + nonce (12) + ... + tag (16). */
const MAGIC = Buffer.from('MCB1');
const NONCE = 12;
const TAG = 16;

/**
 * Encrypts [data] with AES-256-GCM. The object's [name] is part of the authenticated data: an
 * object copied to another name (e.g. swapping two chunks at the destination) won't decrypt.
 */
export function seal(key: Buffer, name: string, data: Buffer): Buffer {
  const nonce = crypto.randomBytes(NONCE);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(Buffer.from(name, 'utf8'));
  const body = Buffer.concat([cipher.update(data), cipher.final()]);
  return Buffer.concat([MAGIC, nonce, body, cipher.getAuthTag()]);
}

/** Decrypts an object from [seal]. Throws if the key, name or bytes don't match. */
export function open(key: Buffer, name: string, sealed: Buffer): Buffer {
  if (sealed.length < MAGIC.length + NONCE + TAG || !sealed.subarray(0, 4).equals(MAGIC)) {
    throw new Error('objeto do backup inválido');
  }
  const nonce = sealed.subarray(4, 4 + NONCE);
  const tag = sealed.subarray(sealed.length - TAG);
  const decipher = crypto.createDecipheriv('aes-256-gcm', key, nonce);
  decipher.setAAD(Buffer.from(name, 'utf8'));
  decipher.setAuthTag(tag);
  return Buffer.concat([
    decipher.update(sealed.subarray(4 + NONCE, sealed.length - TAG)),
    decipher.final(),
  ]);
}

/** The "config" file at the destination root: everything needed to open the backup with the password. */
export interface RepoConfig {
  version: 1;
  kdf: { N: number; r: number; p: number; salt: string };
  /** The backup keys, encrypted with the password-derived key (base64). */
  keys: string;
  createdAt: string;
}

/** The backup keys: one for encryption, another for naming chunks. */
export interface RepoKeys {
  /** AES-256-GCM for every object. */
  data: Buffer;
  /** HMAC for each chunk's name (so the destination doesn't learn the content hash). */
  id: Buffer;
}

async function passwordKey(password: string, kdf: RepoConfig['kdf']): Promise<Buffer> {
  return scrypt(password.normalize('NFC'), Buffer.from(kdf.salt, 'base64'), 32, {
    N: kdf.N,
    r: kdf.r,
    p: kdf.p,
    maxmem: KDF.maxmem,
  });
}

/** Creates new keys, stored encrypted with the password. */
export async function createRepoConfig(
  password: string,
  kdf: Pick<RepoConfig['kdf'], 'N' | 'r' | 'p'> = KDF,
): Promise<{ config: RepoConfig; keys: RepoKeys }> {
  const keys = { data: crypto.randomBytes(32), id: crypto.randomBytes(32) };
  const full = { N: kdf.N, r: kdf.r, p: kdf.p, salt: crypto.randomBytes(16).toString('base64') };
  const wrapped = seal(
    await passwordKey(password, full),
    'keys',
    Buffer.concat([keys.data, keys.id]),
  );
  return {
    config: {
      version: 1,
      kdf: full,
      keys: wrapped.toString('base64'),
      createdAt: new Date().toISOString(),
    },
    keys,
  };
}

/** Opens the keys with the password. `null` = wrong password. */
export async function unlockRepo(config: RepoConfig, password: string): Promise<RepoKeys | null> {
  try {
    const raw = open(
      await passwordKey(password, config.kdf),
      'keys',
      Buffer.from(config.keys, 'base64'),
    );
    return { data: raw.subarray(0, 32), id: raw.subarray(32, 64) };
  } catch {
    return null;
  }
}

/** A chunk's name: HMAC of its content (identical chunks share a name → stored once). */
export function chunkId(keys: RepoKeys, data: Buffer): string {
  return crypto.createHmac('sha256', keys.id).update(data).digest('hex');
}

// ------------------------------------------------- secrets stored on the server

/**
 * Destination secrets (backup password, S3 keys, SFTP password) are stored in the DB
 * encrypted with a key derived from the server secret. Protects the DB (and its backups)
 * from anyone who copies it without the config folder.
 */
export function secretsKey(serverSecret: string): Buffer {
  return Buffer.from(crypto.hkdfSync('sha256', serverSecret, 'meu-cloud', 'backup-secrets', 32));
}

export function sealSecret(key: Buffer, value: unknown): string {
  return seal(key, 'secret', Buffer.from(JSON.stringify(value), 'utf8')).toString('base64');
}

export function openSecret<T>(key: Buffer, sealed: string): T {
  return JSON.parse(open(key, 'secret', Buffer.from(sealed, 'base64')).toString('utf8')) as T;
}
