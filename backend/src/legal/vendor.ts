/**
 * Quem vende o meu-cloud e versão dos textos legais.
 *
 * ANTES DE VENDER: preencher os dados do vendedor (aparecem na Licença e nos Termos) e
 * mandar rever os textos de `src/legal/*.md` por um advogado. Ao mudar um texto de forma
 * relevante, mudar LEGAL_VERSION: todas as contas voltam a aceitar no próximo login.
 */
export const LEGAL_VERSION = '2026-12-09';

export const VENDOR = {
  name: '[NOME DO VENDEDOR]',
  taxId: '[NIF]',
  address: '[MORADA]',
  email: '[EMAIL DE CONTACTO]',
  securityEmail: '[EMAIL PARA FALHAS DE SEGURANÇA]',
  /** Até quando há atualizações de segurança para cada versão vendida (CRA: em regra ≥ 5 anos). */
  supportYears: 5,
};
