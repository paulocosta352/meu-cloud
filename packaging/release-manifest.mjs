#!/usr/bin/env node
/**
 * Gera o manifesto das atualizações (latest.json) e a sua assinatura (latest.json.sig).
 *
 *   UPDATE_SIGNING_KEY="<PEM pkcs8 Ed25519>" \
 *     node packaging/release-manifest.mjs --dir out --version 1.2.0 \
 *       --base-url https://github.com/<dono>/meu-cloud-releases/releases/download/v1.2.0 \
 *       [--notes-file notas.md]
 *
 * O servidor instalado descarrega o latest.json, confirma a assinatura com a chave pública
 * embutida e só depois descarrega o instalador do seu sistema, verificando o SHA-256 indicado.
 * Assim, mesmo quem conseguisse escrever no repositório público não conseguia fazer instalar
 * uma versão falsa: sem a chave privada (só nos segredos do GitHub) a assinatura falha.
 *
 * A assinatura é sobre os bytes exatos do latest.json (Ed25519, base64 no .sig).
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  if (i === -1) {
    if (fallback === undefined) throw new Error(`Falta --${name}`);
    return fallback;
  }
  return process.argv[i + 1];
}

/** Nome do ficheiro -> plataforma (sistema-formato-arquitetura) que o servidor procura. */
export function platformOf(file) {
  const rules = [
    [/^MeuCloud-Setup-.+-x64\.exe$/, 'windows-x64'],
    [/^meu-cloud_.+_amd64\.deb$/, 'linux-deb-x64'],
    [/^meu-cloud_.+_arm64\.deb$/, 'linux-deb-arm64'],
    [/^meu-cloud-.+-linux-amd64\.tar\.gz$/, 'linux-tar-x64'],
    [/^meu-cloud-.+-linux-arm64\.tar\.gz$/, 'linux-tar-arm64'],
    [/^MeuCloud-.+-macos-arm64\.pkg$/, 'macos-arm64'],
    [/^MeuCloud-.+-macos-x86_64\.pkg$/, 'macos-x64'],
  ];
  for (const [re, platform] of rules) if (re.test(file)) return platform;
  return null;
}

export function buildManifest({ dir, version, baseUrl, notes, now = new Date() }) {
  const assets = {};
  for (const file of fs.readdirSync(dir).sort()) {
    const platform = platformOf(file);
    if (!platform) continue;
    const bytes = fs.readFileSync(path.join(dir, file));
    assets[platform] = {
      file,
      url: `${baseUrl}/${encodeURIComponent(file)}`,
      size: bytes.length,
      sha256: crypto.createHash('sha256').update(bytes).digest('hex'),
    };
  }
  if (Object.keys(assets).length === 0) throw new Error(`Nenhum instalador em ${dir}`);
  return { schema: 1, version, publishedAt: now.toISOString(), notes, assets };
}

if (import.meta.url === `file://${process.argv[1]}` || process.argv[1]?.endsWith('release-manifest.mjs')) {
  const dir = arg('dir');
  const version = arg('version').replace(/^v/, '');
  const baseUrl = arg('base-url').replace(/\/$/, '');
  const notesFile = arg('notes-file', '');
  const notes = notesFile && fs.existsSync(notesFile) ? fs.readFileSync(notesFile, 'utf8').trim() : '';
  const pem = process.env.UPDATE_SIGNING_KEY;
  if (!pem) throw new Error('Falta a variável UPDATE_SIGNING_KEY');

  const manifest = buildManifest({ dir, version, baseUrl, notes });
  const json = Buffer.from(JSON.stringify(manifest, null, 2) + '\n', 'utf8');
  const key = crypto.createPrivateKey(pem);
  const signature = crypto.sign(null, json, key).toString('base64');

  // Confirma com a chave pública derivada antes de publicar (apanha um segredo mal colado).
  if (!crypto.verify(null, json, crypto.createPublicKey(key), Buffer.from(signature, 'base64'))) {
    throw new Error('A assinatura não confirma');
  }
  fs.writeFileSync(path.join(dir, 'latest.json'), json);
  fs.writeFileSync(path.join(dir, 'latest.json.sig'), signature + '\n');
  const pub = crypto.createPublicKey(key).export({ type: 'spki', format: 'der' }).toString('base64');
  console.log(`latest.json ${version}: ${Object.keys(manifest.assets).join(', ')}`);
  console.log(`Chave pública: ${pub}`);
}
