import { ERROR_CATALOG, type ErrorCode } from './error-catalog.ts';

/**
 * Erro "conhecido" da aplicação. Qualquer parte do código pode fazer
 *   throw new AppError('FILE_NOT_FOUND')
 * e o handler central transforma-o numa resposta HTTP com o formato padrão.
 */
export class AppError extends Error {
  override name = 'AppError';
  readonly code: ErrorCode;
  readonly statusCode: number;
  readonly details: unknown;

  constructor(code: ErrorCode, options: { message?: string; details?: unknown } = {}) {
    super(options.message ?? ERROR_CATALOG[code].message);
    this.code = code;
    this.statusCode = ERROR_CATALOG[code].status;
    this.details = options.details;
  }
}

/** Formato de TODAS as respostas de erro da API. */
export interface ErrorResponseBody {
  error: {
    code: ErrorCode;
    message: string;
    details?: unknown;
    /** Identificador do pedido: aparece nos logs, útil para investigar problemas. */
    requestId: string;
  };
}
