import crypto from 'node:crypto';
import type { FileHandle } from 'node:fs/promises';

/**
 * Variable-size, content-defined chunks (FastCDC, Xia et al. 2016/2020).
 *
 * With fixed 4 MB blocks, inserting one byte at the start of a large file shifts everything and
 * changes every block from there to the end: the backup re-uploads the whole file. Here a cut
 * happens where a "rolling hash" of the last 32 bytes hits a pattern: it depends only on the
 * surrounding content, so after an edit the cuts fall in the same
 * places again and only the chunks around the edit change.
 *
 * Min 1 MB, average ~4 MB, max 12 MB. "Normalized": before the average cutting is harder,
 * after it easier — sizes cluster more tightly around the average.
 *
 * The backup format doesn't change: a file is still a list of chunks (restore just
 * joins them in order). Old fixed-block backups remain readable.
 */
export const MIN_CHUNK = 1024 * 1024;
export const AVG_CHUNK = 4 * 1024 * 1024;
export const MAX_CHUNK = 12 * 1024 * 1024;

// Masks over the top bits of the 32-bit hash (the ones that depend on more bytes).
// Average 4 MB = 2^22: 24 bits before the average (harder), 20 bits after (easier).
const topBits = (n: number) => (0xffffffff << (32 - n)) >>> 0;
const MASK_HARD = topBits(24);
const MASK_EASY = topBits(20);

/**
 * The "gear" table (256 32-bit numbers) that mixes each byte into the hash. Derived from a
 * secret backup key (as in Borg): with a public table, chunk sizes — which the
 * destination sees — could reveal that the backup contains a known file.
 */
export function gearTable(secret: Buffer): Uint32Array {
  const bytes = Buffer.from(crypto.hkdfSync('sha256', secret, 'meu-cloud', 'fastcdc-gear', 1024));
  const gear = new Uint32Array(256);
  for (let i = 0; i < 256; i++) gear[i] = bytes.readUInt32LE(i * 4);
  return gear;
}

/**
 * Where to cut the next chunk of `buf[start..end)`. May only be called with at least
 * MAX_CHUNK bytes available, or with the rest of the file (`end` = end of file).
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

/** Reads the file and yields its chunks one by one (each chunk is a new Buffer). */
export async function* chunksOf(handle: FileHandle, gear: Uint32Array): AsyncGenerator<Buffer> {
  // Room for one max-size chunk plus one read (leftover bytes move to the start).
  const buf = Buffer.allocUnsafe(MAX_CHUNK * 2);
  let start = 0;
  let end = 0;
  let eof = false;
  for (;;) {
    // Fill until there's a full max-size chunk ahead (or the file ends).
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
