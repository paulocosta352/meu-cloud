import nodemailer, { type Transporter } from 'nodemailer';
import type { SmtpConfig } from '../config/config.ts';

export interface EmailMessage {
  to: string;
  subject: string;
  text: string;
}

/** Sends emails. Small interface so it can be swapped in tests. */
export interface Mailer {
  send(message: EmailMessage): Promise<void>;
}

/** Real delivery over SMTP (Gmail, Outlook, an email service, etc.). */
export class SmtpMailer implements Mailer {
  private readonly transport: Transporter;
  private readonly from: string;

  constructor(smtp: SmtpConfig, from: string) {
    this.from = from;
    this.transport = nodemailer.createTransport({
      host: smtp.host,
      port: smtp.port,
      secure: smtp.secure,
      auth: smtp.user ? { user: smtp.user, pass: smtp.pass } : undefined,
    });
  }

  async send(message: EmailMessage): Promise<void> {
    await this.transport.sendMail({ from: this.from, ...message });
  }
}

/**
 * Development: sends nothing, writes the email to the server logs.
 * Used when SMTP_HOST is not configured.
 */
export class LogMailer implements Mailer {
  private readonly log: (text: string) => void;

  constructor(log: (text: string) => void = console.log) {
    this.log = log;
  }

  async send(message: EmailMessage): Promise<void> {
    this.log(
      `\n[email não enviado — SMTP não configurado]\nPara: ${message.to}\n` +
        `Assunto: ${message.subject}\n\n${message.text}\n`,
    );
  }
}
