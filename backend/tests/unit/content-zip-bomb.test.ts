import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import JSZip from 'jszip';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { extractText, MAX_UNZIPPED_BYTES } from '../../src/modules/content/content.service.ts';
import { makeDocx, makeXlsx } from '../helpers/documents.ts';

// "Bombas" ZIP: ficheiros pequenos em disco que descomprimem para muito mais do que o limite.
// Zeros comprimem ~1000x, por isso o ficheiro fica com poucas dezenas de KB.

async function bomb(entries: Record<string, string | Buffer>, file: string): Promise<void> {
  const zip = new JSZip();
  for (const [name, data] of Object.entries(entries)) zip.file(name, data);
  const buf = await zip.generateAsync({
    type: 'nodebuffer',
    compression: 'DEFLATE',
    compressionOptions: { level: 1 },
  });
  fs.writeFileSync(file, buf);
}

const BIG = Buffer.alloc(MAX_UNZIPPED_BYTES + 1024 * 1024); // 65 MB de zeros

// Gerar e descomprimir dezenas de MB é lento com a suite inteira em paralelo.
describe('extractText (limite de descompressão)', { timeout: 30_000 }, () => {
  let dir: string;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zipbomb-'));
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('o ficheiro de teste é pequeno em disco mas passa o limite descomprimido', async () => {
    const file = path.join(dir, 'b.zip');
    await bomb({ 'x.bin': BIG }, file);
    expect(fs.statSync(file).size).toBeLessThan(1024 * 1024);
    expect(BIG.length).toBeGreaterThan(MAX_UNZIPPED_BYTES);
  });

  it('devolve texto vazio para um docx-bomba (entrada gigante)', async () => {
    const file = path.join(dir, 'bomba.docx');
    await makeDocx(file, 'texto normal');
    const zip = await JSZip.loadAsync(fs.readFileSync(file));
    zip.file('word/lixo.bin', BIG);
    fs.writeFileSync(file, await zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' }));
    expect(await extractText(file)).toBe('');
  });

  it('devolve texto vazio para um docx cujas várias entradas somam mais do que o limite', async () => {
    const file = path.join(dir, 'soma.docx');
    await makeDocx(file, 'texto normal');
    const zip = await JSZip.loadAsync(fs.readFileSync(file));
    const part = Buffer.alloc(Math.ceil(MAX_UNZIPPED_BYTES / 3) + 1024);
    for (const n of ['a.bin', 'b.bin', 'c.bin']) zip.file('word/' + n, part);
    fs.writeFileSync(file, await zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' }));
    expect(await extractText(file)).toBe('');
  });

  it('continua a ler um docx normal', async () => {
    const file = path.join(dir, 'ok.docx');
    await makeDocx(file, 'texto normal');
    expect(await extractText(file)).toContain('texto normal');
  });

  it('devolve texto vazio para um xlsx-bomba (XML de texto gigante)', async () => {
    const file = path.join(dir, 'bomba.xlsx');
    await bomb({ 'xl/sharedStrings.xml': BIG }, file);
    expect(await extractText(file)).toBe('');
  });

  it('continua a ler um xlsx normal', async () => {
    const file = path.join(dir, 'ok.xlsx');
    await makeXlsx(file, ['olá folha']);
    expect(await extractText(file)).toContain('olá folha');
  });
});
