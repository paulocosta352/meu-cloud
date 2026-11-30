import crypto from 'node:crypto';
import type { FileHandle } from 'node:fs/promises';

/**
 * Blocos de tamanho variável, cortados pelo conteúdo (FastCDC, Xia et al. 2016/2020).
 *
 * Com blocos fixos de 4 MB, inserir um byte no início de um ficheiro grande desloca tudo e
 * muda todos os blocos daí até ao fim: o backup reenvia o ficheiro inteiro. Aqui o corte
 * acontece onde um "hash rolante" dos últimos 32 bytes calha num padrão: depende só do
 * conteúdo à volta, por isso, depois de uma alteração, os cortes voltam a cair nos mesmos
 * sítios e só os blocos à volta da alteração mudam.
 *
 * Mínimo 1 MB, média ~4 MB, máximo 12 MB. "Normalizado": antes da média é mais difícil cortar,
 * depois é mais fácil — os tamanhos ficam mais concentrados à volta da média.
 *
 * O formato do backup não muda: um ficheiro continua a ser uma lista de blocos (o restauro só
 * os junta por ordem). Backups antigos, de blocos fixos, continuam a ler-se.
 */
export const MIN_CHUNK = 1024 * 1024;
export const AVG_CHUNK = 4 * 1024 * 1024;
export const MAX_CHUNK = 12 * 1024 * 1024;

// Máscaras sobre os bits de cima do hash de 32 bits (os que dependem de mais bytes).
// Média 4 MB = 2^22: 24 bits antes da média (mais difícil), 20 bits depois (mais fácil).
const topBits = (n: number) => (0xffffffff << (32 - n)) >>> 0;
const MASK_HARD = topBits(24);
const MASK_EASY = topBits(20);

/**
 * A tabela "gear" (256 números de 32 bits) que mistura cada byte no hash. Vem de uma chave
 * secreta do backup (como no Borg): com uma tabela pública, os tamanhos dos blocos — que o
 * destino vê — podiam denunciar que o backup tem um ficheiro conhecido.
 */
export function gearTable(secret: Buffer): Uint32Array {
  const bytes = Buffer.from(crypto.hkdfSync('sha256', secret, 'meu-cloud', 'fastcdc-gear', 1024));
  const gear = new Uint32Array(256);
  for (let i = 0; i < 256; i++) gear[i] = bytes.readUInt32LE(i * 4);
  return gear;
}

/**
 * Onde cortar o próximo bloco de `buf[start..end)`. Só se pode chamar com pelo menos
 * MAX_CHUNK bytes disponíveis, ou com o resto do ficheiro (`end` = fim do ficheiro).
 */
export function cutPoint(gear: Uint32Array, buf: Uint8Array, start: number, end: number): number {
  const n = end - start;
  if (n <= MIN_CHUNK) return n;
  const limit = Math.min(n, MAX_CHUNK);
  const normal = Math.min(AVG_CHUNK, limit);
  let hash = 0;
  let i = MIN_CHUNK;
  for (; i < normal; i++) {
    hash = ((hash << 1) + gear[buf[start + i]!]!) >>> 0;
    if ((hash & MASK_HARD) === 0) return i + 1;
  }
  for (; i < limit; i++) {
    hash = ((hash << 1) + gear[buf[start + i]!]!) >>> 0;
    if ((hash & MASK_EASY) === 0) return i + 1;
  }
  return limit;
}

/** Lê o ficheiro e devolve os blocos, um a um (cada bloco é um Buffer novo). */
export async function* chunksOf(handle: FileHandle, gear: Uint32Array): AsyncGenerator<Buffer> {
  // Espaço para um bloco máximo e mais uma leitura (os bytes que sobram passam para o início).
  const buf = Buffer.allocUnsafe(MAX_CHUNK * 2);
  let start = 0;
  let end = 0;
  let eof = false;
  for (;;) {
    // Encher até haver um bloco máximo à frente (ou o ficheiro acabar).
    while (!eof && end - start < MAX_CHUNK) {
      if (end === buf.length) {
        buf.copy(buf, 0, start, end);
        end -= start;
        start = 0;
      }
      const { bytesRead } = await handle.read(buf, end, buf.length - end, null);
      if (bytesRead === 0) eof = true;
      end += bytesRead;
    }
    if (start === end) return;
    const cut = cutPoint(gear, buf, start, end);
    yield Buffer.from(buf.subarray(start, start + cut));
    start += cut;
  }
}
