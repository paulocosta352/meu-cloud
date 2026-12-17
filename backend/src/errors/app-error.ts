import {
  DEFAULT_LANGUAGE,
  t,
  type Language,
  type MessageKey,
  type MessageParams,
} from '../i18n/i18n.ts';
import { ERROR_CATALOG, type ErrorCode } from './error-catalog.ts';

/** Details of an invalid field; the message is a key in the phrase files. */
export interface FieldIssue {
  field: string;
  key: MessageKey;
  params?: MessageParams;
}

export interface AppErrorOptions {
  /** Phrase to use instead of the code's default (`error.<CODE>`). */
  key?: MessageKey;
  params?: MessageParams;
  /** Ready-made text that isn't translated (e.g. Fastify's technical messages). */
  message?: string;
  details?: unknown;
}

/**
 * A "known" application error. Any part of the code can do
 *   throw new AppError('FILE_NOT_FOUND')
 * and the central handler turns it into an HTTP response in the standard format, in the
 * requester's language. `message` is always in Portuguese (it's what goes to the logs).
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

  /** The message in language [lang]. */
  messageIn(lang: Language): string {
    const { key, params, message } = this.options;
    return message ?? t(lang, key ?? `error.${this.code}`, params);
  }

  /** The details, with the field messages ([FieldIssue]) in language [lang]. */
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

/** Shape of EVERY API error response. */
export interface ErrorResponseBody {
  error: {
    code: ErrorCode;
    message: string;
    details?: unknown;
    /** Request identifier: shown in the logs, useful for troubleshooting. */
    requestId: string;
  };
}
