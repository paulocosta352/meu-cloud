import { AppError } from '../../errors/app-error.ts';
import type { Space } from '../../storage/storage-layout.ts';
import type { UsageTracker } from '../../storage/usage-tracker.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import type { SettingsRepository } from './settings.repository.ts';

const CLOUD_QUOTA_KEY = 'cloud_quota_bytes';

/** Quanto ainda se pode enviar e porquê (qual o limite que está mais perto). */
export interface Allowance {
  /** Bytes que ainda cabem; `Infinity` = sem limite. */
  bytes: number;
  /** O limite que decide: a quota do utilizador ou a da cloud. */
  limitedBy: 'user' | 'cloud' | null;
}

/**
 * Regras das quotas:
 * - quota da cloud: limite de tudo o que a Meu Cloud guarda (pessoais + partilhado);
 * - quota do utilizador: limite do SEU espaço pessoal (o partilhado conta só para a cloud).
 * `null` = sem limite.
 */
export class QuotaService {
  private readonly users: UsersRepository;
  private readonly settings: SettingsRepository;
  private readonly tracker: UsageTracker;

  constructor(users: UsersRepository, settings: SettingsRepository, tracker: UsageTracker) {
    this.users = users;
    this.settings = settings;
    this.tracker = tracker;
  }

  cloudQuota(): number | null {
    const value = this.settings.get(CLOUD_QUOTA_KEY);
    return value === undefined ? null : Number(value);
  }

  setCloudQuota(bytes: number | null): void {
    this.settings.set(CLOUD_QUOTA_KEY, bytes === null ? null : String(bytes));
  }

  setUserQuota(userId: number, bytes: number | null): void {
    if (!this.users.setQuota(userId, bytes)) throw new AppError('USER_NOT_FOUND');
  }

  /** O espaço de [userId] mudou fora dos uploads normais (ex.: Cofre): recalcular. */
  usageChanged(userId: number): void {
    this.tracker.invalidate(userId);
  }

  /** Quanto o utilizador ainda pode enviar para [space]. */
  async allowance(space: Space, userId: number): Promise<Allowance> {
    let result: Allowance = { bytes: Infinity, limitedBy: null };

    const cloudQuota = this.cloudQuota();
    if (cloudQuota !== null) {
      const { cloud } = await this.tracker.totals();
      result = { bytes: cloudQuota - cloud.bytes, limitedBy: 'cloud' };
    }

    if (space === 'personal') {
      const userQuota = this.users.findById(userId)?.quotaBytes ?? null;
      if (userQuota !== null) {
        const left = userQuota - (await this.tracker.usage(userId)).bytes;
        if (left < result.bytes) result = { bytes: left, limitedBy: 'user' };
      }
    }

    return { ...result, bytes: Math.max(0, result.bytes) };
  }
}

/** Quanto cabe num pedido: nas pastas de discos juntadas pelo admin não há quota. */
export async function allowanceFor(
  quotas: QuotaService,
  ctx: { space: Space; userId: number; external?: unknown },
): Promise<Allowance> {
  if (ctx.external) return { bytes: Infinity, limitedBy: null };
  return quotas.allowance(ctx.space, ctx.userId);
}

/** Erro QUOTA_EXCEEDED com uma mensagem que diz qual o limite atingido. */
export function quotaExceeded(limitedBy: Allowance['limitedBy']): AppError {
  return new AppError('QUOTA_EXCEEDED', {
    key: limitedBy === 'user' ? 'error.quotaUser' : 'error.quotaCloud',
    details: { limitedBy },
  });
}
