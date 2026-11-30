import fs from 'node:fs';
import { ZipArchive } from 'archiver';

/** PDF mínimo válido, escrito à mão, com uma página e uma linha de texto. */
export function makePdf(text: string): Buffer {
  const stream = `BT /F1 18 Tf 20 100 Td (${text}) Tj ET`;
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 4 0 R ' +
      '/Resources << /Font << /F1 5 0 R >> >> >>',
    `<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`,
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  let out = '%PDF-1.4\n';
  const offsets: number[] = [];
  objects.forEach((body, i) => {
    offsets.push(out.length);
    out += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xref = out.length;
  out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const o of offsets) out += `${String(o).padStart(10, '0')} 00000 n \n`;
  out += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(out, 'latin1');
}

/** .docx mínimo (um zip com os 3 ficheiros obrigatórios) escrito com o archiver. */
export async function makeDocx(file: string, text: string): Promise<void> {
  const zip = new ZipArchive();
  const out = fs.createWriteStream(file);
  const closed = new Promise<void>((resolve, reject) => {
    out.on('close', resolve);
    out.on('error', reject);
    zip.on('error', reject);
  });
  zip.pipe(out);
  zip.append(
    '<?xml version="1.0" encoding="UTF-8"?>' +
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
      '<Default Extension="xml" ContentType="application/xml"/>' +
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' +
      '</Types>',
    { name: '[Content_Types].xml' },
  );
  zip.append(
    '<?xml version="1.0" encoding="UTF-8"?>' +
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
      '</Relationships>',
    { name: '_rels/.rels' },
  );
  zip.append(
    '<?xml version="1.0" encoding="UTF-8"?>' +
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' +
      `<w:body><w:p><w:r><w:t>${text}</w:t></w:r></w:p></w:body></w:document>`,
    { name: 'word/document.xml' },
  );
  await zip.finalize();
  await closed;
}

/** Escreve um zip com os ficheiros dados (nome → conteúdo). */
export async function makeZip(file: string, entries: Record<string, string>): Promise<void> {
  const { default: JSZip } = await import('jszip');
  const zip = new JSZip();
  for (const [name, content] of Object.entries(entries)) zip.file(name, content);
  fs.writeFileSync(file, await zip.generateAsync({ type: 'nodebuffer' }));
}

/** .xlsx mínimo: textos partilhados e (opcionalmente) texto escrito na própria célula. */
export async function makeXlsx(
  file: string,
  shared: string[],
  inline: string[] = [],
): Promise<void> {
  const sst = shared.map((s) => `<si><t>${s}</t></si>`).join('');
  const cells = inline
    .map((s, i) => `<row><c r="A${i + 1}" t="inlineStr"><is><t>${s}</t></is></c></row>`)
    .join('');
  await makeZip(file, {
    'xl/sharedStrings.xml': `<sst>${sst}</sst>`,
    'xl/worksheets/sheet1.xml': `<worksheet><sheetData>${cells}</sheetData></worksheet>`,
  });
}

/** .pptx mínimo: um diapositivo por texto (slide1, slide2…) e notas opcionais. */
export async function makePptx(
  file: string,
  slides: string[],
  notes: string[] = [],
): Promise<void> {
  const entries: Record<string, string> = {};
  slides.forEach((s, i) => {
    entries[`ppt/slides/slide${i + 1}.xml`] =
      `<p:sld><a:p><a:r><a:t>${s}</a:t></a:r></a:p></p:sld>`;
  });
  notes.forEach((s, i) => {
    entries[`ppt/notesSlides/notesSlide${i + 1}.xml`] =
      `<p:notes><a:p><a:r><a:t>${s}</a:t></a:r></a:p></p:notes>`;
  });
  await makeZip(file, entries);
}

/** Documento OpenDocument mínimo (.odt/.ods/.odp): só o content.xml. */
export async function makeOdf(file: string, text: string): Promise<void> {
  await makeZip(file, {
    'content.xml': `<office:document-content><text:p>${text}</text:p></office:document-content>`,
  });
}
