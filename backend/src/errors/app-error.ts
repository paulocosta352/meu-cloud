import {
  DEFAULT_LANGUAGE,
  t,
  type Language,
  type MessageKey,
  type MessageParams,
} from '../i18n/i18n.ts';
import { ERROR_CATALOG, type ErrorCode } from './error-catalog.ts';

/** Detalhe de um campo inválido; a mensagem é uma chave dos ficheiros de frases. */
export interface FieldIssue {
  field: string;
  key: MessageKey;
  params?: MessageParams;
}

export interface AppErrorOptions {
  /** Frase a usar em vez da do código (`error.<CÓDIGO>`). */
  key?: MessageKey;
  params?: MessageParams;
  /** Texto já pronto, que não se traduz (ex.: mensagens técnicas do Fastify). */
  message?: string;
  details?: unknown;
}

/**
 * Erro "conhecido" da aplicação. Qualquer parte do código pode fazer
 *   throw new AppError('FILE_NOT_FOUND')
 * e o handler central transforma-o numa resposta HTTP com o formato padrão, na língua de
 * quem fez o pedido. `message` fica sempre em português (é o que vai para os logs).
 */
export class AppError extends Error {
  override name = 'AppError';
  readonly code: ErrorCode;
  readonly statusCode: number;
  readonly details: unknown;
  private readonly options: AppErrorOptions;

  constructor(code: ErrorCode, options: AppErrorOptions = {}) {
    super();
    this.code = code;
    this.statusCode = ERROR_CATALOG[code].status;
    this.details = options.details;
    this.options = options;
    this.message = this.messageIn(DEFAULT_LANGUAGE);
  }

  /** A mensagem na língua [lang]. */
  messageIn(lang: Language): string {
    const { key, params, message } = this.options;
    return message ?? t(lang, key ?? `error.${this.code}`, params);
  }

  /** Os detalhes, com as mensagens dos campos ([FieldIssue]) na língua [lang]. */
  detailsIn(lang: Language): unknown {
    if (!Array.isArray(this.details)) return this.details;
    return this.details.map((d: unknown) =>
      isFieldIssue(d) ? { field: d.field, message: t(lang, d.key, d.params) } : d,
    );
  }
}

function isFieldIssue(d: unknown): d is FieldIssue {
  return typeof d === 'object' && d !== null && 'field' in d && 'key' in d;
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
