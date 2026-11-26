import { describe, expect, it } from 'vitest';
import { ERROR_CATALOG } from '../../src/errors/error-catalog.ts';
import { LANGUAGES, phrases, pickLanguage, t } from '../../src/i18n/i18n.ts';

describe('ficheiros de frases', () => {
  const ptKeys = Object.keys(phrases('pt')).sort();

  it.each(LANGUAGES)('%s tem exatamente as mesmas chaves que o português', (lang) => {
    expect(Object.keys(phrases(lang)).sort()).toEqual(ptKeys);
  });

  it('cada código de erro tem a sua frase', () => {
    for (const code of Object.keys(ERROR_CATALOG)) expect(ptKeys).toContain(`error.${code}`);
  });

  it.each(LANGUAGES)('%s usa os mesmos {parâmetros} que o português', (lang) => {
    const params = (text: string) => [...text.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort();
    for (const key of ptKeys) {
      expect(params(phrases(lang)[key]!), key).toEqual(params(phrases('pt')[key]!));
    }
  });
});

describe('t', () => {
  it('troca os parâmetros', () => {
    expect(t('en', 'validation.password', { min: 8, max: 72 })).toBe('Between 8 and 72 characters');
  });
});

describe('pickLanguage (Accept-Language)', () => {
  it.each([
    [undefined, 'pt'],
    ['', 'pt'],
    ['en', 'en'],
    ['en-GB,en;q=0.9', 'en'],
    ['pt-PT,pt;q=0.9,en;q=0.8', 'pt'],
    ['fr-FR,fr;q=0.9,en;q=0.5', 'en'], // francês não há: a seguir na lista
    ['de', 'pt'], // nenhuma que exista: português
    ['pt;q=0.2,en;q=0.8', 'en'], // conta a preferência (q), não a ordem
  ])('"%s" → %s', (header, lang) => {
    expect(pickLanguage(header)).toBe(lang);
  });
});
