import fs from 'node:fs';
import path from 'node:path';

/**
 * Grava o código do assistente em `<CONFIG_DIR>/setup-code.txt` (1.ª linha: o código; 2.ª: o
 * endereço). Instalado como serviço não há janela onde o ver: os instaladores leem este ficheiro.
 * Só o dono o lê (0600; no Windows a pasta já é só para administradores). Devolve o caminho.
 */
export function writeSetupCode(dir: string, code: string, port: number): string {
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, 'setup-code.txt');
  fs.writeFileSync(file, `${code}\nhttp://localhost:${port}\n`, { mode: 0o600 });
  // `mode` só conta ao criar: se o ficheiro já existia, restringe-o na mesma.
  fs.chmodSync(file, 0o600);
  return file;
}
