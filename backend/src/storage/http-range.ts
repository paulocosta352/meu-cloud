export interface ByteRange {
  start: number;
  /** Inclusivo. */
  end: number;
}

/**
 * Interpreta o cabeçalho HTTP `Range` (ex.: "bytes=0-1023").
 * É isto que permite ver vídeos a saltar para o meio e retomar downloads.
 *
 * Devolve:
 *  - `null`            -> sem Range (ou formato que ignoramos) — enviar o ficheiro todo;
 *  - `ByteRange`       -> enviar só esse intervalo (HTTP 206);
 *  - `'unsatisfiable'` -> intervalo fora do ficheiro (HTTP 416).
 */
export function parseRange(
  header: string | undefined,
  size: number,
): ByteRange | null | 'unsatisfiable' {
  if (!header) return null;

  // Só suportamos um intervalo; vários intervalos podem ser ignorados (RFC 9110).
  const match = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!match) return null;
  const [, startStr = '', endStr = ''] = match;
  if (startStr === '' && endStr === '') return null;

  // "bytes=-500" -> os últimos 500 bytes
  if (startStr === '') {
    const suffix = Number(endStr);
    if (suffix === 0 || size === 0) return 'unsatisfiable';
    return { start: Math.max(0, size - suffix), end: size - 1 };
  }

  const start = Number(startStr);
  if (endStr !== '' && Number(endStr) < start) return null; // sintaxe inválida: ignorar
  if (start >= size) return 'unsatisfiable';
  const requestedEnd = endStr === '' ? size - 1 : Number(endStr);
  return { start, end: Math.min(requestedEnd, size - 1) };
}
