#!/usr/bin/env node
/**
 * Assembles the meu-cloud bundle for one OS: the official Node (verified against the SHA-256 published
 * by nodejs.org), the backend with its production dependencies, and the prebuilt web app.
 * The installers (Windows, Linux, macOS) just wrap this folder.
 *
 *   node packaging/build-bundle.mjs --web frontend/build/web --out dist/meu-cloud
 *
 * Must run on the target OS: native dependencies (sharp) are built for that OS.
 * Options: --node-version 26.13.1 (default: latest 26.x) and --version 1.0.0.
 *
 * Output:
 *   <out>/node/            Node (node.exe or bin/node)
 *   <out>/app/backend/     src/, package.json and node_modules (production only)
 *   <out>/app/web/         the web app
 *   <out>/bin/meu-cloud(.cmd)  starts the server with everything wired up
 *   <out>/VERSION
 */
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { precompressWeb } from './precompress.mjs';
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

/** The latest 26.x version (or the requested one). */
async function nodeVersion() {
  const wanted = arg('node-version');
  if (wanted) return wanted.replace(/^v/, '');
  const index = await (await fetchOk('https://nodejs.org/dist/index.json')).json();
  const latest = index.find((r) => r.version.startsWith('v26.'));
  if (!latest) throw new Error('Não encontrei nenhuma versão 26.x do Node');
  return latest.version.slice(1);
}

/** Downloads Node and verifies its SHA-256 against the official SHASUMS256.txt. */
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
  // `tar` ships with Windows 10+, Linux and macOS (and reads .zip on Windows).
  // On Windows use the system tar.exe: Git Bash's tar would read "C:" as a remote host.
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
# Starts meu-cloud with the bundled Node. Settings come from the service (CONFIG_DIR, PORT...).
HERE="$(cd "$(dirname "$0")/.." && pwd)"
: "\${WEB_DIR:=$HERE/app/web}"
export WEB_DIR
cd "$HERE/app/backend" || exit 1
exec "$HERE/node/bin/node" src/server.ts "$@"
`;

/**
 * Places a compressed copy (.br and .gz) next to each web app file, made once
 * here at maximum compression: the server sends it as-is (preCompressed) instead
 * of compressing main.dart.js and canvaskit.wasm (~12 MB) on every visit.
 */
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
  // The npm bundled with the included Node: native dependencies are built for THIS OS.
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

  // Licenses for every component (required for distribution) and a check that none
  // forces meu-cloud's source to be opened.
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
  log('App web: cópias comprimidas (brotli e gzip)');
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
