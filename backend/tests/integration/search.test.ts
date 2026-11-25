import fs from 'node:fs';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { normalizeForSearch } from '../../src/modules/files/files.service.ts';
import { API, createTestApp, type TestContext, type TestUser } from '../helpers/test-app.ts';

describe('pesquisa', () => {
  let t: TestContext;
  let ana: TestUser;
  let rui: TestUser;

  beforeEach(async () => {
    t = await createTestApp();
    ana = await t.createUser('ana');
    rui = await t.createUser('rui');
  });
  afterEach(() => t.close());

  const anaDir = () => t.container.layout.userDir(ana.user.id);
  const write = (dir: string, rel: string) => {
    const full = path.join(dir, rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, 'x');
  };
  const search = (who: TestUser, query: string) =>
    t.app.inject({ url: `${API}/files/search?${query}`, headers: who.auth });
  const paths = (res: { json(): { entries: { path: string }[] } }) =>
    res.json().entries.map((e) => e.path);

  it('procura em todas as subpastas, sem distinguir maiúsculas', async () => {
    write(anaDir(), 'Praia.jpg');
    write(anaDir(), 'fotos/2024/praia-2.jpg');
    write(anaDir(), 'fotos/campo.jpg');
    const res = await search(ana, 'q=PRAIA');
    expect(res.statusCode).toBe(200);
    expect(paths(res)).toEqual(['Praia.jpg', 'fotos/2024/praia-2.jpg']);
    expect(res.json().truncated).toBe(false);
  });

  it('ignora acentos nos dois sentidos', async () => {
    write(anaDir(), 'Férias de verão.mp4');
    write(anaDir(), 'ferias.txt');
    expect(paths(await search(ana, 'q=ferias'))).toHaveLength(2);
    expect(paths(await search(ana, `q=${encodeURIComponent('FÉRIAS')}`))).toHaveLength(2);
  });

  it('todas as palavras têm de aparecer, por qualquer ordem', async () => {
    write(anaDir(), 'praia verao 2024.jpg');
    write(anaDir(), 'praia 2023.jpg');
    expect(paths(await search(ana, 'q=2024%20praia'))).toEqual(['praia verao 2024.jpg']);
  });

  it('encontra pastas também (com itemCount)', async () => {
    write(anaDir(), 'Documentos/a.txt');
    const res = await search(ana, 'q=docu');
    expect(res.json().entries).toEqual([
      expect.objectContaining({ path: 'Documentos', type: 'folder', itemCount: 1 }),
    ]);
  });

  it('só dentro da pasta indicada', async () => {
    write(anaDir(), 'a/relatorio.pdf');
    write(anaDir(), 'b/relatorio.pdf');
    expect(paths(await search(ana, 'path=b&q=relatorio'))).toEqual(['b/relatorio.pdf']);
  });

  it('os mais perto da pasta atual aparecem primeiro', async () => {
    write(anaDir(), 'x/y/z/nota.txt');
    write(anaDir(), 'nota.txt');
    expect(paths(await search(ana, 'q=nota'))).toEqual(['nota.txt', 'x/y/z/nota.txt']);
  });

  it('não mostra envios a meio (.part)', async () => {
    write(anaDir(), '.abc.part');
    expect(paths(await search(ana, 'q=part'))).toEqual([]);
  });

  it('cada um só procura no seu espaço; o partilhado é comum', async () => {
    write(anaDir(), 'segredo.txt');
    write(t.container.layout.sharedDir, 'segredo-partilhado.txt');
    expect(paths(await search(rui, 'q=segredo'))).toEqual([]);
    expect(paths(await search(rui, 'space=shared&q=segredo'))).toEqual(['segredo-partilhado.txt']);
  });

  it('limita o número de resultados e avisa que há mais', async () => {
    const { filesService } = t.container;
    for (let i = 0; i < 5; i++) write(anaDir(), `f${i}.txt`);
    const result = await filesService.search(
      { userId: ana.user.id, space: 'personal' },
      '',
      'f',
      3,
    );
    expect(result.entries).toHaveLength(3);
    expect(result.truncated).toBe(true);
  });

  it('validação: sem q -> 400; fuga de pasta -> 400; sem sessão -> 401', async () => {
    expect((await search(ana, '')).statusCode).toBe(400);
    expect((await search(ana, 'path=../..&q=a')).statusCode).toBe(400);
    const res = await t.app.inject({ url: `${API}/files/search?q=a` });
    expect(res.statusCode).toBe(401);
  });

  it('normalizeForSearch', () => {
    expect(normalizeForSearch('Ação Çé ÜBER')).toBe('acao ce uber');
  });
});
