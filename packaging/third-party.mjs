#!/usr/bin/env node
/**
 * Licenças de terceiros e SBOM (Cyber Resilience Act).
 *
 * - THIRD-PARTY-NOTICES.txt: cada componente do servidor (pacotes npm de produção e o
 *   Node.js) com a licença e o texto dela. Vai dentro de cada instalador.
 * - Verificação: falha se um componente só puder ser usado com uma licença copyleft forte
 *   (GPL/AGPL/SSPL...), que obrigaria a abrir o código do meu-cloud. A LGPL (o libvips do
 *   sharp) é aceite: é uma biblioteca à parte que o cliente pode substituir.
 * - SBOM CycloneDX: os pacotes npm (via `npm sbom`) + os pacotes Dart/Flutter da app
 *   (`pubspec.lock`), numa só lista.
 *
 * Uso:
 *   node packaging/third-party.mjs notices --backend <pasta com node_modules> --node <pasta do Node> --out <ficheiro>
 *   node packaging/third-party.mjs sbom --backend <pasta> --pubspec-lock <ficheiro> --version <v> --out <ficheiro>
 */
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

/** Licenças que se podem usar num produto vendido sem abrir o código. */
const ALLOWED = new Set([
  'MIT',
  'MIT-0',
  'ISC',
  'BSD-2-Clause',
  'BSD-3-Clause',
  'Apache-2.0',
  '0BSD',
  'Unlicense',
  'BlueOak-1.0.0',
  'Zlib',
  'CC0-1.0',
  // Copyleft fraco por ficheiro: só alterações a esses ficheiros teriam de ser abertas.
  'MPL-2.0',
  'Python-2.0',
  'LGPL-3.0-or-later',
  'LGPL-3.0-only',
  'LGPL-2.1-or-later',
  'LGPL-2.1-only',
]);

/** Licença mal declarada no package.json (ex.: "BSD"): confirmada à mão pelo ficheiro LICENSE. */
const KNOWN = { duck: 'BSD-2-Clause' };

/**
 * Uma expressão SPDX é aceitável? "A OR B": basta uma; "A AND B": todas. Parênteses
 * simples (o que os pacotes usam) são suportados.
 */
export function licenseAllowed(expression) {
  if (!expression) return false;
  const clean = expression.replace(/[()]/g, ' ').trim();
  return clean
    .split(/\s+OR\s+/)
    .some((alt) => alt.split(/\s+AND\s+/).every((id) => ALLOWED.has(id.trim())));
}

function licenseOf(pkg) {
  if (KNOWN[pkg.name]) return KNOWN[pkg.name];
  if (typeof pkg.license === 'string') return pkg.license;
  if (pkg.license?.type) return pkg.license.type;
  if (Array.isArray(pkg.licenses)) return pkg.licenses.map((l) => l.type ?? l).join(' OR ');
  return null;
}

/** Todos os pacotes instalados (incluindo os aninhados), por ordem de nome. */
export function installedPackages(nodeModules) {
  const found = new Map();
  const visit = (dir) => {
    if (!fs.existsSync(dir)) return;
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (!entry.isDirectory() || entry.name.startsWith('.')) continue;
      const full = path.join(dir, entry.name);
      if (entry.name.startsWith('@')) {
        visit(full);
        continue;
      }
      const manifest = path.join(full, 'package.json');
      if (fs.existsSync(manifest)) {
        const pkg = JSON.parse(fs.readFileSync(manifest, 'utf8'));
        if (pkg.name && pkg.version) {
          found.set(`${pkg.name}@${pkg.version}`, { pkg, dir: full });
        }
      }
      visit(path.join(full, 'node_modules'));
    }
  };
  visit(nodeModules);
  return [...found.values()].sort((a, b) => a.pkg.name.localeCompare(b.pkg.name));
}

function licenseText(dir) {
  const file = fs
    .readdirSync(dir)
    .find((f) => /^(licen[cs]e|copying|notice)(\.|-|$)/i.test(f));
  return file ? fs.readFileSync(path.join(dir, file), 'utf8').trim() : null;
}

/** Escreve o ficheiro de avisos. Devolve os componentes com licença não aceite. */
export function writeNotices({ backend, node, out }) {
  const rule = '='.repeat(78);
  const parts = [
    'meu-cloud — licenças de componentes de terceiros / third-party notices',
    '',
    'O meu-cloud inclui os componentes abaixo, cada um com a sua licença.',
    'meu-cloud includes the components below, each under its own licence.',
    'A app web tem os seus próprios avisos em app/web/assets/NOTICES.',
    '',
  ];
  const bad = [];
  const nodeLicense = node && licenseText(node);
  if (nodeLicense) parts.push(rule, 'Node.js', rule, nodeLicense, '');
  for (const { pkg, dir } of installedPackages(path.join(backend, 'node_modules'))) {
    const license = licenseOf(pkg);
    if (!licenseAllowed(license)) bad.push(`${pkg.name}@${pkg.version} (${license ?? '?'})`);
    parts.push(
      rule,
      `${pkg.name} ${pkg.version} — ${license ?? 'licença não declarada'}`,
      ...(pkg.homepage ? [pkg.homepage] : []),
      rule,
      licenseText(dir) ?? `(sem ficheiro de licença; licença declarada: ${license})`,
      '',
    );
  }
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(out, parts.join('\n'));
  return bad;
}

/** Pacotes do pubspec.lock (só os que vêm de fora: hosted). */
export function pubPackages(lockText) {
  const out = [];
  const re = /^ {2}([a-z0-9_]+):\n((?: {4}.*\n)+)/gm;
  for (const m of lockText.matchAll(re)) {
    const body = m[2];
    const version = /^ {4}version: "([^"]+)"/m.exec(body)?.[1];
    const source = /^ {4}source: (\w+)/m.exec(body)?.[1];
    if (version && source === 'hosted') out.push({ name: m[1], version });
  }
  return out;
}

/** SBOM CycloneDX 1.5: npm (com licenças) + Dart (nome e versão). */
export function buildSbom({ backend, pubspecLock, version, npmCli }) {
  const npmArgs = ['sbom', '--sbom-format', 'cyclonedx', '--omit', 'dev'];
  const raw = npmCli
    ? execFileSync(process.execPath, [npmCli, ...npmArgs], { cwd: backend, encoding: 'utf8' })
    : execFileSync('npm', npmArgs, { cwd: backend, encoding: 'utf8' });
  const bom = JSON.parse(raw);
  bom.serialNumber = `urn:uuid:${crypto.randomUUID()}`;
  bom.metadata.component = {
    'bom-ref': `meu-cloud@${version}`,
    type: 'application',
    name: 'meu-cloud',
    version,
  };
  if (pubspecLock) {
    for (const p of pubPackages(fs.readFileSync(pubspecLock, 'utf8'))) {
      bom.components.push({
        'bom-ref': `pub:${p.name}@${p.version}`,
        type: 'library',
        name: p.name,
        version: p.version,
        purl: `pkg:pub/${p.name}@${p.version}`,
      });
    }
  }
  return bom;
}

function arg(name) {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1] : undefined;
}

if (import.meta.url === `file://${process.argv[1]}` || process.argv[1]?.endsWith('third-party.mjs')) {
  const command = process.argv[2];
  if (command === 'notices') {
    const bad = writeNotices({ backend: arg('backend'), node: arg('node'), out: arg('out') });
    if (bad.length > 0) {
      console.error(`Licenças não aceites (obrigariam a abrir o código):\n  ${bad.join('\n  ')}`);
      process.exit(1);
    }
    console.log(`Avisos de terceiros em ${arg('out')}`);
  } else if (command === 'sbom') {
    const bom = buildSbom({
      backend: arg('backend'),
      pubspecLock: arg('pubspec-lock'),
      version: arg('version') ?? '0.0.0',
      npmCli: arg('npm-cli'),
    });
    fs.writeFileSync(arg('out'), JSON.stringify(bom, null, 2));
    console.log(`SBOM com ${bom.components.length} componentes em ${arg('out')}`);
  } else {
    console.error('Uso: third-party.mjs notices|sbom ...');
    process.exit(2);
  }
}
