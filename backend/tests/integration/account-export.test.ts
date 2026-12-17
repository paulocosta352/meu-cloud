import fs from 'node:fs';
import path from 'node:path';
import JSZip from 'jszip';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('exportar os dados da conta', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
    const root = await t.container.layout.spaceRoot('personal', ana.user.id);
    fs.mkdirSync(path.join(root, 'fotos'), { recursive: true });
    fs.writeFileSync(path.join(root, 'nota.txt'), 'olá');
    fs.writeFileSync(path.join(root, 'fotos', 'praia.jpg'), Buffer.from([1, 2, 3]));
    fs.writeFileSync(path.join(root, 'a-enviar.bin.part'), 'meio');
    const other = await t.container.layout.spaceRoot('personal', rui.user.id);
    fs.writeFileSync(path.join(other, 'segredo-do-rui.txt'), 'não é da ana');
  });
  afterEach(() => t.close());

  const link = (who: TestUser) =>
    t.app.inject({ method: 'POST', url: `${API}/auth/export-link`, headers: who.auth });
  const download = async (who: TestUser) => {
    const access = (await link(who)).json().access as string;
    return t.app.inject({ url: `${API}/auth/export?access=${encodeURIComponent(access)}` });
  };

  it('o ZIP tem a conta, os ficheiros pessoais e o leia-me; nada de outras contas', async () => {
    const res = await download(ana);
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toBe('application/zip');
    expect(res.headers['content-disposition']).toContain('meu-cloud-ana-');
    const zip = await JSZip.loadAsync(res.rawPayload);
    const names = Object.keys(zip.files);
    expect(names).toEqual(
      expect.arrayContaining([
        'LEIA-ME.txt',
        'conta.json',
        'links.json',
        'partilhas.json',
        'favoritos.json',
        'pedidos.json',
        'ficheiros/nota.txt',
        'ficheiros/fotos/praia.jpg',
      ]),
    );
    expect(names.some((n) => n.endsWith('.part'))).toBe(false);
    expect(names.some((n) => n.includes('segredo-do-rui'))).toBe(false);
    expect(await zip.file('ficheiros/nota.txt')!.async('string')).toBe('olá');
    const conta = JSON.parse(await zip.file('conta.json')!.async('string'));
    expect(conta.username).toBe('ana');
    expect(conta).not.toHaveProperty('passwordHash');
  });

  it('os links vão sem o endereço secreto', async () => {
    await t.app.inject({
      method: 'POST',
      url: `${API}/links`,
      headers: ana.auth,
      payload: { space: 'personal', path: 'nota.txt' },
    });
    const zip = await JSZip.loadAsync((await download(ana)).rawPayload);
    const links = JSON.parse(await zip.file('links.json')!.async('string'));
    expect(links).toHaveLength(1);
    expect(links[0]).not.toHaveProperty('token');
    expect(links[0]).not.toHaveProperty('url');
  });

  it('inclui o Cofre tal como está (encriptado)', async () => {
    await t.app.inject({
      method: 'PUT',
      url: `${API}/vault`,
      headers: ana.auth,
      payload: { meta: { salt: 'x' } },
    });
    await t.app.inject({
      method: 'PUT',
      url: `${API}/vault/blobs/bloco1`,
      headers: { ...ana.auth, 'content-type': 'application/octet-stream' },
      payload: Buffer.from([9, 9, 9]),
    });
    const zip = await JSZip.loadAsync((await download(ana)).rawPayload);
    expect(JSON.parse(await zip.file('cofre/meta.json')!.async('string')).meta).toEqual({
      salt: 'x',
    });
    expect([...(await zip.file('cofre/bloco1')!.async('uint8array'))]).toEqual([9, 9, 9]);
  });

  it('sem sessão não há link; o link só serve para a exportação', async () => {
    const none = await t.app.inject({ method: 'POST', url: `${API}/auth/export-link` });
    expect(none.statusCode).toBe(401);
    const access = (await link(ana)).json().access as string;
    const me = await t.app.inject({ url: `${API}/auth/me?access=${access}` });
    expect(me.statusCode).toBe(401);
    const asSession = await t.app.inject({
      url: `${API}/auth/me`,
      headers: { authorization: `Bearer ${access}` },
    });
    expect(asSession.statusCode).toBe(401);
    const zip = await t.app.inject({
      url: `${API}/files/zip?space=personal&paths=nota.txt&access=${access}`,
    });
    expect(zip.statusCode).toBe(401);
  });

  it('um link de um ficheiro não descarrega a exportação da conta', async () => {
    const file = await t.app.inject({
      method: 'POST',
      url: `${API}/files/link?space=personal&path=nota.txt`,
      headers: ana.auth,
    });
    expect(file.statusCode).toBe(200);
    const access = encodeURIComponent(file.json().access as string);
    // Even when the link's space and path are repeated, the export rejects it.
    const res = await t.app.inject({
      url: `${API}/auth/export?access=${access}&space=personal&path=nota.txt`,
    });
    expect(res.statusCode).toBe(401);
  });

  it('o link diz o tamanho aproximado (ficheiros pessoais + Cofre)', async () => {
    const res = await link(ana);
    expect(res.statusCode).toBe(200);
    // nota.txt ("olá" is 4 bytes in UTF-8) + praia.jpg (3) + the .part (4)
    expect(res.json().estimatedBytes).toBeGreaterThanOrEqual(7);
    expect(res.json().estimatedBytes).toBeLessThan(100);
  });
});
