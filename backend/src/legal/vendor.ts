/**
 * Who sells meu-cloud, and the version of the legal texts.
 *
 * BEFORE SELLING: fill in the vendor details (shown in the License and Terms) and
 * have the `src/legal/*.md` texts reviewed by a lawyer. When a text changes materially,
 * bump LEGAL_VERSION: every account must accept again on next login.
 */
export const LEGAL_VERSION = '2026-12-09';

export const VENDOR = {
  name: '[NOME DO VENDEDOR]',
  taxId: '[NIF]',
  address: '[MORADA]',
  email: '[EMAIL DE CONTACTO]',
  securityEmail: '[EMAIL PARA FALHAS DE SEGURANÇA]',
  /** Until when each sold version gets security updates (CRA: generally ≥ 5 years). */
  supportYears: 5,
};
