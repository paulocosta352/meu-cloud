import type { DatabaseSync } from 'node:sqlite';

/**
 * Migrações do esquema da base de dados, por ordem.
 *
 * REGRA: nunca alterar uma migração que já foi aplicada; acrescentar sempre uma nova
 * no fim da lista. A versão aplicada fica guardada em `PRAGMA user_version`.
 */
const MIGRATIONS: string[] = [
  // 1 — utilizadores e convites
  `
  CREATE TABLE users (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    username       TEXT    NOT NULL UNIQUE,
    password_hash  TEXT    NOT NULL,
    role           TEXT    NOT NULL CHECK (role IN ('user', 'admin')),
    -- Incrementa ao mudar a password: invalida todos os tokens antigos.
    token_version  INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
  );

  CREATE TABLE invites (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    -- Só se guarda o hash do código, nunca o código em si.
    code_hash   TEXT    NOT NULL UNIQUE,
    role        TEXT    NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
    created_by  INTEGER REFERENCES users(id) ON DELETE SET NULL,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    expires_at  TEXT    NOT NULL,
    used_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    used_at     TEXT
  );
  `,

  // 2 — email nas contas e recuperação de password
  `
  -- Opcional para as contas antigas; obrigatório no registo a partir daqui.
  ALTER TABLE users ADD COLUMN email TEXT;
  CREATE UNIQUE INDEX users_email_unique ON users (email) WHERE email IS NOT NULL;

  CREATE TABLE password_resets (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    -- Só o hash do código (o código vai por email e nunca é guardado).
    code_hash   TEXT    NOT NULL,
    created_at  TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    expires_at  TEXT    NOT NULL,
    -- Tentativas erradas: ao fim de N, o código deixa de valer.
    attempts    INTEGER NOT NULL DEFAULT 0,
    used_at     TEXT
  );
  CREATE INDEX password_resets_user ON password_resets (user_id);
  `,

  // 3 — quotas: limite por utilizador (NULL = sem limite) e definições gerais
  `
  ALTER TABLE users ADD COLUMN quota_bytes INTEGER CHECK (quota_bytes IS NULL OR quota_bytes >= 0);

  -- Definições do servidor (chave/valor), ex.: cloud_quota_bytes.
  CREATE TABLE settings (
    key    TEXT PRIMARY KEY,
    value  TEXT NOT NULL
  );
  `,

  // 4 — Lixo: itens apagados (o conteúdo fica em <storage>/trash/<id>/<nome>)
  `
  CREATE TABLE trash_items (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    space          TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    -- Dono do espaço pessoal; NULL no espaço partilhado.
    owner_id       INTEGER REFERENCES users(id) ON DELETE CASCADE,
    original_path  TEXT    NOT NULL,
    name           TEXT    NOT NULL,
    type           TEXT    NOT NULL CHECK (type IN ('file', 'folder')),
    size           INTEGER NOT NULL,
    files          INTEGER NOT NULL,
    deleted_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    deleted_at     TEXT    NOT NULL,
    expires_at     TEXT    NOT NULL
  );
  CREATE INDEX trash_items_expires ON trash_items (expires_at);
  `,

  // 5 — envios retomáveis (o conteúdo vai para <storage>/system/uploads/<id>.part)
  `
  CREATE TABLE uploads (
    id          TEXT    PRIMARY KEY,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    space       TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    folder      TEXT    NOT NULL,
    name        TEXT    NOT NULL,
    size        INTEGER NOT NULL CHECK (size >= 0),
    created_at  TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL
  );
  CREATE INDEX uploads_updated ON uploads (updated_at);
  `,

  // 6 — links públicos (o token NÃO é guardado: é derivado do id com um segredo)
  `
  CREATE TABLE share_links (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id       INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    space          TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    path           TEXT    NOT NULL,
    type           TEXT    NOT NULL CHECK (type IN ('file', 'folder')),
    password_hash  TEXT,
    created_at     TEXT    NOT NULL,
    expires_at     TEXT
  );
  CREATE INDEX share_links_owner ON share_links (owner_id);
  `,

  // 7 — pastas partilhadas com outras pessoas da cloud
  `
  CREATE TABLE folder_shares (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    -- Pasta no espaço PESSOAL do dono.
    path        TEXT    NOT NULL,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    can_edit    INTEGER NOT NULL DEFAULT 0,
    created_at  TEXT    NOT NULL,
    UNIQUE (owner_id, path, user_id)
  );
  CREATE INDEX folder_shares_user ON folder_shares (user_id);
  -- Envio para a pasta de outra pessoa: o ficheiro fica no espaço do dono.
  ALTER TABLE uploads ADD COLUMN owner_id INTEGER REFERENCES users(id) ON DELETE CASCADE;
  `,

  // 8 — favoritos (cada pessoa marca ficheiros/pastas do seu espaço pessoal ou do partilhado)
  `
  CREATE TABLE favorites (
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    space       TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    path        TEXT    NOT NULL,
    created_at  TEXT    NOT NULL,
    PRIMARY KEY (user_id, space, path)
  );
  `,

  // 9 — pastas que já existem nos discos, juntadas à cloud pelo admin (sem as copiar)
  `
  CREATE TABLE external_folders (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT    NOT NULL,
    -- Caminho absoluto no servidor (fora do armazenamento).
    path        TEXT    NOT NULL UNIQUE,
    -- Além das pessoas escolhidas: ninguém, todos só a ver, ou todos a editar.
    everyone    TEXT    NOT NULL DEFAULT 'none' CHECK (everyone IN ('none', 'view', 'edit')),
    created_at  TEXT    NOT NULL
  );
  CREATE TABLE external_access (
    folder_id   INTEGER NOT NULL REFERENCES external_folders(id) ON DELETE CASCADE,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    can_edit    INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (folder_id, user_id)
  );
  -- Envio para uma dessas pastas: termina lá, fora do armazenamento.
  ALTER TABLE uploads ADD COLUMN external_id INTEGER REFERENCES external_folders(id) ON DELETE CASCADE;
  `,

  // 10 — versões anteriores de ficheiros substituídos (o conteúdo fica em system/versions/<id>)
  `
  CREATE TABLE file_versions (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    space       TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    owner_id    INTEGER REFERENCES users(id) ON DELETE CASCADE,
    -- Caminho do ficheiro no espaço (relativo à raiz do espaço do dono).
    path        TEXT    NOT NULL,
    size        INTEGER NOT NULL,
    modified_at TEXT    NOT NULL,
    created_at  TEXT    NOT NULL
  );
  CREATE INDEX file_versions_path ON file_versions (space, owner_id, path);
  -- Envio com "Substituir": o ficheiro com o mesmo nome passa a versão.
  ALTER TABLE uploads ADD COLUMN replace_existing INTEGER NOT NULL DEFAULT 0;
  `,

  // 11 — pedidos de ficheiros: link para alguém sem conta enviar ficheiros para uma pasta
  `
  CREATE TABLE file_requests (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    space         TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    path          TEXT    NOT NULL,
    title         TEXT    NOT NULL,
    password_hash TEXT,
    created_at    TEXT    NOT NULL,
    expires_at    TEXT
  );
  CREATE INDEX file_requests_owner ON file_requests (owner_id);
  `,

  // 12 — índice das fotos (data em que foram tiradas e GPS, lidos do EXIF)
  `
  CREATE TABLE photo_index (
    space     TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    -- Dono do espaço pessoal; 0 no espaço partilhado.
    owner_id  INTEGER NOT NULL,
    path      TEXT    NOT NULL,
    kind      TEXT    NOT NULL CHECK (kind IN ('image', 'video')),
    size      INTEGER NOT NULL,
    mtime     TEXT    NOT NULL,
    taken_at  TEXT    NOT NULL,
    lat       REAL,
    lon       REAL,
    PRIMARY KEY (space, owner_id, path)
  );
  CREATE INDEX photo_index_taken ON photo_index (space, owner_id, taken_at);
  `,

  // 13 — pesquisa dentro dos ficheiros (texto de PDFs, Word e texto, num índice FTS5)
  `
  CREATE TABLE content_files (
    space     TEXT    NOT NULL CHECK (space IN ('personal', 'shared')),
    owner_id  INTEGER NOT NULL,
    path      TEXT    NOT NULL,
    size      INTEGER NOT NULL,
    mtime     TEXT    NOT NULL,
    PRIMARY KEY (space, owner_id, path)
  );
  -- Acentos ignorados: "ferias" encontra "férias".
  CREATE VIRTUAL TABLE content_fts USING fts5(
    space UNINDEXED, owner_id UNINDEXED, path UNINDEXED, body,
    tokenize = 'unicode61 remove_diacritics 2'
  );
  `,

  // 14 — cofre encriptado: os dados da chave (opacos, encriptados pela app)
  `
  CREATE TABLE vaults (
    user_id     INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    meta        TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL
  );
  `,

  // 15 — alertas da saúde dos discos (ativos: resolved_at NULL; um por problema)
  `
  CREATE TABLE health_alerts (
    id           INTEGER PRIMARY KEY,
    key          TEXT    NOT NULL,
    severity     TEXT    NOT NULL CHECK (severity IN ('warning', 'critical')),
    message_key  TEXT    NOT NULL,
    params       TEXT    NOT NULL,
    first_seen   TEXT    NOT NULL,
    last_seen    TEXT    NOT NULL,
    resolved_at  TEXT
  );
  CREATE UNIQUE INDEX health_alerts_active ON health_alerts (key) WHERE resolved_at IS NULL;
  `,

  // 16 — backup para fora: destinos (segredos encriptados), cache dos ficheiros e lista de backups
  `
  CREATE TABLE backup_targets (
    id               INTEGER PRIMARY KEY,
    name             TEXT    NOT NULL,
    kind             TEXT    NOT NULL CHECK (kind IN ('folder', 's3', 'sftp')),
    settings         TEXT    NOT NULL,
    secrets          TEXT    NOT NULL,
    schedule_hour    INTEGER CHECK (schedule_hour BETWEEN 0 AND 23),
    keep             INTEGER NOT NULL,
    created_at       TEXT    NOT NULL,
    last_run_at      TEXT,
    last_success_at  TEXT,
    last_error       TEXT
  );
  CREATE TABLE backup_files (
    target_id  INTEGER NOT NULL REFERENCES backup_targets(id) ON DELETE CASCADE,
    path       TEXT    NOT NULL,
    size       INTEGER NOT NULL,
    mtime_ms   INTEGER NOT NULL,
    chunks     TEXT    NOT NULL,
    PRIMARY KEY (target_id, path)
  );
  CREATE TABLE backup_snapshots (
    target_id   INTEGER NOT NULL REFERENCES backup_targets(id) ON DELETE CASCADE,
    name        TEXT    NOT NULL,
    created_at  TEXT    NOT NULL,
    files       INTEGER NOT NULL,
    bytes       INTEGER NOT NULL,
    PRIMARY KEY (target_id, name)
  );
  `,

  // 17 — língua de cada conta (para os emails irem na língua da app dessa pessoa)
  `
  ALTER TABLE users ADD COLUMN language TEXT;
  `,

  // 18 — que versão da Licença/Termos cada conta aceitou, e quando
  `
  ALTER TABLE users ADD COLUMN legal_version TEXT;
  ALTER TABLE users ADD COLUMN legal_accepted_at TEXT;
  `,
];

export function runMigrations(db: DatabaseSync): void {
  const row = db.prepare('PRAGMA user_version').get() as { user_version: number };
  const current = row.user_version;

  for (let version = current + 1; version <= MIGRATIONS.length; version++) {
    db.exec('BEGIN');
    try {
      db.exec(MIGRATIONS[version - 1]!);
      db.exec(`PRAGMA user_version = ${version}`);
      db.exec('COMMIT');
    } catch (err) {
      db.exec('ROLLBACK');
      throw err;
    }
  }
}
