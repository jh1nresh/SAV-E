export const FREE_DAILY_AI_LIMIT = 10;
export const DAILY_AI_QUOTA_MAX_TRACKED_USERS = 20_000;

export type AIQuotaTier = "free" | "pro";

export type DailyAIQuotaDecision =
  | {
      allowed: true;
      tier: "pro";
      limit: null;
      used: 0;
      remaining: null;
      resetAt: string;
      dayKey: string;
    }
  | {
      allowed: true;
      tier: "free";
      limit: number;
      used: number;
      remaining: number;
      resetAt: string;
      dayKey: string;
    }
  | {
      allowed: false;
      tier: "free";
      limit: number;
      used: number;
      remaining: 0;
      resetAt: string;
      retryAfterSeconds: number;
      dayKey: string;
    };

export type DailyAILimitExceededBody = {
  code: "daily_ai_limit_reached";
  error: string;
  limit: number;
  used: number;
  resetAt: string;
};

function utcDayWindow(nowMs: number): { dayKey: string; resetAtMs: number; resetAt: string } {
  const date = new Date(nowMs);
  const year = date.getUTCFullYear();
  const month = date.getUTCMonth();
  const day = date.getUTCDate();
  const dayKey = `${year}-${String(month + 1).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
  const resetAtMs = Date.UTC(year, month, day + 1, 0, 0, 0, 0);
  return { dayKey, resetAtMs, resetAt: new Date(resetAtMs).toISOString() };
}

type UserDayCounter = {
  dayKey: string;
  used: number;
};

export class DailyAIQuotaStore {
  private readonly counters = new Map<string, UserDayCounter>();

  constructor(
    readonly freeLimit: number = FREE_DAILY_AI_LIMIT,
    private readonly maxTrackedUsers: number = DAILY_AI_QUOTA_MAX_TRACKED_USERS,
    private readonly now: () => number = Date.now,
  ) {}

  consume(userId: string, tier: AIQuotaTier): DailyAIQuotaDecision {
    const nowMs = this.now();
    const { dayKey, resetAtMs, resetAt } = utcDayWindow(nowMs);

    if (tier === "pro") {
      return {
        allowed: true,
        tier: "pro",
        limit: null,
        used: 0,
        remaining: null,
        resetAt,
        dayKey,
      };
    }

    const existing = this.counters.get(userId);
    const currentUsed = existing && existing.dayKey === dayKey ? existing.used : 0;

    if (currentUsed >= this.freeLimit) {
      const retryAfterSeconds = Math.max(1, Math.ceil((resetAtMs - nowMs) / 1_000));
      return {
        allowed: false,
        tier: "free",
        limit: this.freeLimit,
        used: currentUsed,
        remaining: 0,
        resetAt,
        retryAfterSeconds,
        dayKey,
      };
    }

    if (!existing) {
      this.evictIfFull(dayKey);
    } else {
      // Refresh LRU ordering.
      this.counters.delete(userId);
    }

    const nextUsed = currentUsed + 1;
    this.counters.set(userId, { dayKey, used: nextUsed });

    return {
      allowed: true,
      tier: "free",
      limit: this.freeLimit,
      used: nextUsed,
      remaining: Math.max(0, this.freeLimit - nextUsed),
      resetAt,
      dayKey,
    };
  }

  /// Refund a consumed slot when the request failed client-side input
  /// validation (400/413) or per-minute burst throttling (429) before AI ran.
  refund(userId: string, dayKey: string): void {
    const existing = this.counters.get(userId);
    if (!existing || existing.dayKey !== dayKey) return;
    if (existing.used <= 1) {
      this.counters.delete(userId);
    } else {
      existing.used -= 1;
    }
  }

  get trackedUserCount(): number {
    return this.counters.size;
  }

  private evictIfFull(currentDayKey: string): void {
    if (this.counters.size < this.maxTrackedUsers) return;
    // First prune expired prior-UTC-day entries.
    for (const [key, entry] of this.counters) {
      if (entry.dayKey !== currentDayKey) {
        this.counters.delete(key);
      }
    }
    // If still at capacity, evict oldest entries.
    while (this.counters.size >= this.maxTrackedUsers) {
      const oldestKey = this.counters.keys().next().value;
      if (oldestKey === undefined) break;
      this.counters.delete(oldestKey);
    }
  }
}

export function dailyAILimitExceededBody(
  decision: Extract<DailyAIQuotaDecision, { allowed: false }>,
): DailyAILimitExceededBody {
  return {
    code: "daily_ai_limit_reached",
    error: `Daily free Savvy AI limit reached (${decision.limit}/day). Upgrade to Savvy Pro for unlimited AI.`,
    limit: decision.limit,
    used: decision.used,
    resetAt: decision.resetAt,
  };
}

export function applyDailyAIQuotaHeaders(
  response: { setHeader(name: string, value: string): unknown },
  decision: DailyAIQuotaDecision,
): void {
  response.setHeader("X-Savvy-AI-Tier", decision.tier);
  if (decision.tier === "pro") {
    response.setHeader("X-Savvy-AI-Limit", "unlimited");
    response.setHeader("X-Savvy-AI-Remaining", "unlimited");
  } else {
    response.setHeader("X-Savvy-AI-Limit", String(decision.limit));
    response.setHeader("X-Savvy-AI-Remaining", String(decision.remaining));
  }
}
