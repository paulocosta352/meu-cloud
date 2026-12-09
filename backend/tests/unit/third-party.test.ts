import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
// @ts-expect-error -- script .mjs do empacotamento, sem tipos
import { licenseAllowed, pubPackages, writeNotices } from '../../../packaging/third-party.mjs';

describe('licenças de terceiros', () => {
  it('aceita licenças permissivas, LGPL e licenças duplas com uma permissiva', () => {
    for (const e of ['MIT', '(MIT OR GPL-3.0-or-later)', 'Apache-2.0 AND LGPL-3.0-or-later']) {
      expect(licenseAllowed(e), e).toBe(true);
    }
  });

  it('recusa copyleft forte e licenças em falta', () => {
    for (const e of ['GPL-3.0-only', 'AGPL-3.0', 'MIT AND GPL-2.0', 'SSPL-1.0', null]) {
      expect(licenseAllowed(e), String(e)).toBe(false);
    }
  });

  it('escreve os avisos e indica os pacotes que obrigariam a abrir o código', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tp-'));
    const pkg = (name: string, license: string) => {
      const p = path.join(dir, 'node_modules', name);
      fs.mkdirSync(p, { recursive: true });
      fs.writeFileSync(
        path.join(p, 'package.json'),
        JSON.stringify({ name, version: '1.0.0', license }),
      );
      fs.writeFileSync(path.join(p, 'LICENSE'), `texto da licença de ${name}`);
    };
    pkg('bom', 'MIT');
    pkg('mau', 'GPL-3.0-only');
    const out = path.join(dir, 'NOTICES.txt');
    const bad = writeNotices({ backend: dir, out });
    expect(bad).toEqual(['mau@1.0.0 (GPL-3.0-only)']);
    const text = fs.readFileSync(out, 'utf8');
    expect(text).toContain('bom 1.0.0 — MIT');
    expect(text).toContain('texto da licença de bom');
  });

  it('lê os pacotes de fora do pubspec.lock (não os do SDK)', () => {
    const lock = [
      'packages:',
      '  dio:',
      '    dependency: "direct main"',
      '    description:',
      '      name: dio',
      '    source: hosted',
      '    version: "5.9.0"',
      '  flutter:',
      '    dependency: "direct main"',
      '    description: flutter',
      '    source: sdk',
      '    version: "0.0.0"',
      '',
    ].join('\n');
    expect(pubPackages(lock)).toEqual([{ name: 'dio', version: '5.9.0' }]);
  });
});
