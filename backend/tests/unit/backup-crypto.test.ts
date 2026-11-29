import { describe, expect, it } from 'vitest';
import {
  chunkId,
  createRepoConfig,
  open,
  openSecret,
  seal,
  sealSecret,
  secretsKey,
  unlockRepo,
} from '../../src/modules/backup/backup.crypto.ts';

const KDF = { N: 1024, r: 8, p: 1 };
const key = Buffer.alloc(32, 7);

describe('seal / open', () => {
  it('desencripta o que encriptou', () => {
    const data = Buffer.from('olá, mundo');
    expect(open(key, 'data/ab/x', seal(key, 'data/ab/x', data)).equals(data)).toBe(true);
  });

  it('encripta dados vazios', () => {
    expect(open(key, 'n', seal(key, 'n', Buffer.alloc(0))).length).toBe(0);
  });

  it('o resultado não contém o texto original', () => {
    const sealed = seal(key, 'n', Buffer.from('segredo-muito-visivel'));
    expect(sealed.includes(Buffer.from('segredo-muito-visivel'))).toBe(false);
  });

  it('a mesma mensagem dá resultados diferentes (nonce aleatório)', () => {
    const a = seal(key, 'n', Buffer.from('x'));
    const b = seal(key, 'n', Buffer.from('x'));
    expect(a.equals(b)).toBe(false);
  });

  it('lança com outro nome (o nome entra nos dados autenticados)', () => {
    const sealed = seal(key, 'data/ab/um', Buffer.from('x'));
    expect(() => open(key, 'data/ab/outro', sealed)).toThrow();
  });

  it('lança com outra chave', () => {
    const sealed = seal(key, 'n', Buffer.from('x'));
    expect(() => open(Buffer.alloc(32, 9), 'n', sealed)).toThrow();
  });

  it('lança se um byte do conteúdo for alterado', () => {
    const sealed = seal(key, 'n', Buffer.from('conteudo importante'));
    sealed[20] = sealed[20]! ^ 0xff;
    expect(() => open(key, 'n', sealed)).toThrow();
  });

  it('lança se a etiqueta (tag) for alterada', () => {
    const sealed = seal(key, 'n', Buffer.from('x'));
    sealed[sealed.length - 1] = sealed[sealed.length - 1]! ^ 0x01;
    expect(() => open(key, 'n', sealed)).toThrow();
  });

  it('lança com o magic errado', () => {
    const sealed = seal(key, 'n', Buffer.from('x'));
    sealed.write('XXXX', 0);
    expect(() => open(key, 'n', sealed)).toThrow('inválido');
  });

  it('lança se o objeto for curto demais', () => {
    expect(() => open(key, 'n', Buffer.from('MCB1'))).toThrow('inválido');
    expect(() => open(key, 'n', Buffer.alloc(0))).toThrow('inválido');
  });
});

describe('createRepoConfig / unlockRepo', () => {
  it('abre as chaves com a password certa', async () => {
    const { config, keys } = await createRepoConfig('password-comprida', KDF);
    const unlocked = await unlockRepo(config, 'password-comprida');
    expect(unlocked?.data.equals(keys.data)).toBe(true);
    expect(unlocked?.id.equals(keys.id)).toBe(true);
  });

  it('devolve null com a password errada', async () => {
    const { config } = await createRepoConfig('password-comprida', KDF);
    expect(await unlockRepo(config, 'outra-password-1')).toBeNull();
  });

  it('devolve null se as chaves guardadas estiverem estragadas', async () => {
    const { config } = await createRepoConfig('password-comprida', KDF);
    expect(await unlockRepo({ ...config, keys: 'AAAA' }, 'password-comprida')).toBeNull();
  });

  it('a configuração guarda os parâmetros do KDF e não contém a password', async () => {
    const { config } = await createRepoConfig('password-comprida', KDF);
    expect(config.version).toBe(1);
    expect(config.kdf).toMatchObject(KDF);
    expect(JSON.stringify(config)).not.toContain('password-comprida');
  });

  it('cada backup novo tem chaves e sal diferentes', async () => {
    const a = await createRepoConfig('password-comprida', KDF);
    const b = await createRepoConfig('password-comprida', KDF);
    expect(a.keys.data.equals(b.keys.data)).toBe(false);
    expect(a.config.kdf.salt).not.toBe(b.config.kdf.salt);
  });

  it('trata a mesma password em Unicode normalizado (NFC) como igual', async () => {
    const { config } = await createRepoConfig('pass-é-longa-ok', KDF);
    expect(await unlockRepo(config, 'pass-é-longa-ok')).not.toBeNull();
  });
});

describe('chunkId', () => {
  it('é determinístico para a mesma chave e conteúdo', async () => {
    const { keys } = await createRepoConfig('password-comprida', KDF);
    expect(chunkId(keys, Buffer.from('abc'))).toBe(chunkId(keys, Buffer.from('abc')));
  });

  it('muda com o conteúdo', async () => {
    const { keys } = await createRepoConfig('password-comprida', KDF);
    expect(chunkId(keys, Buffer.from('abc'))).not.toBe(chunkId(keys, Buffer.from('abd')));
  });

  it('muda com outra chave', async () => {
    const a = await createRepoConfig('password-comprida', KDF);
    const b = await createRepoConfig('password-comprida', KDF);
    expect(chunkId(a.keys, Buffer.from('abc'))).not.toBe(chunkId(b.keys, Buffer.from('abc')));
  });

  it('é um hash hexadecimal de 64 caracteres', async () => {
    const { keys } = await createRepoConfig('password-comprida', KDF);
    expect(chunkId(keys, Buffer.alloc(0))).toMatch(/^[0-9a-f]{64}$/);
  });
});

describe('segredos guardados no servidor', () => {
  it('secretsKey é determinística e depende do segredo do servidor', () => {
    expect(secretsKey('um').equals(secretsKey('um'))).toBe(true);
    expect(secretsKey('um').equals(secretsKey('dois'))).toBe(false);
    expect(secretsKey('um').length).toBe(32);
  });

  it('sealSecret / openSecret fazem a viagem de ida e volta', () => {
    const k = secretsKey('um');
    const value = { password: 'p', target: { accessKeyId: 'a' } };
    expect(openSecret(k, sealSecret(k, value))).toEqual(value);
  });

  it('o segredo encriptado não mostra o valor em claro', () => {
    const k = secretsKey('um');
    const sealed = sealSecret(k, { password: 'password-visivel' });
    expect(sealed).not.toContain('password-visivel');
    expect(Buffer.from(sealed, 'base64').includes(Buffer.from('password-visivel'))).toBe(false);
  });

  it('openSecret lança com o segredo de outro servidor', () => {
    const sealed = sealSecret(secretsKey('um'), { a: 1 });
    expect(() => openSecret(secretsKey('dois'), sealed)).toThrow();
  });
});
