import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

/** Reads an uncompressed (store) ZIP via the central directory: name -> content. */
function unzip(buf: Buffer): Map<string, string> {
  const files = new Map<string, string>();
  const end = buf.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
  expect(end).toBeGreaterThan(-1);
  let p = buf.readUInt32LE(end + 16); // start of the central directory
  const count = buf.readUInt16LE(end + 10);
  for (let i = 0; i < count; i++) {
    expect(buf.readUInt32LE(p)).toBe(0x02014b50);
    const size = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28);
    const extraLen = buf.readUInt16LE(p + 30);
    const commentLen = buf.readUInt16LE(p + 32);
    const local = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    const data = local + 30 + buf.readUInt16LE(local + 26) + buf.readUInt16LE(local + 28);
    files.set(name, buf.toString('utf8', data, data + size));
    p += 46 + nameLen + extraLen + commentLen;
  }
  return files;
}

describe('descarregar em ZIP', () => {
  let t: TestContext;
  let ana: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    const dir = t.container.layout.userDir(ana.user.id);
    for (const [rel, content] of [
      ['Férias/praia.jpg', 'foto'],
      ['Férias/2024/mar.txt', 'onda'],
      ['outra/praia.jpg', 'outra foto'],
      ['nota.txt', 'olá'],
    ]) {
      fs.mkdirSync(path.join(dir, path.dirname(rel!)), { recursive: true });
      fs.writeFileSync(path.join(dir, rel!), content!);
    }
    fs.mkdirSync(path.join(dir, 'Férias/vazia'));
    fs.writeFileSync(path.join(dir, 'Férias/envio.part'), 'a meio');
  });
  afterEach(() => t.close());

  const zip = (query: string, headers: object = ana.auth) =>
    t.app.inject({ method: 'GET', url: `${API}/files/zip?${query}`, headers: headers as never });

  it('uma pasta: tudo o que tem dentro, incluindo pastas vazias, sem envios a meio', async () => {
    const res = await zip(`paths=${encodeURIComponent('Férias')}`);
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toBe('application/zip');
    expect(res.headers['content-disposition']).toContain("filename*=UTF-8''F%C3%A9rias.zip");
    const files = unzip(res.rawPayload);
    expect([...files.keys()].sort()).toEqual([
      'Férias/',
      'Férias/2024/',
      'Férias/2024/mar.txt',
      'Férias/praia.jpg',
      'Férias/vazia/',
    ]);
    expect(files.get('Férias/2024/mar.txt')).toBe('onda');
  });

  it('vários itens: "meu-cloud.zip"; nomes repetidos ficam "nome (1)"', async () => {
    const res = await zip('paths=nota.txt&paths=Férias/praia.jpg&paths=outra/praia.jpg');
    expect(res.headers['content-disposition']).toContain('meu-cloud.zip');
    const files = unzip(res.rawPayload);
    expect(files.get('nota.txt')).toBe('olá');
    expect(files.get('praia.jpg')).toBe('foto');
    expect(files.get('praia.jpg (1)')).toBe('outra foto');
  });

  it('erros: não existe, raiz, ../, sem sessão', async () => {
    expect((await zip('paths=nada')).json().error.code).toBe('FILE_NOT_FOUND');
    expect((await zip('paths=.')).json().error.code).toBe('INVALID_PATH');
    expect((await zip('paths=../x')).json().error.code).toBe('INVALID_PATH');
    expect((await zip('paths=nota.txt', {})).statusCode).toBe(401);
  });

  describe('link assinado (web)', () => {
    const link = async (paths: string[]) =>
      (
        await t.app.inject({
          method: 'POST',
          url: `${API}/files/zip-link`,
          headers: ana.auth,
          payload: { paths },
        })
      ).json().access as string;

    it('serve para descarregar sem cabeçalho, só para os mesmos caminhos', async () => {
      const access = await link(['nota.txt', 'Férias']);
      const ok = await zip(`paths=nota.txt&paths=F%C3%A9rias&access=${access}`, {});
      expect(ok.statusCode).toBe(200);
      expect(unzip(ok.rawPayload).get('nota.txt')).toBe('olá');

      const other = await zip(`paths=nota.txt&access=${access}`, {});
      expect(other.statusCode).toBe(401);
      const otherSpace = await zip(
        `space=shared&paths=nota.txt&paths=F%C3%A9rias&access=${access}`,
        {},
      );
      expect(otherSpace.statusCode).toBe(401);
    });

    it('não serve como sessão nem para ficheiros soltos', async () => {
      const access = await link(['nota.txt']);
      const asFile = await t.app.inject({
        method: 'GET',
        url: `${API}/files/download?path=nota.txt&access=${access}`,
      });
      expect(asFile.statusCode).toBe(401);
      const asSession = await t.app.inject({
        method: 'GET',
        url: `${API}/files`,
        headers: { authorization: `Bearer ${access}` },
      });
      expect(asSession.statusCode).toBe(401);
    });
  });

  it('numa pasta partilhada (só ver) também dá', async () => {
    const rui = await t.createUser('rui');
    const share = (
      await t.app.inject({
        method: 'POST',
        url: `${API}/shares`,
        headers: ana.auth,
        payload: { path: 'Férias', username: 'rui' },
      })
    ).json().share;
    const res = await zip(`share=${share.id}&paths=2024`, rui.auth);
    expect(res.statusCode).toBe(200);
    expect(unzip(res.rawPayload).get('2024/mar.txt')).toBe('onda');
  });
});
