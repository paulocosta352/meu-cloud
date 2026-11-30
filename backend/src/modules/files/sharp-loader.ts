import { execFile } from 'node:child_process';
import { createRequire } from 'node:module';
import type SharpType from 'sharp';

export type Sharp = typeof SharpType;

/**
 * Carrega o `sharp` (miniaturas) só se funcionar NESTE processador.
 *
 * O motor de imagens que o sharp traz já compilado para Linux x64 exige SSE4.2. Num processador
 * antigo (ex.: AMD E2-1800, 2011) carregá-lo dá "Illegal instruction" — um sinal que mata o
 * processo inteiro e que nenhum try/catch apanha. Por isso experimenta-se primeiro num processo
 * à parte: se esse morrer, o meu-cloud arranca na mesma, só sem miniaturas.
 *
 * Feito uma vez por processo (o resultado fica guardado).
 */
let cached: Promise<Sharp | null> | null = null;

export function loadSharp(probe: () => Promise<boolean> = probeSharp): Promise<Sharp | null> {
  cached ??= (async () => {
    if (!(await probe())) {
      console.warn(
        'meu-cloud: o processador não suporta a biblioteca de imagens (sharp); as miniaturas ficam desligadas.',
      );
      return null;
    }
    try {
      return (await import('sharp')).default;
    } catch {
      return null;
    }
  })();
  return cached;
}

/** Só para os testes: esquece o resultado guardado. */
export function resetSharpForTests(): void {
  cached = null;
}

/** Carrega o sharp e faz uma imagem de 1×1 num processo à parte. true = funciona. */
export function probeSharp(): Promise<boolean> {
  let entry: string;
  try {
    // O caminho da versão CommonJS (o import.meta.resolve daria a .mjs, que o require não lê).
    entry = createRequire(import.meta.url).resolve('sharp');
  } catch {
    return Promise.resolve(false);
  }
  const script =
    `const s = require(${JSON.stringify(entry)});` +
    `s({ create: { width: 1, height: 1, channels: 3, background: '#000' } })` +
    `.png().toBuffer().then(() => process.exit(0), () => process.exit(1));`;
  return new Promise((resolve) => {
    // Um PC lento pode demorar uns segundos só a carregar a biblioteca.
    execFile(process.execPath, ['-e', script], { timeout: 30_000, windowsHide: true }, (err) =>
      resolve(err === null),
    );
  });
}
