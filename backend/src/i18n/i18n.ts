import en from './locales/en.json' with { type: 'json' };
import pt from './locales/pt.json' with { type: 'json' };

/**
 * Frases do servidor em cada língua. Cada língua é um ficheiro JSON em ./locales com as
 * MESMAS chaves (o teste i18n.test.ts confirma). O código usa só a chave, nunca o texto.
 *
 * Para acrescentar uma língua: criar locales/<código>.json e juntá-lo a LOCALES.
 */
const LOCALES = { pt, en } satisfies Record<string, Record<keyof typeof pt, string>>;

export type Language = keyof typeof LOCALES;
export type MessageKey = keyof typeof pt;
export type MessageParams = Record<string, string | number>;

export const LANGUAGES = Object.keys(LOCALES) as Language[];
export const DEFAULT_LANGUAGE: Language = 'pt';

/** A frase [key] na língua [lang], com os `{nome}` trocados pelos [params]. */
export function t(lang: Language, key: MessageKey, params: MessageParams = {}): string {
  const text: string = LOCALES[lang][key] ?? LOCALES[DEFAULT_LANGUAGE][key];
  return text.replace(/\{(\w+)\}/g, (all, name: string) =>
    name in params ? String(params[name]) : all,
  );
}

/** Todas as frases de uma língua (para o teste que compara as chaves). */
export function phrases(lang: Language): Record<string, string> {
  return LOCALES[lang];
}

/**
 * Escolhe a língua a partir do cabeçalho Accept-Language (ex.: "en-GB,en;q=0.9,pt;q=0.8"):
 * a primeira, por ordem de preferência, que o servidor tenha. Senão, português.
 */
export function pickLanguage(acceptLanguage: string | undefined): Language {
  if (!acceptLanguage) return DEFAULT_LANGUAGE;
  const wanted = acceptLanguage
    .split(',')
    .map((part, index) => {
      const [tag = '', ...rest] = part.trim().split(';');
      const q = rest.find((r) => r.trim().startsWith('q='));
      return { tag: tag.trim().toLowerCase(), q: q ? Number(q.trim().slice(2)) : 1, index };
    })
    .filter((w) => w.tag && w.q > 0)
    .sort((a, b) => b.q - a.q || a.index - b.index);
  for (const { tag } of wanted) {
    const base = tag.split('-')[0] as Language;
    if (LANGUAGES.includes(base)) return base;
  }
  return DEFAULT_LANGUAGE;
}
