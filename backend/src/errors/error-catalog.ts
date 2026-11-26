/**
 * Catálogo de TODOS os erros que a API pode devolver.
 *
 * Cada erro tem um código estável (em inglês, para a app usar em lógica e traduções),
 * o estado HTTP e uma mensagem por defeito em português.
 * A app deve decidir o que fazer pelo `code`, nunca pela mensagem.
 */
export const ERROR_CATALOG = {
  // 400 — o pedido está mal feito
  VALIDATION_ERROR: { status: 400, message: 'Pedido inválido' },
  INVALID_PATH: { status: 400, message: 'Caminho inválido' },
  INVALID_NAME: { status: 400, message: 'Nome inválido' },
  NOT_A_FOLDER: { status: 400, message: 'O caminho não é uma pasta' },
  NOT_A_FILE: { status: 400, message: 'O caminho não é um ficheiro' },
  NO_FILES_UPLOADED: { status: 400, message: 'Nenhum ficheiro enviado' },
  INVITE_INVALID: { status: 400, message: 'Convite inválido, expirado ou já utilizado' },
  CANNOT_DELETE_ROOT: { status: 400, message: 'Não é possível apagar a raiz do espaço' },
  INVALID_DESTINATION: { status: 400, message: 'Destino inválido' },
  CANNOT_RENAME_ROOT: { status: 400, message: 'Não é possível mudar o nome da raiz do espaço' },
  CANNOT_SHARE_WITH_SELF: { status: 400, message: 'Não podes partilhar uma pasta contigo próprio' },
  LAST_ADMIN: {
    status: 409,
    message: 'És o único administrador: dá a outra pessoa o papel de admin antes de apagar a conta',
  },
  CANNOT_DELETE_SELF: { status: 400, message: 'Não é possível remover a própria conta' },
  RESET_CODE_INVALID: {
    status: 400,
    message: 'Código de recuperação inválido ou expirado. Pede um novo.',
  },

  // 401 / 403 — autenticação e permissões
  UNAUTHENTICATED: { status: 401, message: 'É necessário iniciar sessão' },
  INVALID_CREDENTIALS: { status: 401, message: 'Nome de utilizador ou password errados' },
  INVALID_CURRENT_PASSWORD: { status: 401, message: 'A password atual está errada' },
  FORBIDDEN: { status: 403, message: 'Sem permissão para esta operação' },
  LINK_PASSWORD_REQUIRED: { status: 401, message: 'Este link está protegido por password' },
  LINK_PASSWORD_WRONG: { status: 401, message: 'Password errada' },

  // 404 / 409 — recursos
  ROUTE_NOT_FOUND: { status: 404, message: 'Rota não encontrada' },
  FILE_NOT_FOUND: { status: 404, message: 'Ficheiro ou pasta não encontrado' },
  USER_NOT_FOUND: { status: 404, message: 'Utilizador não encontrado' },
  INVITE_NOT_FOUND: { status: 404, message: 'Convite não encontrado' },
  UPLOAD_NOT_FOUND: { status: 404, message: 'Envio não encontrado (pode ter expirado)' },
  TRASH_ITEM_NOT_FOUND: { status: 404, message: 'Item não encontrado no Lixo' },
  SHARE_NOT_FOUND: {
    status: 404,
    message: 'Pasta partilhada não encontrada (pode ter deixado de estar partilhada)',
  },
  LINK_NOT_FOUND: { status: 404, message: 'Link não encontrado, expirado ou revogado' },
  ALREADY_EXISTS: { status: 409, message: 'Já existe um ficheiro ou pasta com esse nome' },
  UPLOAD_CONFLICT: { status: 409, message: 'Conflito no envio' },
  USERNAME_TAKEN: { status: 409, message: 'Esse nome de utilizador já está a ser usado' },
  EMAIL_TAKEN: { status: 409, message: 'Esse email já está associado a outra conta' },

  // 413 / 416 / 429 — limites
  FILE_TOO_LARGE: { status: 413, message: 'Ficheiro demasiado grande' },
  TOO_MANY_FILES: { status: 413, message: 'Demasiados ficheiros num só envio' },
  QUOTA_EXCEEDED: { status: 413, message: 'Sem espaço: a quota de armazenamento foi atingida' },
  RANGE_NOT_SATISFIABLE: { status: 416, message: 'Intervalo de bytes inválido' },
  PREVIEW_UNAVAILABLE: {
    status: 415,
    message: 'Pré-visualização indisponível para este ficheiro',
  },
  RATE_LIMITED: { status: 429, message: 'Demasiados pedidos. Tenta novamente daqui a pouco' },

  // 5xx — problemas do servidor
  INTERNAL_ERROR: { status: 500, message: 'Erro interno do servidor' },
  STORAGE_UNAVAILABLE: {
    status: 503,
    message: 'Armazenamento indisponível (o disco pode estar desligado)',
  },
} as const satisfies Record<string, { status: number; message: string }>;

export type ErrorCode = keyof typeof ERROR_CATALOG;
