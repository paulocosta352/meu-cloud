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
  xmlText,
  type ContentStatus,
} from '../../src/modules/content/content.service.ts';
import type { SpaceContext } from '../../src/modules/files/files.service.ts';
import { StorageLayout } from '../../src/storage/storage-layout.ts';
import { isOcrImage, TesseractOcr, type Ocr, type Runner } from '../../src/modules/content/ocr.ts';
import { makeDocx, makeOdf, makePdf, makePptx, makeXlsx, makeZip } from '../helpers/documents.ts';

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

describe('isSearchable (Office, LibreOffice)', () => {
  it('aceita xlsx, pptx, odt, ods e odp, sem distinguir maiúsculas', () => {
    for (const n of ['a.xlsx', 'a.pptx', 'a.odt', 'a.ods', 'a.odp', 'a.XLSX', 'a.PptX', 'a.ODT'])
      expect(isSearchable(n), n).toBe(true);
  });

  it('continua a recusar imagens', () => {
    for (const n of ['a.png', 'a.jpeg', 'a.webp', 'a.tiff']) expect(isSearchable(n), n).toBe(false);
  });
});

describe('xmlText', () => {
  const lines = (s: string) => s.split('\n').map((l) => l.trim());

  it.each([
    ['</a:p>', '<a:p>um</a:p><a:p>dois</a:p>'],
    ['</w:p>', '<w:p>um</w:p><w:p>dois</w:p>'],
    ['</text:p>', '<text:p>um</text:p><text:p>dois</text:p>'],
    ['</text:h>', '<text:h>um</text:h><text:h>dois</text:h>'],
    ['</si>', '<si><t>um</t></si><si><t>dois</t></si>'],
    ['</row>', '<row><c>um</c></row><row><c>dois</c></row>'],
    ['<a:br/>', 'um<a:br/>dois'],
    ['<text:line-break/>', 'um<text:line-break/>dois'],
  ])('%s separa o texto em linhas', (_etiqueta, xml) => {
    expect(lines(xmlText(xml))).toEqual(['um', 'dois']);
  });

  it('desfaz as entidades mais comuns', () => {
    expect(xmlText('<t>a &amp; b &lt;c&gt; &quot;d&quot; &apos;e&apos;</t>')).toBe(
      'a & b <c> "d" \'e\'',
    );
  });

  it('desfaz entidades numéricas', () => {
    expect(xmlText('<t>caf&#233;</t>')).toBe('café');
  });

  it('&amp;lt; fica como o texto "&lt;" e não vira "<"', () => {
    expect(xmlText('<t>&amp;lt;</t>')).toBe('&lt;');
  });

  it('colapsa espaços e tabulações', () => {
    expect(xmlText('<t>a   \t  b</t>')).toBe('a b');
  });

  it('tira etiquetas sem juntar as palavras', () => {
    expect(xmlText('<t>um</t><t>dois</t>')).toBe('um dois');
  });

  it('devolve vazio sem texto', () => {
    expect(xmlText('<a/><b></b>')).toBe('');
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

  it('lê os textos partilhados e os textos inline de um .xlsx', async () => {
    const f = path.join(dir, 'a.xlsx');
    await makeXlsx(f, ['Orçamento anual', 'Despesas'], ['Nota na célula']);
    const text = await extractText(f);
    expect(text).toContain('Orçamento anual');
    expect(text).toContain('Despesas');
    expect(text).toContain('Nota na célula');
  });

  it('lê os diapositivos e as notas de um .pptx', async () => {
    const f = path.join(dir, 'a.pptx');
    await makePptx(f, ['Título da apresentação'], ['Lembrar o orador']);
    const text = await extractText(f);
    expect(text).toContain('Título da apresentação');
    expect(text).toContain('Lembrar o orador');
  });

  it('ordena os diapositivos de forma natural (slide2 antes de slide10)', async () => {
    const f = path.join(dir, 'b.pptx');
    const slide = (t: string) => `<a:p><a:t>${t}</a:t></a:p>`;
    await makeZip(f, {
      'ppt/slides/slide10.xml': slide('decimo'),
      'ppt/slides/slide2.xml': slide('segundo'),
      'ppt/slides/slide1.xml': slide('primeiro'),
    });
    const text = await extractText(f);
    expect(text.indexOf('primeiro')).toBeLessThan(text.indexOf('segundo'));
    expect(text.indexOf('segundo')).toBeLessThan(text.indexOf('decimo'));
  });

  it('ignora ficheiros do zip que não são texto do documento', async () => {
    const f = path.join(dir, 'c.pptx');
    await makeZip(f, {
      'ppt/slides/slide1.xml': '<a:p><a:t>visivel</a:t></a:p>',
      'ppt/slideLayouts/slideLayout1.xml': '<a:p><a:t>escondido</a:t></a:p>',
      'docProps/app.xml': '<a:t>escondido</a:t>',
    });
    const text = await extractText(f);
    expect(text).toContain('visivel');
    expect(text).not.toContain('escondido');
  });

  it.each(['odt', 'ods', 'odp'])('lê o content.xml de um .%s', async (ext) => {
    const f = path.join(dir, `a.${ext}`);
    await makeOdf(f, 'Ata da reunião');
    expect(await extractText(f)).toContain('Ata da reunião');
  });

  it.each(['xlsx', 'pptx', 'odt', 'ods', 'odp'])(
    'devolve vazio com um .%s estragado',
    async (ext) => {
      const f = path.join(dir, `a.${ext}`);
      fs.writeFileSync(f, 'isto não é um zip');
      expect(await extractText(f)).toBe('');
    },
  );

  it('devolve vazio com um zip sem os ficheiros esperados', async () => {
    const f = path.join(dir, 'vazio.odt');
    await makeZip(f, { 'outro.xml': '<text:p>x</text:p>' });
    expect(await extractText(f)).toBe('');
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

describe('isOcrImage', () => {
  it('aceita os formatos que o tesseract lê, sem distinguir maiúsculas', () => {
    for (const n of ['a.jpg', 'a.JPEG', 'a.png', 'a.tif', 'a.tiff', 'a.bmp', 'a.WebP'])
      expect(isOcrImage(n), n).toBe(true);
  });

  it('recusa HEIC, vídeos, texto e nomes sem extensão', () => {
    for (const n of ['a.heic', 'a.mp4', 'a.txt', 'png']) expect(isOcrImage(n), n).toBe(false);
  });
});

describe('TesseractOcr', () => {
  type Call = { cmd: string; args: string[]; timeoutMs: number };
  type Reply = { stdout?: string; stderr?: string } | Error;

  /** Fake runner: records requests and responds with `reply` (or throws the error). */
  const fakeRunner = (reply: (call: Call) => Reply) => {
    const calls: Call[] = [];
    const run: Runner = async (cmd, args, timeoutMs) => {
      const call = { cmd, args, timeoutMs };
      calls.push(call);
      const r = reply(call);
      if (r instanceof Error) throw r;
      return { stdout: r.stdout ?? '', stderr: r.stderr ?? '' };
    };
    return { run, calls };
  };
  const isList = (c: Call) => c.args[0] === '--list-langs';
  const listing = (...langs: string[]) =>
    `List of available languages (${langs.length}):\n${langs.join('\n')}\n`;

  describe('available', () => {
    it('é true quando o programa responde', async () => {
      const { run } = fakeRunner(() => ({ stdout: listing('eng') }));
      expect(await new TesseractOcr('tesseract', run).available()).toBe(true);
    });

    it('é false quando o programa não existe', async () => {
      const { run } = fakeRunner(() => new Error('spawn tesseract ENOENT'));
      expect(await new TesseractOcr('tesseract', run).available()).toBe(false);
    });

    it('corre o programa indicado com --list-langs', async () => {
      const { run, calls } = fakeRunner(() => ({ stdout: listing('eng') }));
      await new TesseractOcr('/opt/tess', run).available();
      expect(calls[0]).toMatchObject({ cmd: '/opt/tess', args: ['--list-langs'] });
    });

    it('só pergunta uma vez, mesmo com várias chamadas', async () => {
      const { run, calls } = fakeRunner(() => ({ stdout: listing('eng') }));
      const ocr = new TesseractOcr('tesseract', run);
      await ocr.available();
      await ocr.available();
      await ocr.read('a.png');
      expect(calls.filter(isList)).toHaveLength(1);
    });

    it('volta a perguntar depois de recheck()', async () => {
      let installed = false;
      const { run, calls } = fakeRunner(() =>
        installed ? { stdout: listing('eng') } : new Error('ENOENT'),
      );
      const ocr = new TesseractOcr('tesseract', run);
      expect(await ocr.available()).toBe(false);
      installed = true;
      expect(await ocr.available()).toBe(false);
      ocr.recheck();
      expect(await ocr.available()).toBe(true);
      expect(calls).toHaveLength(2);
    });
  });

  describe('escolha das línguas', () => {
    const argsFor = async (reply: { stdout?: string; stderr?: string }) => {
      const { run, calls } = fakeRunner((c) => (isList(c) ? reply : { stdout: 'x' }));
      await new TesseractOcr('tesseract', run).read('a.png');
      return calls.find((c) => !isList(c))!.args;
    };

    it('usa por+eng quando as duas estão instaladas', async () => {
      expect(await argsFor({ stdout: listing('eng', 'osd', 'por') })).toEqual([
        'a.png',
        'stdout',
        '-l',
        'por+eng',
      ]);
    });

    it('usa só eng quando não há português', async () => {
      expect((await argsFor({ stdout: listing('deu', 'eng') })).slice(2)).toEqual(['-l', 'eng']);
    });

    it('usa só por quando não há inglês', async () => {
      expect((await argsFor({ stdout: listing('por', 'fra') })).slice(2)).toEqual(['-l', 'por']);
    });

    it('usa a primeira língua se não houver nem por nem eng', async () => {
      expect((await argsFor({ stdout: listing('deu', 'fra') })).slice(2)).toEqual(['-l', 'deu']);
    });

    it('ignora "osd" (não é uma língua)', async () => {
      expect((await argsFor({ stdout: listing('osd', 'fra') })).slice(2)).toEqual(['-l', 'fra']);
    });

    it('lê a lista do stderr (versões antigas)', async () => {
      expect((await argsFor({ stderr: listing('eng', 'por') })).slice(2)).toEqual([
        '-l',
        'por+eng',
      ]);
    });

    it('lê a lista com fins de linha do Windows', async () => {
      const stdout = 'List of available languages (2):\r\neng\r\npor\r\n';
      expect((await argsFor({ stdout })).slice(2)).toEqual(['-l', 'por+eng']);
    });

    it('sem nenhuma língua instalada não passa -l', async () => {
      expect(await argsFor({ stdout: 'List of available languages (0):\n' })).toEqual([
        'a.png',
        'stdout',
      ]);
    });
  });

  describe('read', () => {
    it('devolve o texto sem espaços nas pontas e troca \\f por quebra de linha', async () => {
      const { run } = fakeRunner((c) =>
        isList(c) ? { stdout: listing('eng') } : { stdout: '  pág um\fpág dois\f\n ' },
      );
      expect(await new TesseractOcr('tesseract', run).read('a.png')).toBe('pág um\npág dois');
    });

    it('devolve vazio quando o programa não existe, sem tentar ler', async () => {
      const { run, calls } = fakeRunner(() => new Error('ENOENT'));
      expect(await new TesseractOcr('tesseract', run).read('a.png')).toBe('');
      expect(calls).toHaveLength(1);
    });

    it('devolve vazio quando a leitura falha ou excede o tempo', async () => {
      const { run } = fakeRunner((c) =>
        isList(c) ? { stdout: listing('eng') } : new Error('timeout'),
      );
      expect(await new TesseractOcr('tesseract', run).read('a.png')).toBe('');
    });

    it('passa um tempo limite à leitura', async () => {
      const { run, calls } = fakeRunner(() => ({ stdout: listing('eng') }));
      await new TesseractOcr('tesseract', run).read('a.png');
      expect(calls[1]!.timeoutMs).toBeGreaterThan(0);
    });

    it('passa o nome do ficheiro tal como está (sem shell)', async () => {
      const { run, calls } = fakeRunner(() => ({ stdout: listing('eng') }));
      await new TesseractOcr('tesseract', run).read('/x/foto; rm -rf $HOME.png');
      expect(calls[1]!.args[0]).toBe('/x/foto; rm -rf $HOME.png');
    });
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
        // No permission to create symlinks (Windows): only the rest of the test runs.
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
      // Puts text in the index that is NOT on disk: if b.txt is re-read, the marker disappears.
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
      // OR is a word like any other: the file doesn't contain it, so it doesn't match.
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

  describe('formatos Office e LibreOffice', () => {
    it('indexa xlsx, pptx, odt, ods e odp', async () => {
      const root = rootOf(ana);
      fs.mkdirSync(root, { recursive: true });
      await makeXlsx(path.join(root, 'a.xlsx'), ['balancete'], ['tesouraria']);
      await makePptx(path.join(root, 'b.pptx'), ['estrategia'], ['apresentador']);
      await makeOdf(path.join(root, 'c.odt'), 'minuta');
      await makeOdf(path.join(root, 'd.ods'), 'inventario');
      await makeOdf(path.join(root, 'e.odp'), 'cronograma');
      const s = await finish(ana);
      expect(s.indexed).toBe(5);
      expect(paths(ana, 'balancete')).toEqual(['a.xlsx']);
      expect(paths(ana, 'tesouraria')).toEqual(['a.xlsx']);
      expect(paths(ana, 'apresentador')).toEqual(['b.pptx']);
      expect(paths(ana, 'minuta')).toEqual(['c.odt']);
      expect(paths(ana, 'inventario')).toEqual(['d.ods']);
      expect(paths(ana, 'cronograma')).toEqual(['e.odp']);
    });
  });

  describe('OCR de imagens', () => {
    interface FakeOcr extends Ocr {
      reads: string[];
      rechecks: number;
      up: boolean;
    }
    /** Fake OCR: each image's text comes from `texts` (by file name). */
    const fakeOcr = (texts: Record<string, string>): FakeOcr => {
      const ocr: FakeOcr = {
        reads: [],
        rechecks: 0,
        up: true,
        available: async () => ocr.up,
        recheck: () => {
          ocr.rechecks++;
        },
        read: async (file) => {
          ocr.reads.push(path.basename(file));
          return texts[path.basename(file)] ?? '';
        },
      };
      return ocr;
    };
    const withOcr = (ocr: Ocr) => {
      service = new ContentSearchService(db, layout, ocr);
    };
    const OLD = new Date('2020-01-01T00:00:00Z');

    it('sem Ocr as imagens não entram no índice', async () => {
      write(ana, 'foto.png', 'bytes');
      write(ana, 'a.txt', 'texto');
      const s = await finish(ana);
      expect(s.indexed).toBe(1);
      expect(paths(ana, 'fatura')).toEqual([]);
    });

    it('com Ocr disponível a imagem entra e encontra-se pelo texto', async () => {
      const ocr = fakeOcr({ 'recibo.png': 'fatura da eletricidade' });
      withOcr(ocr);
      write(ana, 'recibo.png', 'bytes');
      const s = await finish(ana);
      expect(s.indexed).toBe(1);
      expect(paths(ana, 'eletricidade')).toEqual(['recibo.png']);
    });

    it('com Ocr indisponível as imagens não entram e o read não é chamado', async () => {
      const ocr = fakeOcr({ 'recibo.png': 'fatura' });
      ocr.up = false;
      withOcr(ocr);
      write(ana, 'recibo.png', 'bytes');
      const s = await finish(ana);
      expect(s.indexed).toBe(0);
      expect(ocr.reads).toEqual([]);
    });

    it('uma imagem com mais de 20 MB é ignorada', async () => {
      const ocr = fakeOcr({ 'grande.png': 'texto' });
      withOcr(ocr);
      const full = write(ana, 'grande.png', '');
      fs.truncateSync(full, 20 * 1024 * 1024 + 1);
      write(ana, 'pequena.png', 'bytes');
      await finish(ana);
      expect(ocr.reads).toEqual(['pequena.png']);
      expect(service.status(ana).indexed).toBe(1);
    });

    it('uma imagem de exatamente 20 MB ainda é lida', async () => {
      const ocr = fakeOcr({ 'limite.png': 'texto' });
      withOcr(ocr);
      const full = write(ana, 'limite.png', '');
      fs.truncateSync(full, 20 * 1024 * 1024);
      await finish(ana);
      expect(ocr.reads).toEqual(['limite.png']);
    });

    it('uma imagem sem texto fica no índice e não é relida na 2.ª atualização', async () => {
      const ocr = fakeOcr({});
      withOcr(ocr);
      write(ana, 'paisagem.jpg', 'bytes', OLD);
      expect((await finish(ana)).indexed).toBe(1);
      expect((await finish(ana)).indexed).toBe(1);
      expect(ocr.reads).toEqual(['paisagem.jpg']);
    });

    it('volta a ler a imagem quando ela muda', async () => {
      const ocr = fakeOcr({ 'a.png': 'versao nova' });
      withOcr(ocr);
      write(ana, 'a.png', 'um', OLD);
      await finish(ana);
      write(ana, 'a.png', 'dois e mais', new Date('2021-01-01T00:00:00Z'));
      await finish(ana);
      expect(ocr.reads).toEqual(['a.png', 'a.png']);
    });

    it('chama recheck() em cada atualização', async () => {
      const ocr = fakeOcr({});
      withOcr(ocr);
      await finish(ana);
      await finish(ana);
      await finish(ana);
      expect(ocr.rechecks).toBe(3);
    });

    it('se o Ocr deixar de estar disponível, as imagens saem do índice', async () => {
      const ocr = fakeOcr({ 'recibo.png': 'fatura' });
      withOcr(ocr);
      write(ana, 'recibo.png', 'bytes', OLD);
      write(ana, 'nota.txt', 'fatura', OLD);
      await finish(ana);
      expect(paths(ana, 'fatura')).toEqual(['nota.txt', 'recibo.png']);
      ocr.up = false;
      const s = await finish(ana);
      expect(s.indexed).toBe(1);
      expect(paths(ana, 'fatura')).toEqual(['nota.txt']);
    });

    it('se o Ocr passar a estar disponível, as imagens entram', async () => {
      const ocr = fakeOcr({ 'recibo.png': 'fatura' });
      ocr.up = false;
      withOcr(ocr);
      write(ana, 'recibo.png', 'bytes');
      await finish(ana);
      expect(paths(ana, 'fatura')).toEqual([]);
      ocr.up = true;
      await finish(ana);
      expect(paths(ana, 'fatura')).toEqual(['recibo.png']);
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
