import fs from 'node:fs';
import path from 'node:path';

/**
 * Writes the setup code to `<CONFIG_DIR>/setup-code.txt` (1st line: the code; 2nd: the
 * address). Installed as a service there's no window to show it in: the installers read this file.
 * Only the owner can read it (0600; on Windows the folder is already admin-only). Returns the path.
 */
export function writeSetupCode(dir: string, code: string, port: number): string {
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, 'setup-code.txt');
  fs.writeFileSync(file, `${code}\nhttp://localhost:${port}\n`, { mode: 0o600 });
  // `mode` only applies on creation: if the file already existed, restrict it anyway.
  fs.chmodSync(file, 0o600);
  return file;
}
