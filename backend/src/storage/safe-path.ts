import fs from 'node:fs';
import path from 'node:path';
import { AppError } from '../errors/app-error.ts';

/**
 * Converte um caminho relativo vindo do cliente (ex.: "fotos/2024") num caminho
 * absoluto que fica OBRIGATORIAMENTE dentro de `base`.
 * Bloqueia tentativas de fuga como "../outro-utilizador" ou "../../etc".
 */
export function resolveInside(base: string, relative = ''): string {
  if (relative.includes('\0')) throw new AppError('INVALID_PATH');
  const absolute = path.resolve(base, '.' + path.sep + relative);
  if (absolute !== base && !absolute.startsWith(base + path.sep)) {
    throw new AppError('INVALID_PATH');
  }
  return absolute;
}

/** Caminho relativo (sempre com "/") de `absolute` em relação a `base`. */
export function toRelative(base: string, absolute: string): string {
  return path.relative(base, absolute).split(path.sep).join('/');
}

// Os caracteres de controlo (\x00-\x1f) são intencionais: é o que queremos bloquear.
// eslint-disable-next-line no-control-regex
const FORBIDDEN_CHARS = /[<>:"/\\|?*\x00-\x1f]/g;
// Nomes reservados no Windows (não podem ser usados como nome de ficheiro)
const WINDOWS_RESERVED = /^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$/i;
const MAX_NAME_LENGTH = 255;

/**
 * Limpa um nome de ficheiro/pasta: remove caminhos e caracteres proibidos.
 * Funciona igual em Windows e Linux (o servidor final é Linux, o de testes é Windows).
 */
export function sanitizeName(name: string): string {
  const base = name.split(/[/\\]/).pop() ?? '';
  const clean = base
    .replace(FORBIDDEN_CHARS, '_')
    .trim()
    .replace(/[. ]+$/, '');
  if (!clean || clean === '.' || clean === '..' || WINDOWS_RESERVED.test(clean)) {
    throw new AppError('INVALID_NAME', { details: { name } });
  }
  if (Buffer.byteLength(clean) > MAX_NAME_LENGTH) {
    throw new AppError('INVALID_NAME', { message: 'Nome demasiado comprido', details: { name } });
  }
  return clean;
}

/** Se "foto.jpg" já existir em `dir`, devolve "foto (1).jpg", "foto (2).jpg", ... */
export function uniqueName(dir: string, name: string): string {
  const ext = path.extname(name);
  const stem = path.basename(name, ext);
  let candidate = name;
  for (let i = 1; fs.existsSync(path.join(dir, candidate)); i++) {
    candidate = `${stem} (${i})${ext}`;
  }
  return candidate;
}
