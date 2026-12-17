import { AppError } from '../../errors/app-error.ts';
import type { Space } from '../../storage/storage-layout.ts';
import type { UsageTracker } from '../../storage/usage-tracker.ts';
import type { UsersRepository } from '../users/users.repository.ts';
import type { SettingsRepository } from './settings.repository.ts';

const CLOUD_QUOTA_KEY = 'cloud_quota_bytes';

/** How much can still be uploaded and why (which limit is closest). */
export interface Allowance {
  /** Bytes that still fit; `Infinity` = unlimited. */
  bytes: number;
  /** The deciding limit: the user's quota or the cloud's. */
  limitedBy: 'user' | 'cloud' | null;
}

/**
 * Quota rules:
 * - cloud quota: limit on everything Meu Cloud stores (personal + shared);
 * - user quota: limit on THEIR personal space (shared only counts toward the cloud).
 * `null` = unlimited.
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

  /** [userId]'s usage changed outside normal uploads (e.g. Vault): recompute. */
  usageChanged(userId: number): void {
    this.tracker.invalidate(userId);
  }

  /** How much the user can still upload to [space]. */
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

/** What fits in a request: disk folders attached by the admin have no quota. */
export async function allowanceFor(
  quotas: QuotaService,
  ctx: { space: Space; userId: number; external?: unknown },
): Promise<Allowance> {
  if (ctx.external) return { bytes: Infinity, limitedBy: null };
  return quotas.allowance(ctx.space, ctx.userId);
}

/** QUOTA_EXCEEDED error with a message saying which limit was hit. */
export function quotaExceeded(limitedBy: Allowance['limitedBy']): AppError {
  return new AppError('QUOTA_EXCEEDED', {
    key: limitedBy === 'user' ? 'error.quotaUser' : 'error.quotaCloud',
    details: { limitedBy },
  });
}
