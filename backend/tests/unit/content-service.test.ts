import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { openDatabase, type Database } from '../../src/database/database.ts';
import {
  ContentSearchService,
  extractText,
  isSearchable,
  toFtsQuery,
  type ContentStatus,
} from '../../src/modules/content/content.service.ts';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';
import { makeDocx, makePdf } from '../helpers/documents.ts';

describe('isSearchable', () => {
  it('aceita texto, PDF e Word, sem distinguir maiúsculas', () => {
    for (const n of ['a.txt', 'a.md', 'a.csv', 'a.html', 'a.PDF', 'a.DocX', 'a.json'])
      expect(isSearchable(n), n).toBe(true);
  });

  it('recusa imagens, vídeos, ficheiros sem extensão e o antigo .doc', () => {
    for (const n of ['a.jpg', 'a.mp4', 'LEIAME', 'a.doc', 'a.txt.part'])
      expect(isSearchable(n), n).toBe(false);
  });
});

describe('toFtsQuery', () => {
  it('põe cada palavra entre aspas, com * para prefixo', () => {
    expect(toFtsQuery('relatorio anual')).toBe('"relatorio"* "anual"*');
  });

  it('remove aspas, asteriscos, parênteses, dois pontos e circunflexos', () => {
    expect(toFtsQuery('"ola" (mundo)* a:b ^c')).toBe('"ola"* "mundo"* "ab"* "c"*');
  });

  it('devolve null quando não sobra nada', () => {
    expect(toFtsQuery('')).toBeNull();
    expect(toFtsQuery('   ')).toBeNull();
    expect(toFtsQuery('"" * ()')).toBeNull();
  });

  it('usa no máximo 10 palavras', () => {
    const q = Array.from({ length: 15 }, (_, i) => `p${i}`).join(' ');
    expect(toFtsQuery(q)!.split(' ')).toHaveLength(10);
  });

  it('palavras como OR e NOT ficam entre aspas (não são operadores)', () => {
    expect(toFtsQuery('a OR NOT b')).toBe('"a"* "OR"* "NOT"* "b"*');
  });
});

describe('extractText', () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-content-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it.each(['txt', 'md', 'csv'])('lê o texto de um .%s tal como está', async (ext) => {
    const f = path.join(dir, `a.${ext}`);
    fs.writeFileSync(f, 'olá, mundo\nsegunda linha');
    expect(await extractText(f)).toBe('olá, mundo\nsegunda linha');
  });

  it('tira as etiquetas de um ficheiro html', async () => {
    const f = path.join(dir, 'a.html');
    fs.writeFileSync(f, '<html><body><h1>Título</h1><p>corpo</p></body></html>');
    const text = await extractText(f);
    expect(text).toContain('Título');
    expect(text).toContain('corpo');
    expect(text).not.toContain('<');
  });

  it('tira as etiquetas de um ficheiro .htm', async () => {
    const f = path.join(dir, 'a.htm');
    fs.writeFileSync(f, '<b>negrito</b>');
    expect((await extractText(f)).trim()).toBe('negrito');
  });

  it('lê o texto de um PDF', async () => {
    const f = path.join(dir, 'a.pdf');
    fs.writeFileSync(f, makePdf('Contrato de arrendamento'));
    expect(await extractText(f)).toContain('Contrato de arrendamento');
  });

  it('lê o texto de um documento Word (.docx)', async () => {
    const f = path.join(dir, 'a.docx');
    await makeDocx(f, 'Proposta comercial');
    expect(await extractText(f)).toContain('Proposta comercial');
  });

  it('devolve vazio com um PDF estragado', async () => {
    const f = path.join(dir, 'a.pdf');
    fs.writeFileSync(f, 'isto não é um pdf');
    expect(await extractText(f)).toBe('');
  });

  it('devolve vazio com um .docx estragado', async () => {
    const f = path.join(dir, 'a.docx');
    fs.writeFileSync(f, 'isto não é um zip');
    expect(await extractText(f)).toBe('');
  });

  it('devolve vazio com um ficheiro inexistente', async () => {
    expect(await extractText(path.join(dir, 'nao-existe.txt'))).toBe('');
  });

  it('devolve vazio com uma extensão sem suporte', async () => {
    const f = path.join(dir, 'a.bin');
    fs.writeFileSync(f, 'texto');
    expect(await extractText(f)).toBe('');
  });
});

describe('ContentSearchService', () => {
  let tmp: string;
  let layout: StorageLayout;
  let db: Database;
  let service: ContentSearchService;
  const ana: SpaceContext = { userId: 1, space: 'personal' };
  const rui: SpaceContext = { userId: 2, space: 'personal' };
  const shared: SpaceContext = { userId: 1, space: 'shared' };

  beforeEach(() => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-content-svc-'));
    layout = new StorageLayout(path.join(tmp, 'storage'), true);
    layout.initialize();
    db = openDatabase(':memory:');
    service = new ContentSearchService(db, layout);
  });
  afterEach(() => {
    db.close();
    fs.rmSync(tmp, { recursive: true, force: true });
  });

  const rootOf = (c: SpaceContext) =>
    c.space === 'shared' ? layout.sharedDir : layout.userDir(c.userId);
  const write = (c: SpaceContext, rel: string, content: string | Buffer, mtime?: Date) => {
    const full = path.join(rootOf(c), rel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    fs.writeFileSync(full, content);
    if (mtime) fs.utimesSync(full, mtime, mtime);
    return full;
  };
  const finish = async (c: SpaceContext): Promise<ContentStatus> => {
    await service.scan(c);
    for (let i = 0; i < 500; i++) {
      const s = service.status(c);
      if (s.state === 'done' || s.state === 'failed') return s;
      await new Promise((r) => setTimeout(r, 10));
    }
    throw new Error('o scan não terminou');
  };
  const paths = (c: SpaceContext, q: string, folder = '') =>
    service
      .search(c, q, folder)
      .map((h) => h.path)
      .sort();

  describe('scan', () => {
    it('lê só ficheiros pesquisáveis', async () => {
      write(ana, 'a.txt', 'palavra');
      write(ana, 'b.jpg', 'palavra');
      write(ana, 'c.mp4', 'palavra');
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.scannedFiles).toBe(1);
      expect(s.indexed).toBe(1);
      expect(paths(ana, 'palavra')).toEqual(['a.txt']);
    });

    it('ignora ficheiros .part e atalhos', async () => {
      write(ana, 'a.txt.part', 'palavra');
      write(ana, 'b.part', 'palavra');
      write(ana, 'real.txt', 'palavra');
      try {
        fs.symlinkSync(path.join(rootOf(ana), 'real.txt'), path.join(rootOf(ana), 'atalho.txt'));
      } catch {
        // Sem permissão para criar atalhos (Windows): fica só o resto do teste.
      }
      await finish(ana);
      expect(paths(ana, 'palavra')).toEqual(['real.txt']);
    });

    it('percorre subpastas', async () => {
      write(ana, 'a/b/c.txt', 'profundo');
      await finish(ana);
      expect(paths(ana, 'profundo')).toEqual(['a/b/c.txt']);
    });

    it('uma pasta vazia dá estado done e zero indexados', async () => {
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.indexed).toBe(0);
    });

    it('a segunda passagem só relê o que mudou', async () => {
      const old = new Date('2020-01-01T00:00:00Z');
      write(ana, 'a.txt', 'alfa', old);
      write(ana, 'b.txt', 'beta', old);
      await finish(ana);
      // Põe no índice texto que NÃO está no disco: se b.txt for relido, o marcador desaparece.
      db.prepare("UPDATE content_fts SET body = 'marcador' WHERE path = 'b.txt'").run();
      write(ana, 'a.txt', 'gama', new Date('2021-01-01T00:00:00Z'));
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(paths(ana, 'gama')).toEqual(['a.txt']);
      expect(paths(ana, 'alfa')).toEqual([]);
      expect(paths(ana, 'marcador')).toEqual(['b.txt']);
    });

    it('o que desapareceu do disco sai do índice', async () => {
      const f = write(ana, 'a.txt', 'efemero');
      write(ana, 'b.txt', 'ficaste');
      await finish(ana);
      fs.rmSync(f);
      const s = await finish(ana);
      expect(s.indexed).toBe(1);
      expect(paths(ana, 'efemero')).toEqual([]);
      expect(paths(ana, 'ficaste')).toEqual(['b.txt']);
    });

    it('um ficheiro estragado fica indexado sem texto, sem falhar o scan', async () => {
      write(ana, 'mau.pdf', 'não é um pdf');
      write(ana, 'bom.txt', 'texto');
      const s = await finish(ana);
      expect(s.state).toBe('done');
      expect(s.indexed).toBe(2);
    });

    it('indexa PDF e docx reais', async () => {
      write(ana, 'a.pdf', makePdf('faturas de janeiro'));
      await makeDocx(path.join(rootOf(ana), 'b.docx'), 'orcamento de obras');
      await finish(ana);
      expect(paths(ana, 'faturas')).toEqual(['a.pdf']);
      expect(paths(ana, 'orcamento')).toEqual(['b.docx']);
    });
  });

  describe('search', () => {
    it('ignora acentos nos dois sentidos', async () => {
      write(ana, 'a.txt', 'as minhas férias em Portugal');
      write(ana, 'b.txt', 'relatório');
      await finish(ana);
      expect(paths(ana, 'ferias')).toEqual(['a.txt']);
      expect(paths(ana, 'FÉRIAS')).toEqual(['a.txt']);
      expect(paths(ana, 'relatorio')).toEqual(['b.txt']);
    });

    it('a última palavra pode estar a meio (prefixo)', async () => {
      write(ana, 'a.txt', 'relatório anual');
      await finish(ana);
      expect(paths(ana, 'relat')).toEqual(['a.txt']);
      expect(paths(ana, 'anu')).toEqual(['a.txt']);
    });

    it('exige todas as palavras, por qualquer ordem', async () => {
      write(ana, 'a.txt', 'praia verão 2024');
      write(ana, 'b.txt', 'praia 2023');
      await finish(ana);
      expect(paths(ana, '2024 praia')).toEqual(['a.txt']);
    });

    it('sem resultados devolve lista vazia', async () => {
      write(ana, 'a.txt', 'alfa');
      await finish(ana);
      expect(service.search(ana, 'zzz')).toEqual([]);
    });

    it('uma pesquisa só com símbolos devolve lista vazia', async () => {
      write(ana, 'a.txt', 'alfa');
      await finish(ana);
      expect(service.search(ana, '"*"')).toEqual([]);
    });

    it('o excerto marca as palavras encontradas entre « e »', async () => {
      write(ana, 'a.txt', 'o contrato de arrendamento foi assinado ontem');
      await finish(ana);
      const [hit] = service.search(ana, 'arrendamento');
      expect(hit!.name).toBe('a.txt');
      expect(hit!.snippet).toContain('«arrendamento»');
    });

    it('o nome é o último troço do caminho', async () => {
      write(ana, 'docs/2024/nota.txt', 'conteudo');
      await finish(ana);
      expect(service.search(ana, 'conteudo')[0]).toMatchObject({
        path: 'docs/2024/nota.txt',
        name: 'nota.txt',
      });
    });

    it('o filtro de pasta inclui subpastas mas não pastas com nome parecido', async () => {
      write(ana, 'Docs/a.txt', 'tesouro');
      write(ana, 'Docs/sub/b.txt', 'tesouro');
      write(ana, 'DocsX/c.txt', 'tesouro');
      write(ana, 'raiz.txt', 'tesouro');
      await finish(ana);
      expect(paths(ana, 'tesouro', 'Docs')).toEqual(['Docs/a.txt', 'Docs/sub/b.txt']);
      expect(paths(ana, 'tesouro')).toHaveLength(4);
    });

    it('respeita o limite de resultados', async () => {
      for (let i = 0; i < 5; i++) write(ana, `f${i}.txt`, 'comum');
      await finish(ana);
      expect(service.search(ana, 'comum', '', 3)).toHaveLength(3);
    });

    it('aspas, OR e parênteses na pesquisa não rebentam', async () => {
      write(ana, 'a.txt', 'gato cão');
      await finish(ana);
      for (const q of ['"gato', 'gato OR cão', '(gato', 'gato)', 'NOT', 'gato AND', '-gato', '*'])
        expect(() => service.search(ana, q), q).not.toThrow();
      // OR é uma palavra como as outras: o ficheiro não a tem, por isso não aparece.
      expect(paths(ana, 'gato OR cao')).toEqual([]);
    });

    it('o espaço pessoal e o partilhado não se misturam', async () => {
      write(ana, 'minha.txt', 'segredo');
      write(shared, 'comum.txt', 'segredo');
      await finish(ana);
      await finish(shared);
      expect(paths(ana, 'segredo')).toEqual(['minha.txt']);
      expect(paths(shared, 'segredo')).toEqual(['comum.txt']);
    });

    it('uma pessoa não vê os ficheiros de outra', async () => {
      write(ana, 'a.txt', 'segredo da ana');
      write(rui, 'r.txt', 'segredo do rui');
      await finish(ana);
      await finish(rui);
      expect(paths(ana, 'segredo')).toEqual(['a.txt']);
      expect(paths(rui, 'segredo')).toEqual(['r.txt']);
    });

    it('o espaço partilhado é o mesmo para qualquer pessoa', async () => {
      write(shared, 'comum.txt', 'novidade');
      await finish(shared);
      expect(paths({ userId: 2, space: 'shared' }, 'novidade')).toEqual(['comum.txt']);
    });
  });

  describe('status', () => {
    it('sem scan está idle com zero indexados', () => {
      expect(service.status(ana)).toEqual({
        state: 'idle',
        scannedFiles: 0,
        indexed: 0,
        error: null,
      });
    });

    it('com um scan a decorrer, outro pedido devolve o mesmo estado', async () => {
      write(ana, 'a.txt', 'x');
      const first = await service.scan(ana);
      expect(first.state).toBe('scanning');
      expect(await service.scan(ana)).toBe(first);
      await finish(ana);
    });
  });
});
