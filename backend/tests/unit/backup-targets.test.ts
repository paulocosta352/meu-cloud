import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { S3Client } from '@aws-sdk/client-s3';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  createTarget,
  fingerprint,
  FolderTarget,
  S3Target,
  SftpTarget,
} from '../../src/modules/backup/backup.targets.ts';

describe('FolderTarget', () => {
  let root: string;
  let target: FolderTarget;

  beforeEach(() => {
    root = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-target-'));
    target = new FolderTarget(root);
  });
  afterEach(() => fs.rmSync(root, { recursive: true, force: true }));

  it('guarda e lê um objeto', async () => {
    await target.put('config', Buffer.from('abc'));
    expect((await target.get('config'))?.toString()).toBe('abc');
  });

  it('cria as subpastas de nomes com "/"', async () => {
    await target.put('data/ab/ab12', Buffer.from('x'));
    expect(fs.existsSync(path.join(root, 'data', 'ab', 'ab12'))).toBe(true);
  });

  it('get de um objeto inexistente devolve null', async () => {
    expect(await target.get('data/zz/nada')).toBeNull();
  });

  it('put por cima substitui o conteúdo', async () => {
    await target.put('config', Buffer.from('um'));
    await target.put('config', Buffer.from('dois'));
    expect((await target.get('config'))?.toString()).toBe('dois');
  });

  it('não deixa ficheiros .tmp depois de escrever', async () => {
    await target.put('data/ab/x', Buffer.from('x'));
    await target.put('data/ab/x', Buffer.from('y'));
    const all = fs.readdirSync(root, { recursive: true }).map(String);
    expect(all.filter((n) => n.endsWith('.tmp'))).toEqual([]);
  });

  it('list devolve só os nomes com o prefixo, ordenados', async () => {
    await target.put('config', Buffer.from('c'));
    await target.put('snapshots/b', Buffer.from('b'));
    await target.put('snapshots/a', Buffer.from('a'));
    await target.put('data/ab/x', Buffer.from('x'));
    expect(await target.list('snapshots/')).toEqual(['snapshots/a', 'snapshots/b']);
    expect(await target.list('data/')).toEqual(['data/ab/x']);
  });

  it('list percorre as subpastas em profundidade', async () => {
    await target.put('data/ab/1', Buffer.from('1'));
    await target.put('data/cd/2', Buffer.from('2'));
    expect(await target.list('data/')).toEqual(['data/ab/1', 'data/cd/2']);
  });

  it('list de um prefixo sem nada devolve lista vazia', async () => {
    expect(await target.list('snapshots/')).toEqual([]);
  });

  it('list ignora os ficheiros .tmp', async () => {
    await target.put('snapshots/a', Buffer.from('a'));
    fs.writeFileSync(path.join(root, 'snapshots', 'b.1234.tmp'), 'meio');
    expect(await target.list('snapshots/')).toEqual(['snapshots/a']);
  });

  it('remove apaga o objeto', async () => {
    await target.put('config', Buffer.from('c'));
    await target.remove('config');
    expect(await target.get('config')).toBeNull();
  });

  it('remove de um objeto inexistente não dá erro', async () => {
    await expect(target.remove('nada')).resolves.toBeUndefined();
  });

  it('recusa nomes com ".."', async () => {
    await expect(target.put('../fora', Buffer.from('x'))).rejects.toThrow('nome inválido');
    await expect(target.get('data/../../fora')).rejects.toThrow('nome inválido');
    await expect(target.remove('../fora')).rejects.toThrow('nome inválido');
    expect(fs.existsSync(path.join(root, '..', 'fora'))).toBe(false);
  });

  it('recusa o nome da própria raiz', async () => {
    await expect(target.get('')).rejects.toThrow('nome inválido');
  });
});

describe('createTarget', () => {
  it('cria o tipo certo para cada kind', async () => {
    expect(createTarget('folder', { path: os.tmpdir() }, {})).toBeInstanceOf(FolderTarget);
    const s3 = createTarget(
      's3',
      { endpoint: '', region: 'eu', bucket: 'b', prefix: '' },
      { accessKeyId: 'a', secretAccessKey: 's' },
    );
    expect(s3).toBeInstanceOf(S3Target);
    await s3.close();
    expect(
      createTarget('sftp', { host: 'h', port: 22, username: 'u', path: '/x' }, {}),
    ).toBeInstanceOf(SftpTarget);
  });

  it('s3 sem credenciais usa strings vazias (não rebenta)', async () => {
    const s3 = createTarget('s3', { endpoint: '', region: '', bucket: 'b', prefix: '' }, {});
    expect(s3).toBeInstanceOf(S3Target);
    await s3.close();
  });
});

describe('S3Target (sem rede)', () => {
  let send: ReturnType<typeof vi.spyOn>;
  const make = (prefix: string) =>
    new S3Target(
      { endpoint: 'http://localhost:9', region: 'eu', bucket: 'cofre', prefix },
      { accessKeyId: 'a', secretAccessKey: 's' },
    );
  const inputOf = (call: number) =>
    (send.mock.calls[call]![0] as { input: Record<string, unknown> }).input;

  beforeEach(() => {
    send = vi.spyOn(S3Client.prototype, 'send') as never;
  });
  afterEach(() => vi.restoreAllMocks());

  it('put junta o prefixo à key e usa o bucket certo', async () => {
    send.mockResolvedValue({} as never);
    await make('meu/backup').put('data/ab/x', Buffer.from('x'));
    expect(inputOf(0)).toMatchObject({ Bucket: 'cofre', Key: 'meu/backup/data/ab/x' });
  });

  it('o prefixo ignora barras no início e no fim', async () => {
    send.mockResolvedValue({} as never);
    await make('/pasta/').put('config', Buffer.from('x'));
    expect(inputOf(0).Key).toBe('pasta/config');
  });

  it('sem prefixo a key é o próprio nome', async () => {
    send.mockResolvedValue({} as never);
    await make('').put('config', Buffer.from('x'));
    expect(inputOf(0).Key).toBe('config');
  });

  it('get devolve os bytes do objeto', async () => {
    send.mockResolvedValue({
      Body: { transformToByteArray: async () => new Uint8Array([1, 2, 3]) },
    } as never);
    const got = await make('p').get('config');
    expect([...got!]).toEqual([1, 2, 3]);
    expect(inputOf(0).Key).toBe('p/config');
  });

  it('get devolve null quando o objeto não existe (NoSuchKey)', async () => {
    send.mockRejectedValue(Object.assign(new Error('x'), { name: 'NoSuchKey' }) as never);
    expect(await make('p').get('config')).toBeNull();
  });

  it('get devolve null com HTTP 404', async () => {
    send.mockRejectedValue(
      Object.assign(new Error('x'), { $metadata: { httpStatusCode: 404 } }) as never,
    );
    expect(await make('p').get('config')).toBeNull();
  });

  it('get volta a lançar outros erros (ex.: acesso negado)', async () => {
    send.mockRejectedValue(Object.assign(new Error('negado'), { name: 'AccessDenied' }) as never);
    await expect(make('p').get('config')).rejects.toThrow('negado');
  });

  it('list tira o prefixo às keys e segue a paginação', async () => {
    send
      .mockResolvedValueOnce({
        Contents: [{ Key: 'p/snapshots/b' }],
        IsTruncated: true,
        NextContinuationToken: 'tok',
      } as never)
      .mockResolvedValueOnce({ Contents: [{ Key: 'p/snapshots/a' }] } as never);
    expect(await make('p').list('snapshots/')).toEqual(['snapshots/a', 'snapshots/b']);
    expect(send).toHaveBeenCalledTimes(2);
    expect(inputOf(1)).toMatchObject({ ContinuationToken: 'tok', Prefix: 'p/snapshots/' });
  });

  it('list sem resultados devolve lista vazia', async () => {
    send.mockResolvedValue({} as never);
    expect(await make('p').list('data/')).toEqual([]);
  });

  it('remove envia a key com o prefixo', async () => {
    send.mockResolvedValue({} as never);
    await make('p').remove('snapshots/a');
    expect(inputOf(0)).toMatchObject({ Bucket: 'cofre', Key: 'p/snapshots/a' });
  });

  it('exists diz true se o objeto existe e false se der erro', async () => {
    send.mockResolvedValueOnce({} as never).mockRejectedValueOnce(new Error('404') as never);
    const target = make('p');
    expect(await target.exists('config')).toBe(true);
    expect(await target.exists('config')).toBe(false);
  });
});

describe('SftpTarget e fingerprint (sem rede)', () => {
  it('fingerprint é o SHA-256 em base64 sem "="', () => {
    const fp = fingerprint(Buffer.from('chave'));
    expect(fp).not.toContain('=');
    expect(fp).toHaveLength(43);
    expect(fingerprint(Buffer.from('chave'))).toBe(fp);
    expect(fingerprint(Buffer.from('outra'))).not.toBe(fp);
  });

  it('close sem ter ligado não dá erro', async () => {
    const t = new SftpTarget({ host: 'h', port: 22, username: 'u', path: '/x' }, {});
    await expect(t.close()).resolves.toBeUndefined();
  });

  it('ainda não viu nenhuma chave do servidor', () => {
    const t = new SftpTarget({ host: 'h', port: 22, username: 'u', path: '/x' }, {});
    expect(t.seenHostKey).toBeNull();
  });
});
