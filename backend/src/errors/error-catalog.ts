/**
 * Catálogo de TODOS os erros que a API pode devolver.
 *
 * Cada erro tem um código estável (em inglês, para a app usar em lógica e traduções) e o
 * estado HTTP. As mensagens estão nos ficheiros de frases (src/i18n/locales/*.json), com a
 * chave `error.<CÓDIGO>`, e vão na língua que o cliente pede em `Accept-Language`.
 * A app deve decidir o que fazer pelo `code`, nunca pela mensagem.
 */
export const ERROR_CATALOG = {
  // 400 — o pedido está mal feito
  VALIDATION_ERROR: { status: 400 },
  INVALID_PATH: { status: 400 },
  INVALID_NAME: { status: 400 },
  NOT_A_FOLDER: { status: 400 },
  NOT_A_FILE: { status: 400 },
  NO_FILES_UPLOADED: { status: 400 },
  INVITE_INVALID: { status: 400 },
  CANNOT_DELETE_ROOT: { status: 400 },
  INVALID_DESTINATION: { status: 400 },
  CANNOT_RENAME_ROOT: { status: 400 },
  BACKUP_WRONG_PASSWORD: { status: 400 },
  ACCESS_DOMAIN_INVALID: { status: 400 },
  DISKS_INVALID_NAME: { status: 400 },
  GAMEDISK_INVALID_INITIATOR: { status: 400 },
  GAMEDISK_INVALID_LOCATION: { status: 400 },
  DISKS_INVALID_CHOICE: { status: 400 },
  DISKS_HAS_DATA: { status: 400 },
  DISKS_CONFIRM_MISMATCH: { status: 400 },
  DISKS_WRONG_PASSWORD: { status: 400 },
  BACKUP_INSIDE_STORAGE: { status: 400 },
  CANNOT_SHARE_WITH_SELF: { status: 400 },
  LAST_ADMIN: { status: 409 },
  CANNOT_DELETE_SELF: { status: 400 },
  STORAGE_PATH_INVALID: { status: 400 },
  VERSIONS_UNAVAILABLE: { status: 400 },
  RESET_CODE_INVALID: { status: 400 },

  // 401 / 403 — autenticação e permissões
  SETUP_CODE_INVALID: { status: 401 },
  UNAUTHENTICATED: { status: 401 },
  INVALID_CREDENTIALS: { status: 401 },
  INVALID_CURRENT_PASSWORD: { status: 401 },
  FORBIDDEN: { status: 403 },
  LINK_PASSWORD_REQUIRED: { status: 401 },
  LINK_PASSWORD_WRONG: { status: 401 },

  // 404 / 409 — recursos
  ROUTE_NOT_FOUND: { status: 404 },
  BACKUP_NOT_FOUND: { status: 404 },
  DISKS_POOL_NOT_FOUND: { status: 404 },
  GAMEDISK_NOT_FOUND: { status: 404 },
  BACKUP_SNAPSHOT_NOT_FOUND: { status: 404 },
  BACKUP_BUSY: { status: 409 },
  ACCESS_TAILSCALE_MISSING: { status: 409 },
  DISKS_NOT_ALLOWED: { status: 409 },
  DISKS_CHANGED: { status: 409 },
  DISKS_PLAN_EXPIRED: { status: 409 },
  DISKS_BUSY: { status: 409 },
  GAMEDISK_UNSUPPORTED: { status: 409 },
  GAMEDISK_EXISTS: { status: 409 },
  UPDATE_NOT_SUPPORTED: { status: 409 },
  UPDATE_IN_PROGRESS: { status: 409 },
  UPDATE_NONE: { status: 409 },
  GAMEDISK_IN_USE: { status: 409 },
  DISKS_NOT_PRIVILEGED: { status: 409 },
  ACCESS_TAILSCALE_OFF: { status: 409 },
  ACCESS_TAILSCALE_HTTPS_OFF: { status: 409 },
  ACCESS_PORT80_BUSY: { status: 409 },
  BACKUP_SECRETS_UNREADABLE: { status: 409 },
  FILE_NOT_FOUND: { status: 404 },
  USER_NOT_FOUND: { status: 404 },
  INVITE_NOT_FOUND: { status: 404 },
  UPLOAD_NOT_FOUND: { status: 404 },
  TRASH_ITEM_NOT_FOUND: { status: 404 },
  VERSION_NOT_FOUND: { status: 404 },
  REQUEST_NOT_FOUND: { status: 404 },
  VAULT_NOT_FOUND: { status: 404 },
  SHARE_NOT_FOUND: { status: 404 },
  LINK_NOT_FOUND: { status: 404 },
  SETUP_DONE: { status: 409 },
  MIGRATION_RUNNING: { status: 409 },
  MIGRATION_NOT_RUNNING: { status: 409 },
  ALREADY_EXISTS: { status: 409 },
  UPLOAD_CONFLICT: { status: 409 },
  USERNAME_TAKEN: { status: 409 },
  EMAIL_TAKEN: { status: 409 },

  // 413 / 416 / 429 — limites
  FILE_TOO_LARGE: { status: 413 },
  TOO_MANY_FILES: { status: 413 },
  QUOTA_EXCEEDED: { status: 413 },
  RANGE_NOT_SATISFIABLE: { status: 416 },
  PREVIEW_UNAVAILABLE: { status: 415 },
  RATE_LIMITED: { status: 429 },

  // 5xx — problemas do servidor
  INTERNAL_ERROR: { status: 500 },
  INTERNET_TEST_FAILED: { status: 502 },
  UPDATE_CHECK_FAILED: { status: 502 },
  UPDATE_BAD_SIGNATURE: { status: 502 },
  UPDATE_INSTALL_FAILED: { status: 502 },
  BACKUP_TARGET_FAILED: { status: 502 },
  GAMEDISK_FAILED: { status: 502 },
  STORAGE_READ_ONLY: { status: 503 },
  EXTERNAL_UNAVAILABLE: { status: 503 },
  STORAGE_UNAVAILABLE: { status: 503 },
} as const satisfies Record<string, { status: number }>;

export type ErrorCode = keyof typeof ERROR_CATALOG;
