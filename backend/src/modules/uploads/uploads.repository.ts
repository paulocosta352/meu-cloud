import type { Database } from '../../database/database.ts';
import type { Space } from '../../storage/storage-layout.ts';

/** Um envio retomável em curso. Quanto já chegou é o tamanho do ficheiro temporário. */
export interface PendingUpload {
  id: string;
  /** Quem enviou (só essa pessoa vê e continua o envio). */
  userId: number;
  /** Dono do espaço onde o ficheiro fica (outra pessoa, numa pasta partilhada). */
  ownerId: number;
  space: Space;
  /** Pasta de um disco juntada pelo admin (o ficheiro termina lá). */
  externalId?: number | null;
  /** "Substituir": o ficheiro com o mesmo nome passa a versão em vez de ficar "nome (1)". */
  replace?: boolean;
  /** Pasta de destino, relativa à raiz do espaço. */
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

/** Acesso à tabela `uploads`. Só SQL aqui. */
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

  /** Envios parados desde antes de [beforeIso] (abandonados). */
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
