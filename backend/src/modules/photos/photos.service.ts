import fsp from 'node:fs/promises';
import path from 'node:path';
import exifr from 'exifr';
import { transaction, type Database } from '../../database/database.ts';
import { mimeTypeFor } from '../../storage/mime-types.ts';
import type { Space, StorageLayout } from '../../storage/storage-layout.ts';
import type { SpaceContext } from '../files/files.service.ts';
import { kindOf } from '../analysis/analysis.service.ts';

/** Rows written per transaction while indexing. */
const WRITE_BATCH = 200;

/** A photo or video in the index. */
export interface PhotoItem {
  path: string;
  kind: 'image' | 'video';
  mimeType: string;
  /** When it was taken (EXIF) or, failing that, the file date. */
  takenAt: string;
  lat: number | null;
  lon: number | null;
}

export interface PhotosStatus {
  state: 'idle' | 'scanning' | 'done' | 'failed';
  scannedFiles: number;
  indexed: number;
  error: string | null;
  finishedAt: string | null;
}

interface Row {
  path: string;
  kind: 'image' | 'video';
  size: number;
  mtime: string;
  taken_at: string;
  lat: number | null;
  lon: number | null;
}

/** Which EXIF data is read (only these: the rest of the file isn't even read). */
const EXIF_PICK = [
  'DateTimeOriginal',
  'CreateDate',
  'GPSLatitude',
  'GPSLongitude',
  'GPSLatitudeRef',
  'GPSLongitudeRef',
];

/** Bytes read from the start of each photo for EXIF (cameras put it at the beginning). */
const EXIF_BYTES = 256 * 1024;

/** Reads a photo's capture date and location (GPS). Without EXIF, returns empty. */
export async function readExif(
  file: string,
): Promise<{ takenAt?: Date; lat?: number; lon?: number }> {
  try {
    // Read only the start (where the camera stores EXIF) and pass the bytes to exifr: exifr's own
    // file reading doesn't work on Node 26 (it uses the old fs API).
    const handle = await fsp.open(file, 'r');
    let head: Buffer;
    try {
      const buffer = Buffer.alloc(EXIF_BYTES);
      const { bytesRead } = await handle.read(buffer, 0, EXIF_BYTES, 0);
      head = buffer.subarray(0, bytesRead);
    } finally {
      await handle.close();
    }
    const data = (await exifr.parse(head, { pick: EXIF_PICK, gps: true })) as
      | { DateTimeOriginal?: Date; CreateDate?: Date; latitude?: number; longitude?: number }
      | undefined;
    if (!data) return {};
    const takenAt = data.DateTimeOriginal ?? data.CreateDate;
    const valid = (n: unknown): n is number => typeof n === 'number' && Number.isFinite(n);
    return {
      takenAt: takenAt instanceof Date && !Number.isNaN(takenAt.getTime()) ? takenAt : undefined,
      lat: valid(data.latitude) ? data.latitude : undefined,
      lon: valid(data.longitude) ? data.longitude : undefined,
    };
  } catch {
    return {};
  }
}

/**
 * Photos: timeline (by capture date) and map (by camera GPS).
 *
 * A DB index stores, for each photo and video, the date and location read from EXIF. On
 * re-scan only what changed (different size or date) is read again, so reopening Photos
 * is fast. Videos and photos without EXIF get the file date.
 */
export class PhotosService {
  private readonly db: Database;
  private readonly layout: StorageLayout;
  private readonly jobs = new Map<string, PhotosStatus>();

  constructor(db: Database, layout: StorageLayout) {
    this.db = db;
    this.layout = layout;
  }

  /** In the index, the shared space belongs to "owner" 0. */
  private static owner(ctx: { space: Space; userId: number }): number {
    return ctx.space === 'shared' ? 0 : ctx.userId;
  }

  private static key(ctx: { space: Space; userId: number }): string {
    return `${ctx.space}:${PhotosService.owner(ctx)}`;
  }

  status(ctx: SpaceContext): PhotosStatus {
    return (
      this.jobs.get(PhotosService.key(ctx)) ?? {
        state: 'idle',
        scannedFiles: 0,
        indexed: this.count(ctx),
        error: null,
        finishedAt: null,
      }
    );
  }

  /** Updates the index in the background (if already running, returns the current state). */
  async scan(ctx: SpaceContext): Promise<PhotosStatus> {
    const key = PhotosService.key(ctx);
    const current = this.jobs.get(key);
    if (current?.state === 'scanning') return current;
    const base = await this.layout.spaceRoot(ctx.space, ctx.userId);
    const status: PhotosStatus = {
      state: 'scanning',
      scannedFiles: 0,
      indexed: this.count(ctx),
      error: null,
      finishedAt: null,
    };
    this.jobs.set(key, status);
    void this.run(ctx, base, status);
    return status;
  }

  /** Months with photos (most recent first), with how many each has. */
  months(ctx: SpaceContext): { year: number; month: number; count: number }[] {
    const rows = this.db
      .prepare(
        `SELECT substr(taken_at, 1, 7) AS ym, COUNT(*) AS n FROM photo_index
          WHERE space = ? AND owner_id = ? GROUP BY ym ORDER BY ym DESC`,
      )
      .all(ctx.space, PhotosService.owner(ctx)) as { ym: string; n: number }[];
    return rows.map((r) => ({
      year: Number(r.ym.slice(0, 4)),
      month: Number(r.ym.slice(5, 7)),
      count: r.n,
    }));
  }

  /** Photos from newest to oldest (or from a single month), in pages. */
  timeline(
    ctx: SpaceContext,
    options: { year?: number; month?: number; limit: number; offset: number },
  ): { items: PhotoItem[]; total: number } {
    const where = ['space = ?', 'owner_id = ?'];
    const params: (string | number)[] = [ctx.space, PhotosService.owner(ctx)];
    if (options.year !== undefined) {
      const prefix =
        options.month !== undefined
          ? `${options.year}-${String(options.month).padStart(2, '0')}`
          : String(options.year);
      where.push('taken_at LIKE ?');
      params.push(`${prefix}%`);
    }
    const sql = where.join(' AND ');
    const total = (
      this.db.prepare(`SELECT COUNT(*) AS n FROM photo_index WHERE ${sql}`).get(...params) as {
        n: number;
      }
    ).n;
    const rows = this.db
      .prepare(
        `SELECT * FROM photo_index WHERE ${sql}
          ORDER BY taken_at DESC, path LIMIT ? OFFSET ?`,
      )
      .all(...params, options.limit, options.offset) as unknown as Row[];
    return { items: rows.map(toItem), total };
  }

  /** Photos with a location, for the map. */
  places(ctx: SpaceContext, limit = 10_000): PhotoItem[] {
    const rows = this.db
      .prepare(
        `SELECT * FROM photo_index
          WHERE space = ? AND owner_id = ? AND lat IS NOT NULL AND lon IS NOT NULL
          ORDER BY taken_at DESC LIMIT ?`,
      )
      .all(ctx.space, PhotosService.owner(ctx), limit) as unknown as Row[];
    return rows.map(toItem);
  }

  private count(ctx: { space: Space; userId: number }): number {
    return (
      this.db
        .prepare('SELECT COUNT(*) AS n FROM photo_index WHERE space = ? AND owner_id = ?')
        .get(ctx.space, PhotosService.owner(ctx)) as { n: number }
    ).n;
  }

  private async run(ctx: SpaceContext, base: string, status: PhotosStatus): Promise<void> {
    const owner = PhotosService.owner(ctx);
    try {
      const known = new Map<string, { size: number; mtime: string }>();
      const rows = this.db
        .prepare('SELECT path, size, mtime FROM photo_index WHERE space = ? AND owner_id = ?')
        .all(ctx.space, owner) as { path: string; size: number; mtime: string }[];
      for (const r of rows) known.set(r.path, { size: r.size, mtime: r.mtime });

      const seen = new Set<string>();
      const upsert = this.db.prepare(
        `INSERT INTO photo_index (space, owner_id, path, kind, size, mtime, taken_at, lat, lon)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (space, owner_id, path) DO UPDATE SET
           kind = excluded.kind, size = excluded.size, mtime = excluded.mtime,
           taken_at = excluded.taken_at, lat = excluded.lat, lon = excluded.lon`,
      );
      // Rows are written in batches, each batch in one transaction (one commit per batch, not
      // per photo). The transaction is synchronous: no other request writes in the middle of it.
      type Pending = [
        string,
        number,
        string,
        string,
        number,
        string,
        string,
        number | null,
        number | null,
      ];
      let pending: Pending[] = [];
      const flush = () => {
        if (pending.length === 0) return;
        const batch = pending;
        pending = [];
        transaction(this.db, () => {
          for (const row of batch) upsert.run(...row);
        });
      };
      const walk = async (dir: string): Promise<void> => {
        const entries = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
        for (const entry of entries) {
          const full = path.join(dir, entry.name);
          if (entry.isSymbolicLink() || entry.name.endsWith('.part')) continue;
          if (entry.isDirectory()) {
            await walk(full);
            continue;
          }
          const kind = kindOf(entry.name);
          if (!entry.isFile() || (kind !== 'image' && kind !== 'video')) continue;
          const stat = await fsp.stat(full).catch(() => null);
          if (!stat) continue;
          status.scannedFiles++;
          const rel = path.relative(base, full).split(path.sep).join('/');
          seen.add(rel);
          const mtime = stat.mtime.toISOString();
          const before = known.get(rel);
          if (before && before.size === stat.size && before.mtime === mtime) continue;
          const exif = kind === 'image' ? await readExif(full) : {};
          pending.push([
            ctx.space,
            owner,
            rel,
            kind,
            stat.size,
            mtime,
            (exif.takenAt ?? stat.mtime).toISOString(),
            exif.lat ?? null,
            exif.lon ?? null,
          ]);
          if (pending.length >= WRITE_BATCH) flush();
        }
      };
      await walk(base);
      flush();

      // Whatever disappeared (deleted, renamed) leaves the index.
      const remove = this.db.prepare(
        'DELETE FROM photo_index WHERE space = ? AND owner_id = ? AND path = ?',
      );
      transaction(this.db, () => {
        for (const p of known.keys()) if (!seen.has(p)) remove.run(ctx.space, owner, p);
      });

      status.indexed = this.count(ctx);
      status.state = 'done';
      status.finishedAt = new Date().toISOString();
    } catch (err) {
      status.state = 'failed';
      status.error = err instanceof Error ? err.message : String(err);
    }
  }
}

function toItem(r: Row): PhotoItem {
  return {
    path: r.path,
    kind: r.kind,
    mimeType: mimeTypeFor(r.path),
    takenAt: r.taken_at,
    lat: r.lat,
    lon: r.lon,
  };
}
