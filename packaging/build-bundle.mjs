#!/usr/bin/env node
/**
 * Monta o pacote do meu-cloud para um sistema: o Node oficial (verificado pelo SHA-256 publicado
 * pela nodejs.org), o backend com as dependências de produção e a app web já compilada.
 * Os instaladores (Windows, Linux, macOS) só embrulham esta pasta.
 *
 *   node packaging/build-bundle.mjs --web frontend/build/web --out dist/meu-cloud
 *
 * Tem de correr no sistema de destino: as dependências nativas (sharp) são desse sistema.
 * Opções: --node-version 26.13.1 (por defeito: a 26.x mais recente) e --version 1.0.0.
 *
 * Resultado:
 *   <out>/node/            o Node (node.exe ou bin/node)
 *   <out>/app/backend/     src/, package.json e node_modules (só produção)
 *   <out>/app/web/         a app web
 *   <out>/bin/meu-cloud(.cmd)  arranca o servidor com tudo no sítio certo
 *   <out>/VERSION
 */
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { writeNotices } from './third-party.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 ? process.argv[i + 1] : fallback;
}

const platform = process.platform; // win32 | linux | darwin
const arch = process.arch; // x64 | arm64
const webDir = path.resolve(arg('web', path.join(ROOT, 'frontend', 'build', 'web')));
const out = path.resolve(arg('out', path.join(ROOT, 'dist', `meu-cloud-${platform}-${arch}`)));
const version =
  arg('version') ?? JSON.parse(fs.readFileSync(path.join(ROOT, 'backend', 'package.json'))).version;

const log = (msg) => console.log(`» ${msg}`);

async function fetchOk(url) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return res;
}

/** A versão 26.x mais recente (ou a pedida). */
async function nodeVersion() {
  const wanted = arg('node-version');
  if (wanted) return wanted.replace(/^v/, '');
  const index = await (await fetchOk('https://nodejs.org/dist/index.json')).json();
  const latest = index.find((r) => r.version.startsWith('v26.'));
  if (!latest) throw new Error('Não encontrei nenhuma versão 26.x do Node');
  return latest.version.slice(1);
}

/** Descarrega o Node e confirma o SHA-256 com o SHASUMS256.txt oficial. */
async function downloadNode(ver) {
  const osName = { win32: 'win', linux: 'linux', darwin: 'darwin' }[platform];
  const ext = platform === 'win32' ? 'zip' : platform === 'linux' ? 'tar.xz' : 'tar.gz';
  const name = `node-v${ver}-${osName}-${arch}.${ext}`;
  const base = `https://nodejs.org/dist/v${ver}`;
  log(`Node ${ver}: ${name}`);
  const sums = await (await fetchOk(`${base}/SHASUMS256.txt`)).text();
  const expected = sums
    .split('\n')
    .find((l) => l.trim().endsWith(`  ${name}`))
    ?.split(/\s+/)[0];
  if (!expected) throw new Error(`${name} não está no SHASUMS256.txt`);
  const data = Buffer.from(await (await fetchOk(`${base}/${name}`)).arrayBuffer());
  const actual = crypto.createHash('sha256').update(data).digest('hex');
  if (actual !== expected) throw new Error(`SHA-256 errado em ${name}: ${actual} ≠ ${expected}`);
  log('SHA-256 do Node confirmado');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-node-'));
  const archive = path.join(tmp, name);
  fs.writeFileSync(archive, data);
  // O `tar` vem com o Windows 10+, o Linux e o macOS (e lê .zip no Windows).
  // No Windows usa-se o tar.exe do sistema: o do Git Bash leria "C:" como um servidor remoto.
  const tar =
    platform === 'win32'
      ? path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'tar.exe')
      : 'tar';
  execFileSync(tar, ['-xf', archive, '-C', tmp], { stdio: 'inherit' });
  return path.join(tmp, name.replace(/\.(zip|tar\.xz|tar\.gz)$/, ''));
}

function copyDir(from, to) {
  fs.cpSync(from, to, { recursive: true });
}

const LAUNCHER_CMD = `@echo off
rem Arranca o meu-cloud com o Node incluído. As definições vêm do serviço (CONFIG_DIR, PORT...).
setlocal
set "HERE=%~dp0.."
if not defined WEB_DIR set "WEB_DIR=%HERE%\\app\\web"
cd /d "%HERE%\\app\\backend"
"%HERE%\\node\\node.exe" src\\server.ts %*
`;

const LAUNCHER_SH = `#!/bin/sh
# Arranca o meu-cloud com o Node incluído. As definições vêm do serviço (CONFIG_DIR, PORT...).
HERE="$(cd "$(dirname "$0")/.." && pwd)"
: "\${WEB_DIR:=$HERE/app/web}"
export WEB_DIR
cd "$HERE/app/backend" || exit 1
exec "$HERE/node/bin/node" src/server.ts "$@"
`;

/**
 * Deixa ao lado de cada ficheiro da app web uma cópia comprimida (.br e .gz), feita uma
 * vez aqui com a compressão máxima: o servidor envia-a tal e qual (preCompressed) em vez
 * de comprimir o main.dart.js e o canvaskit.wasm (~12 MB) a cada visita.
 */
function precompressWeb(dir) {
  log('App web: cópias comprimidas (brotli e gzip)');
  const types = new Set(['.js', '.mjs', '.wasm', '.html', '.json', '.css', '.svg', '.ttf', '.otf']);
  for (const entry of fs.readdirSync(dir, { withFileTypes: true, recursive: true })) {
    if (!entry.isFile() || !types.has(path.extname(entry.name))) continue;
    const file = path.join(entry.parentPath, entry.name);
    const data = fs.readFileSync(file);
    if (data.length < 1024) continue;
    const brotli = {
      [zlib.constants.BROTLI_PARAM_QUALITY]: 11,
      [zlib.constants.BROTLI_PARAM_SIZE_HINT]: data.length,
    };
    fs.writeFileSync(`${file}.br`, zlib.brotliCompressSync(data, { params: brotli }));
    fs.writeFileSync(`${file}.gz`, zlib.gzipSync(data, { level: 9 }));
  }
}

async function main() {
  if (!fs.existsSync(path.join(webDir, 'index.html'))) {
    throw new Error(`Não há app web em ${webDir} (corre "flutter build web" primeiro)`);
  }
  fs.rmSync(out, { recursive: true, force: true });
  fs.mkdirSync(out, { recursive: true });

  const nodeDir = await downloadNode(await nodeVersion());
  copyDir(nodeDir, path.join(out, 'node'));

  log('Backend (código e dependências de produção)');
  const backend = path.join(out, 'app', 'backend');
  fs.mkdirSync(backend, { recursive: true });
  copyDir(path.join(ROOT, 'backend', 'src'), path.join(backend, 'src'));
  for (const f of ['package.json', 'package-lock.json']) {
    fs.copyFileSync(path.join(ROOT, 'backend', f), path.join(backend, f));
  }
  // O npm que vem com o Node incluído: as dependências nativas ficam para ESTE sistema.
  const npmCli = path.join(
    out,
    'node',
    ...(platform === 'win32' ? [] : ['lib']),
    'node_modules',
    'npm',
    'bin',
    'npm-cli.js',
  );
  const nodeBin = path.join(out, 'node', platform === 'win32' ? 'node.exe' : path.join('bin', 'node'));
  execFileSync(nodeBin, [npmCli, 'ci', '--omit=dev', '--no-audit', '--no-fund'], {
    cwd: backend,
    stdio: 'inherit',
  });

  // Licenças de cada componente (obrigatório para distribuir) e verificação de que nenhum
  // obriga a abrir o código do meu-cloud.
  log('Licenças de terceiros');
  const blocked = writeNotices({
    backend,
    node: path.join(out, 'node'),
    out: path.join(out, 'THIRD-PARTY-NOTICES.txt'),
  });
  if (blocked.length > 0) {
    throw new Error(`Licenças não aceites (obrigariam a abrir o código): ${blocked.join(', ')}`);
  }

  log('App web');
  copyDir(webDir, path.join(out, 'app', 'web'));
  precompressWeb(path.join(out, 'app', 'web'));

  log('Scripts de arranque');
  fs.mkdirSync(path.join(out, 'bin'), { recursive: true });
  if (platform === 'win32') {
    fs.writeFileSync(path.join(out, 'bin', 'meu-cloud.cmd'), LAUNCHER_CMD.replace(/\n/g, '\r\n'));
  } else {
    fs.writeFileSync(path.join(out, 'bin', 'meu-cloud'), LAUNCHER_SH, { mode: 0o755 });
  }
  fs.writeFileSync(path.join(out, 'VERSION'), `${version}\n`);
  log(`Pronto: ${out}`);
}

main().catch((err) => {
  console.error(`Erro: ${err.message}`);
  process.exit(1);
});
