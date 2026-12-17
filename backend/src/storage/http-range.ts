export interface ByteRange {
  start: number;
  /** Inclusive. */
  end: number;
}

/**
 * Parses the HTTP `Range` header (e.g. "bytes=0-1023").
 * This is what enables seeking in videos and resuming downloads.
 *
 * Returns:
 *  - `null`            -> no Range (or a format we ignore) — send the whole file;
 *  - `ByteRange`       -> send only that range (HTTP 206);
 *  - `'unsatisfiable'` -> range outside the file (HTTP 416).
 */
export function parseRange(
  header: string | undefined,
  size: number,
): ByteRange | null | 'unsatisfiable' {
  if (!header) return null;

  // Only a single range is supported; multiple ranges may be ignored (RFC 9110).
  const match = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!match) return null;
  const [, startStr = '', endStr = ''] = match;
  if (startStr === '' && endStr === '') return null;

  // "bytes=-500" -> the last 500 bytes
  if (startStr === '') {
    const suffix = Number(endStr);
    if (suffix === 0 || size === 0) return 'unsatisfiable';
    return { start: Math.max(0, size - suffix), end: size - 1 };
  }

  const start = Number(startStr);
  if (endStr !== '' && Number(endStr) < start) return null; // invalid syntax: ignore
  if (start >= size) return 'unsatisfiable';
  const requestedEnd = endStr === '' ? size - 1 : Number(endStr);
  return { start, end: Math.min(requestedEnd, size - 1) };
}
