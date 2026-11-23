import { AppError } from '../../errors/app-error.ts';
import { generateInviteCode, hashInviteCode } from '../../lib/invite-code.ts';
import type { Role } from '../users/users.types.ts';
import type { Invite, InvitesRepository } from './invites.repository.ts';

export const INVITE_DEFAULT_DAYS = 7;
export const INVITE_MAX_DAYS = 30;

export type InviteStatus = 'active' | 'used' | 'expired';

export interface InviteInfo extends Invite {
  status: InviteStatus;
}

/** Convite acabado de criar: é a ÚNICA vez que o código aparece (só o hash é guardado). */
export interface CreatedInvite extends InviteInfo {
  code: string;
}

export class InvitesService {
  private readonly invites: InvitesRepository;
  private readonly now: () => Date;

  constructor(invites: InvitesRepository, now: () => Date = () => new Date()) {
    this.invites = invites;
    this.now = now;
  }

  create(
    createdBy: number | null,
    options: { role?: Role; expiresInDays?: number } = {},
  ): CreatedInvite {
    const days = options.expiresInDays ?? INVITE_DEFAULT_DAYS;
    if (!Number.isInteger(days) || days < 1 || days > INVITE_MAX_DAYS) {
      throw new AppError('VALIDATION_ERROR', {
        message: `A validade tem de ser entre 1 e ${INVITE_MAX_DAYS} dias`,
      });
    }
    const code = generateInviteCode();
    const expiresAt = new Date(this.now().getTime() + days * 24 * 60 * 60 * 1000).toISOString();
    const invite = this.invites.insert({
      codeHash: hashInviteCode(code),
      role: options.role ?? 'user',
      createdBy,
      expiresAt,
    });
    return { ...this.withStatus(invite), code };
  }

  list(): InviteInfo[] {
    return this.invites.list().map((i) => this.withStatus(i));
  }

  revoke(id: number): void {
    if (!this.invites.delete(id)) throw new AppError('INVITE_NOT_FOUND');
  }

  private withStatus(invite: Invite): InviteInfo {
    let status: InviteStatus = 'active';
    if (invite.usedBy !== null || invite.usedAt !== null) status = 'used';
    else if (invite.expiresAt <= this.now().toISOString()) status = 'expired';
    return { ...invite, status };
  }
}
