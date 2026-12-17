import type { Database } from '../../database/database.ts';
import type { Space } from '../../storage/storage-layout.ts';

/** A resumable upload in progress. How much has arrived is the temporary file's size. */
export interface PendingUpload {
  id: string;
  /** Who is uploading (only that person sees and resumes the upload). */
  userId: number;
  /** Owner of the space where the file goes (someone else, in a shared folder). */
  ownerId: number;
  space: Space;
  /** Disk folder attached by the admin (the file ends up there). */
  externalId?: number | null;
  /** "Replace": the file with the same name becomes a version instead of becoming "name (1)". */
  replace?: boolean;
  /** Destination folder, relative to the space root. */
  folder: string;
  name: string;
  size: number;
  createdAt: string;
  updatedAt: string;
}

interface UploadRow {
  id: string;
  user_id: number;
  owner_id: number | null;
  external_id: number | null;
  replace_existing: number;
  space: Space;
  folder: string;
  name: string;
  size: number;
  created_at: string;
  updated_at: string;
}

function toUpload(row: UploadRow): PendingUpload {
  return {
    id: row.id,
    userId: row.user_id,
    ownerId: row.owner_id ?? row.user_id,
    externalId: row.external_id,
    replace: row.replace_existing === 1,
    space: row.space,
    folder: row.folder,
    name: row.name,
    size: row.size,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

/** Access to the `uploads` table. SQL only here. */
export class UploadsRepository {
  private readonly db: Database;

  constructor(db: Database) {
    this.db = db;
  }

  insert(upload: PendingUpload): void {
    this.db
      .prepare(
        `INSERT INTO uploads
           (id, user_id, owner_id, space, folder, name, size, created_at, updated_at, external_id,
            replace_existing)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .run(
        upload.id,
        upload.userId,
        upload.ownerId,
        upload.space,
        upload.folder,
        upload.name,
        upload.size,
        upload.createdAt,
        upload.updatedAt,
        upload.externalId ?? null,
        upload.replace ? 1 : 0,
      );
  }

  findById(id: string): PendingUpload | undefined {
    const row = this.db.prepare('SELECT * FROM uploads WHERE id = ?').get(id);
    return row ? toUpload(row as unknown as UploadRow) : undefined;
  }

  touch(id: string, nowIso: string): void {
    this.db.prepare('UPDATE uploads SET updated_at = ? WHERE id = ?').run(nowIso, id);
  }

  /** Uploads stalled since before [beforeIso] (abandoned). */
  staleBefore(beforeIso: string): PendingUpload[] {
    const rows = this.db.prepare('SELECT * FROM uploads WHERE updated_at < ?').all(beforeIso);
    return (rows as unknown as UploadRow[]).map(toUpload);
  }

  allIds(): Set<string> {
    const rows = this.db.prepare('SELECT id FROM uploads').all() as { id: string }[];
    return new Set(rows.map((r) => r.id));
  }

  delete(id: string): void {
    this.db.prepare('DELETE FROM uploads WHERE id = ?').run(id);
  }
}
