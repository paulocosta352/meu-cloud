import crypto from 'node:crypto';
import { promisify } from 'node:util';

const scrypt = promisify(crypto.scrypt) as (
  password: string,
  salt: Buffer,
  keylen: number,
  options: crypto.ScryptOptions,
) => Promise<Buffer>;

/** Parâmetros do scrypt (password → chave). N alto = adivinhar a password sai caro. */
export const KDF = { N: 2 ** 17, r: 8, p: 1, maxmem: 256 * 1024 * 1024 } as const;

/** Cabeçalho de cada objeto encriptado: "MCB1" + nonce (12) + ... + tag (16). */
const MAGIC = Buffer.from('MCB1');
const NONCE = 12;
const TAG = 16;

/**
 * Encripta [data] com AES-256-GCM. O [name] do objeto entra nos dados autenticados: um
 * objeto copiado para outro nome (ex.: trocar dois blocos no destino) não se desencripta.
 */
export function seal(key: Buffer, name: string, data: Buffer): Buffer {
  const nonce = crypto.randomBytes(NONCE);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(Buffer.from(name, 'utf8'));
  const body = Buffer.concat([cipher.update(data), cipher.final()]);
  return Buffer.concat([MAGIC, nonce, body, cipher.getAuthTag()]);
}

/** Desencripta um objeto de [seal]. Lança se a chave, o nome ou os bytes não baterem certo. */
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

/** O ficheiro "config" na raiz do destino: tudo o que é preciso para abrir o backup com a password. */
export interface RepoConfig {
  version: 1;
  kdf: { N: number; r: number; p: number; salt: string };
  /** As chaves do backup, encriptadas com a chave da password (base64). */
  keys: string;
  createdAt: string;
}

/** As chaves do backup: uma para encriptar, outra para dar nome aos blocos. */
export interface RepoKeys {
  /** AES-256-GCM de todos os objetos. */
  data: Buffer;
  /** HMAC para o nome de cada bloco (assim o destino não sabe o hash do conteúdo). */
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

/** Cria chaves novas, guardadas encriptadas com a password. */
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

/** Abre as chaves com a password. `null` = password errada. */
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

/** Nome de um bloco: HMAC do conteúdo (blocos iguais têm o mesmo nome → guardam-se uma vez). */
export function chunkId(keys: RepoKeys, data: Buffer): string {
  return crypto.createHmac('sha256', keys.id).update(data).digest('hex');
}

// ------------------------------------------------- segredos guardados no servidor

/**
 * Os segredos dos destinos (password do backup, chaves S3, password SFTP) ficam na BD
 * encriptados com uma chave derivada do segredo do servidor. Protege a BD (e os backups dela)
 * de quem a copiar sem a pasta de configuração.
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
