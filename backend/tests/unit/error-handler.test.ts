import { describe, expect, it } from 'vitest';
import { AppError } from '../../src/errors/app-error.ts';
import { ERROR_CATALOG } from '../../src/errors/error-catalog.ts';
import { toAppError } from '../../src/errors/error-handler.ts';

describe('AppError', () => {
  it('usa o estado e a mensagem do catálogo', () => {
    const err = new AppError('FILE_NOT_FOUND');
    expect(err.statusCode).toBe(404);
    expect(err.message).toBe(ERROR_CATALOG.FILE_NOT_FOUND.message);
  });

  it('permite mensagem e detalhes próprios', () => {
    const err = new AppError('VALIDATION_ERROR', { message: 'x', details: [1] });
    expect(err.message).toBe('x');
    expect(err.details).toEqual([1]);
  });
});

describe('toAppError', () => {
  it('mantém AppError tal como está', () => {
    const err = new AppError('FORBIDDEN');
    expect(toAppError(err)).toBe(err);
  });

  it('converte erros de validação do Fastify, com os campos', () => {
    const err = Object.assign(new Error('bad'), {
      validation: [
        { instancePath: '/username', message: 'too short', params: {} },
        { instancePath: '', message: 'required', params: { missingProperty: 'password' } },
      ],
    });
    const result = toAppError(err);
    expect(result.code).toBe('VALIDATION_ERROR');
    expect(result.details).toEqual([
      { field: 'username', message: 'too short' },
      { field: 'password', message: 'required' },
    ]);
  });

  it.each([
    ['FST_REQ_FILE_TOO_LARGE', 'FILE_TOO_LARGE'],
    ['FST_FILES_LIMIT', 'TOO_MANY_FILES'],
    ['FST_INVALID_MULTIPART_CONTENT_TYPE', 'VALIDATION_ERROR'],
  ])('converte o código %s em %s', (fastifyCode, expected) => {
    expect(toAppError(Object.assign(new Error(), { code: fastifyCode })).code).toBe(expected);
  });

  it('converte 4xx genéricos em VALIDATION_ERROR e 429 em RATE_LIMITED', () => {
    expect(toAppError(Object.assign(new Error('x'), { statusCode: 400 })).code).toBe(
      'VALIDATION_ERROR',
    );
    expect(toAppError(Object.assign(new Error(), { statusCode: 429 })).code).toBe('RATE_LIMITED');
  });

  it('esconde erros inesperados atrás de INTERNAL_ERROR', () => {
    const result = toAppError(new Error('password da BD: 1234'));
    expect(result.code).toBe('INTERNAL_ERROR');
    expect(result.message).not.toContain('1234');
  });
});
