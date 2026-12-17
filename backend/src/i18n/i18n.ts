import en from './locales/en.json' with { type: 'json' };
import pt from './locales/pt.json' with { type: 'json' };

/**
 * Server phrases in each language. Each language is a JSON file in ./locales with the
 * SAME keys (the i18n.test.ts test checks this). Code uses only the key, never the text.
 *
 * To add a language: create locales/<code>.json and add it to LOCALES.
 */
const LOCALES = { pt, en } satisfies Record<string, Record<keyof typeof pt, string>>;

export type Language = keyof typeof LOCALES;
export type MessageKey = keyof typeof pt;
export type MessageParams = Record<string, string | number>;

export const LANGUAGES = Object.keys(LOCALES) as Language[];
export const DEFAULT_LANGUAGE: Language = 'pt';

/** Phrase [key] in language [lang], with `{name}` placeholders replaced by [params]. */
export function t(lang: Language, key: MessageKey, params: MessageParams = {}): string {
  const text: string = LOCALES[lang][key] ?? LOCALES[DEFAULT_LANGUAGE][key];
  return text.replace(/\{(\w+)\}/g, (all, name: string) =>
    name in params ? String(params[name]) : all,
  );
}

/** All phrases of a language (for the test that compares keys). */
export function phrases(lang: Language): Record<string, string> {
  return LOCALES[lang];
}

/**
 * Picks the language from the Accept-Language header (e.g. "en-GB,en;q=0.9,pt;q=0.8"):
 * the first one, in order of preference, that the server has. Otherwise, Portuguese.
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
