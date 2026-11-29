import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export interface PemPair {
  cert: string;
  key: string;
}

/**
 * Gera um certificado autoassinado (com `openssl`) para os testes. Nunca fala com
 * a Let's Encrypt nem com a Tailscale.
 */
export function makeCert(names: string[], days = 30): PemPair {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'meu-cloud-cert-'));
  try {
    execFileSync(
      'openssl',
      [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-keyout',
        path.join(dir, 'key.pem'),
        '-out',
        path.join(dir, 'cert.pem'),
        '-days',
        String(days),
        '-subj',
        '/CN=teste',
        '-addext',
        `subjectAltName=${names.map((n) => `DNS:${n}`).join(',')}`,
      ],
      { env: { ...process.env, MSYS_NO_PATHCONV: '1' }, stdio: 'pipe' },
    );
    return {
      cert: fs.readFileSync(path.join(dir, 'cert.pem'), 'utf8'),
      key: fs.readFileSync(path.join(dir, 'key.pem'), 'utf8'),
    };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
