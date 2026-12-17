import fs from 'node:fs';
import path from 'node:path';
import { AppError } from '../errors/app-error.ts';

/**
 * Converts a client-supplied relative path (e.g. "fotos/2024") into an absolute
 * path that is GUARANTEED to stay inside `base`.
 * Blocks escape attempts like "../outro-utilizador" or "../../etc".
 */
export function resolveInside(base: string, relative = ''): string {
  if (relative.includes('\0')) throw new AppError('INVALID_PATH');
  const absolute = path.resolve(base, '.' + path.sep + relative);
  if (!isInside(base, absolute)) throw new AppError('INVALID_PATH');
  // The text is inside, but a symlink along the path could point outside
  // (e.g. in an external folder with a link to "/"). Confirm where it REALLY is.
  const realBase = realpathOrNull(base);
  const realTarget = realpathOfExisting(absolute);
  if (realBase && realTarget && !isInside(realBase, realTarget)) {
    throw new AppError('INVALID_PATH');
  }
  return absolute;
}

function isInside(base: string, target: string): boolean {
  const root = base.endsWith(path.sep) ? base : base + path.sep;
  return target === base || target.startsWith(root);
}

function realpathOrNull(p: string): string | null {
  try {
    return fs.realpathSync.native(p);
  } catch {
    return null;
  }
}

/**
 * Real path of the part that already exists (to create "a/b/novo", checks where "a/b" is).
 * Whatever doesn't exist yet is appended as-is. A "dangling" symlink (pointing to something that
 * doesn't exist yet) doesn't resolve either, but writing to it would create the file at the
 * link's target, possibly outside the folder: it's rejected.
 */
function realpathOfExisting(p: string): string | null {
  const rest: string[] = [];
  let current = p;
  for (;;) {
    const real = realpathOrNull(current);
    if (real) return path.join(real, ...rest.reverse());
    if (isSymlink(current)) throw new AppError('INVALID_PATH');
    const parent = path.dirname(current);
    if (parent === current) return null;
    rest.push(path.basename(current));
    current = parent;
  }
}

function isSymlink(p: string): boolean {
  try {
    return fs.lstatSync(p).isSymbolicLink();
  } catch {
    return false;
  }
}

/** Relative path (always with "/") of `absolute` with respect to `base`. */
export function toRelative(base: string, absolute: string): string {
  return path.relative(base, absolute).split(path.sep).join('/');
}

// The control characters (\x00-\x1f) are intentional: they're what we want to block.
// eslint-disable-next-line no-control-regex
const FORBIDDEN_CHARS = /[<>:"/\\|?*\x00-\x1f]/g;
// Reserved names on Windows (can't be used as file names)
const WINDOWS_RESERVED = /^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$/i;
const MAX_NAME_LENGTH = 255;

/**
 * Sanitizes a file/folder name: strips paths and forbidden characters.
 * Behaves the same on Windows and Linux (the production server is Linux, the test one is Windows).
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
    throw new AppError('INVALID_NAME', { key: 'error.nameTooLong', details: { name } });
  }
  return clean;
}

/** If "foto.jpg" already exists in `dir`, returns "foto (1).jpg", "foto (2).jpg", ... */
export function uniqueName(dir: string, name: string): string {
  const ext = path.extname(name);
  const stem = path.basename(name, ext);
  let candidate = name;
  for (let i = 1; fs.existsSync(path.join(dir, candidate)); i++) {
    candidate = `${stem} (${i})${ext}`;
  }
  return candidate;
}
