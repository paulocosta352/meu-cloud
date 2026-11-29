import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { Readable } from 'node:stream';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { openDatabase, type Database } from '../../src/database/database.ts';
import type { AppError } from '../../src/errors/app-error.ts';
import { VaultService } from '../../src/modules/vault/vault.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';

describe('VaultService', () => {
  let tmp: string;
  let layout: StorageLayout;
  let db: Database;
  let service: VaultService;
  const MAX = 1000;

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-vault-'));
    layout = new StorageLayout(path.join(tmp, 'storage'), true);
    layout.initialize();
    db = openDatabase(':memory:');
    // A tabela vaults aponta para users(id): criam-se as pessoas usadas nos testes.
    for (const id of [1, 2, 9])
      db.prepare(
        "INSERT INTO users (id, username, password_hash, role) VALUES (?, ?, 'x', 'user')",
      ).run(id, `user${id}`);
    service = new VaultService(db, layout, MAX);
  });
  afterEach(() => {
    db.close();
    fs.rmSync(tmp, { recursive: true, force: true });
  });

  const vaultDir = (userId: number) => path.join(layout.root, 'vaults', String(userId));
  const body = (...parts: (string | Buffer)[]) => Readable.from(parts.map((p) => Buffer.from(p)));
  const errorCode = async (p: Promise<unknown>) => {
    try {
      await p;
    } catch (err) {
      return (err as AppError).code;
    }
    return null;
  };

  describe('meta', () => {
    it('devolve null quando não há cofre', () => {
      expect(service.getMeta(1)).toBeNull();
    });

    it('guarda e devolve os dados opacos do cofre', () => {
      const saved = service.setMeta(
        1,
        { salt: 'abc', iterations: 5 },
        new Date('2025-01-02T03:04:05Z'),
      );
      expect(saved).toEqual({
        meta: { salt: 'abc', iterations: 5 },
        updatedAt: '2025-01-02T03:04:05.000Z',
      });
      expect(service.getMeta(1)).toEqual(saved);
    });

    it('substitui os dados existentes em vez de duplicar', () => {
      service.setMeta(1, { v: 1 });
      service.setMeta(1, { v: 2 });
      expect(service.getMeta(1)!.meta).toEqual({ v: 2 });
      expect((db.prepare('SELECT COUNT(*) AS n FROM vaults').get() as { n: number }).n).toBe(1);
    });

    it('cada pessoa tem o seu cofre', () => {
      service.setMeta(1, { dono: 'ana' });
      service.setMeta(2, { dono: 'rui' });
      expect(service.getMeta(1)!.meta).toEqual({ dono: 'ana' });
      expect(service.getMeta(2)!.meta).toEqual({ dono: 'rui' });
    });
  });

  describe('putBlob', () => {
    it('guarda o bloco e devolve id e tamanho', async () => {
      service.setMeta(1, {});
      expect(await service.putBlob(1, 'abc', body('12345'))).toEqual({ id: 'abc', size: 5 });
      expect(fs.readFileSync(path.join(vaultDir(1), 'abc'), 'utf8')).toBe('12345');
    });

    it('junta vários pedaços do stream', async () => {
      service.setMeta(1, {});
      const res = await service.putBlob(1, 'abc', body('ab', 'cde'));
      expect(res.size).toBe(5);
      expect(fs.readFileSync(path.join(vaultDir(1), 'abc'), 'utf8')).toBe('abcde');
    });

    it('substitui um bloco que já existe', async () => {
      service.setMeta(1, {});
      await service.putBlob(1, 'abc', body('antigo'));
      await service.putBlob(1, 'abc', body('novo'));
      expect(fs.readFileSync(path.join(vaultDir(1), 'abc'), 'utf8')).toBe('novo');
    });

    it('aceita exatamente o tamanho máximo', async () => {
      service.setMeta(1, {});
      expect((await service.putBlob(1, 'abc', body(Buffer.alloc(MAX)))).size).toBe(MAX);
    });

    it('recusa acima do limite com FILE_TOO_LARGE e não deixa lixo', async () => {
      service.setMeta(1, {});
      const big = body(Buffer.alloc(MAX), Buffer.alloc(1));
      expect(await errorCode(service.putBlob(1, 'abc', big))).toBe('FILE_TOO_LARGE');
      expect(fs.readdirSync(vaultDir(1))).toEqual([]);
    });

    it('um envio recusado não estraga o bloco que já existia', async () => {
      service.setMeta(1, {});
      await service.putBlob(1, 'abc', body('bom'));
      await errorCode(service.putBlob(1, 'abc', body(Buffer.alloc(MAX + 1))));
      expect(fs.readFileSync(path.join(vaultDir(1), 'abc'), 'utf8')).toBe('bom');
    });

    it('sem cofre criado devolve VAULT_NOT_FOUND', async () => {
      expect(await errorCode(service.putBlob(1, 'abc', body('x')))).toBe('VAULT_NOT_FOUND');
      expect(fs.existsSync(vaultDir(1))).toBe(false);
    });

    it.each(['../fora', 'a/b', 'a b', '', 'a'.repeat(65), 'é'])(
      'recusa o id inválido %j com INVALID_NAME',
      async (id) => {
        service.setMeta(1, {});
        expect(await errorCode(service.putBlob(1, id, body('x')))).toBe('INVALID_NAME');
      },
    );

    it('aceita ids com letras, números, - e _ até 64 caracteres', async () => {
      service.setMeta(1, {});
      const id = `Ab1-_${'x'.repeat(59)}`;
      expect((await service.putBlob(1, id, body('x'))).id).toBe(id);
    });
  });

  describe('listBlobs, blobPath e deleteBlob', () => {
    beforeEach(() => {
      service.setMeta(1, {});
    });

    it('sem blocos (ou sem pasta) a lista é vazia', async () => {
      expect(await service.listBlobs(1)).toEqual([]);
    });

    it('lista id e tamanho de cada bloco, sem temporários', async () => {
      await service.putBlob(1, 'a', body('12'));
      await service.putBlob(1, 'b', body('123'));
      fs.writeFileSync(path.join(vaultDir(1), 'b.123.tmp'), 'lixo');
      const list = await service.listBlobs(1);
      expect(list.sort((x, y) => x.id.localeCompare(y.id))).toEqual([
        { id: 'a', size: 2 },
        { id: 'b', size: 3 },
      ]);
    });

    it('a lista de uma pessoa não inclui os blocos de outra', async () => {
      service.setMeta(2, {});
      await service.putBlob(1, 'a', body('x'));
      expect(await service.listBlobs(2)).toEqual([]);
    });

    it('blobPath devolve caminho, tamanho e data', async () => {
      await service.putBlob(1, 'a', body('1234'));
      const blob = await service.blobPath(1, 'a');
      expect(blob.size).toBe(4);
      expect(blob.path).toBe(path.join(vaultDir(1), 'a'));
      expect(blob.modifiedAt).toBeInstanceOf(Date);
    });

    it('blobPath de um bloco inexistente devolve FILE_NOT_FOUND', async () => {
      expect(await errorCode(service.blobPath(1, 'nada'))).toBe('FILE_NOT_FOUND');
    });

    it('blobPath de outra pessoa não encontra o bloco', async () => {
      await service.putBlob(1, 'a', body('x'));
      expect(await errorCode(service.blobPath(2, 'a'))).toBe('FILE_NOT_FOUND');
    });

    it('blobPath com id inválido devolve INVALID_NAME', async () => {
      expect(await errorCode(service.blobPath(1, '../x'))).toBe('INVALID_NAME');
    });

    it('deleteBlob apaga o bloco', async () => {
      await service.putBlob(1, 'a', body('x'));
      await service.deleteBlob(1, 'a');
      expect(await service.listBlobs(1)).toEqual([]);
    });

    it('deleteBlob de um bloco inexistente não falha', async () => {
      await expect(service.deleteBlob(1, 'nada')).resolves.toBeUndefined();
    });

    it('deleteBlob com id inválido devolve INVALID_NAME', async () => {
      expect(await errorCode(service.deleteBlob(1, '../x'))).toBe('INVALID_NAME');
    });
  });

  describe('destroy', () => {
    it('apaga os dados e os blocos do cofre', async () => {
      service.setMeta(1, {});
      await service.putBlob(1, 'a', body('x'));
      await service.destroy(1);
      expect(service.getMeta(1)).toBeNull();
      expect(fs.existsSync(vaultDir(1))).toBe(false);
    });

    it('não toca no cofre de outra pessoa', async () => {
      service.setMeta(1, {});
      service.setMeta(2, { fica: true });
      await service.putBlob(2, 'a', body('x'));
      await service.destroy(1);
      expect(service.getMeta(2)).not.toBeNull();
      expect(await service.listBlobs(2)).toHaveLength(1);
    });

    it('sem cofre não falha', async () => {
      await expect(service.destroy(9)).resolves.toBeUndefined();
    });
  });
});
