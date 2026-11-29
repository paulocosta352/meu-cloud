import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const LOCK = path.join(os.tmpdir(), 'meu-cloud-tests-port80.lock');

/**
 * Os testes do acesso podem abrir a porta 80 (a do domínio público). Os ficheiros de teste
 * correm em paralelo, por isso quem a usa pede primeiro este "trinco" (um ficheiro criado
 * em exclusivo) e devolve-o no fim. Devolve a função que o liberta.
 */
export async function acquirePort80Lock(timeoutMs = 120_000): Promise<() => void> {
  const started = Date.now();
  for (;;) {
    try {
      const fd = fs.openSync(LOCK, 'wx');
      fs.closeSync(fd);
      return () => fs.rmSync(LOCK, { force: true });
    } catch {
      // Trinco abandonado (teste anterior interrompido): apaga-o.
      try {
        if (Date.now() - fs.statSync(LOCK).mtimeMs > 60_000) fs.rmSync(LOCK, { force: true });
      } catch {
        // desapareceu entretanto: tenta outra vez
      }
      if (Date.now() - started > timeoutMs) throw new Error('trinco da porta 80 ocupado');
      await new Promise((r) => setTimeout(r, 50));
    }
  }
}
