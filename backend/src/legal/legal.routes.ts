import fs from 'node:fs';
import path from 'node:path';
import type { FastifyPluginAsync } from 'fastify';
import { LANGUAGES, pickLanguage, type Language } from '../i18n/i18n.ts';
import { LEGAL_VERSION, VENDOR } from './vendor.ts';

/** License (between the vendor and the installer) and Terms (between the administrator and the accounts). */
export const LEGAL_DOCS = ['license', 'terms'] as const;
export type LegalDoc = (typeof LEGAL_DOCS)[number];

const cache = new Map<string, string>();

/** Text (Markdown) of a legal document, with the vendor details and the version. */
export function legalText(doc: LegalDoc, lang: Language): string {
  const key = `${doc}.${lang}`;
  let text = cache.get(key);
  if (text === undefined) {
    const raw = fs.readFileSync(path.join(import.meta.dirname, `${doc}.${lang}.md`), 'utf8');
    const values: Record<string, string> = {
      version: LEGAL_VERSION,
      ...Object.fromEntries(Object.entries(VENDOR).map(([k, v]) => [`vendor.${k}`, String(v)])),
    };
    text = raw.replace(/\{\{([\w.]+)\}\}/g, (all, name: string) => values[name] ?? all);
    cache.set(key, text);
  }
  return text;
}

/**
 * No session (it must be readable before accepting): `GET /legal/license?lang=pt`.
 * Available both in the setup wizard and on the configured server.
 */
export function legalRoutes(): FastifyPluginAsync {
  return async (app) => {
    app.get<{ Params: { doc: LegalDoc }; Querystring: { lang?: string } }>(
      '/:doc',
      {
        schema: {
          params: {
            type: 'object',
            required: ['doc'],
            properties: { doc: { type: 'string', enum: [...LEGAL_DOCS] } },
          },
          querystring: {
            type: 'object',
            properties: { lang: { type: 'string', maxLength: 16 } },
          },
        },
      },
      async (request) => {
        const wanted = request.query.lang;
        const lang =
          wanted && (LANGUAGES as string[]).includes(wanted)
            ? (wanted as Language)
            : pickLanguage(request.headers['accept-language']);
        return { version: LEGAL_VERSION, text: legalText(request.params.doc, lang) };
      },
    );
  };
}
