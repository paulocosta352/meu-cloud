import { describe, expect, it } from 'vitest';
import { LogMailer } from '../../src/lib/mailer.ts';

describe('LogMailer', () => {
  it('escreve destinatário, assunto e texto no log em vez de enviar', async () => {
    const lines: string[] = [];
    const mailer = new LogMailer((text) => lines.push(text));
    await mailer.send({ to: 'ana@exemplo.pt', subject: 'Olá', text: 'Código: 123456' });

    expect(lines).toHaveLength(1);
    expect(lines[0]).toContain('Para: ana@exemplo.pt');
    expect(lines[0]).toContain('Assunto: Olá');
    expect(lines[0]).toContain('Código: 123456');
  });
});
