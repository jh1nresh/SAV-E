import type { IncomingMessage, ServerResponse } from "node:http";

export const FUNNEL_ANALYTICS_MAX_BODY_BYTES = 8 * 1024;
const MAX_PROPERTIES = 24;
const MAX_STRING_VALUE_LEN = 128;

export const ALLOWED_FUNNEL_EVENTS = new Set<string>([
  "app_first_open",
  "onboarding_completed",
  "first_place_saved",
  "paywall_viewed",
  "paywall_dismissed",
  "trial_or_purchase_started",
  "purchase_completed",
  "purchase_failed",
  "restore_completed",
  "session_identified",
  "app_store_cta_click",
  "testflight_cta_click",
]);

const FORBIDDEN_PROPERTY_KEYS = new Set<string>([
  "api_key",
  "apikey",
  "authorization",
  "token",
  "access_token",
  "password",
  "secret",
  "email",
  "phone",
  "name",
  "full_name",
  "address",
  "place_name",
  "lat",
  "lng",
  "latitude",
  "longitude",
  "ip",
]);

export type FunnelPrimitive = string | number | boolean;

export type NormalizedFunnelEvent = {
  event: string;
  distinct_id: string;
  timestamp: string;
  properties: Record<string, FunnelPrimitive>;
};

export type NormalizeFunnelEventResult =
  | { ok: true; value: NormalizedFunnelEvent }
  | { ok: false; error: string };

const DISTINCT_ID_PATTERN = /^[a-zA-Z0-9_.:-]{4,80}$/;
const PROPERTY_KEY_PATTERN = /^[a-zA-Z0-9_.$]{1,48}$/;

export function normalizeFunnelEventPayload(
  raw: unknown,
  now: () => Date = () => new Date(),
): NormalizeFunnelEventResult {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return { ok: false, error: "Body must be a JSON object" };
  }
  const obj = raw as Record<string, unknown>;

  const event = typeof obj.event === "string" ? obj.event.trim() : "";
  if (!ALLOWED_FUNNEL_EVENTS.has(event)) {
    return { ok: false, error: "Unsupported funnel event" };
  }

  const distinctId = typeof obj.distinct_id === "string" ? obj.distinct_id.trim() : "";
  if (!DISTINCT_ID_PATTERN.test(distinctId) || distinctId.includes("@")) {
    return { ok: false, error: "Invalid distinct_id" };
  }

  let timestamp = now().toISOString();
  if (typeof obj.timestamp === "string" && obj.timestamp.trim().length > 0) {
    const parsed = Date.parse(obj.timestamp);
    if (Number.isFinite(parsed)) {
      timestamp = new Date(parsed).toISOString();
    }
  }

  const properties: Record<string, FunnelPrimitive> = {};
  if (obj.properties !== undefined) {
    if (!obj.properties || typeof obj.properties !== "object" || Array.isArray(obj.properties)) {
      return { ok: false, error: "properties must be an object" };
    }
    const rawProps = obj.properties as Record<string, unknown>;
    let count = 0;
    for (const [key, value] of Object.entries(rawProps)) {
      if (count >= MAX_PROPERTIES) break;
      if (!PROPERTY_KEY_PATTERN.test(key)) continue;
      if (FORBIDDEN_PROPERTY_KEYS.has(key.toLowerCase())) continue;

      if (typeof value === "string") {
        const cleaned = value.replace(/[\r\n]+/g, " ").trim().slice(0, MAX_STRING_VALUE_LEN);
        if (cleaned.length > 0 && !cleaned.includes("@")) {
          properties[key] = cleaned;
          count += 1;
        }
      } else if (typeof value === "number" && Number.isFinite(value)) {
        properties[key] = value;
        count += 1;
      } else if (typeof value === "boolean") {
        properties[key] = value;
        count += 1;
      }
    }
  }

  return {
    ok: true,
    value: {
      event,
      distinct_id: distinctId,
      timestamp,
      properties,
    },
  };
}

export class FunnelAnalyticsRateLimiter {
  private readonly hits = new Map<string, number[]>();

  constructor(
    private readonly maxEventsPerWindow = 120,
    private readonly windowMs = 60_000,
    private readonly nowMs: () => number = () => Date.now(),
  ) {}

  allow(key: string): boolean {
    const now = this.nowMs();
    const cutoff = now - this.windowMs;
    const existing = this.hits.get(key) ?? [];
    const recent = existing.filter((ts) => ts > cutoff);
    if (recent.length >= this.maxEventsPerWindow) {
      this.hits.set(key, recent);
      return false;
    }
    recent.push(now);
    this.hits.set(key, recent);
    if (this.hits.size > 4096) {
      for (const [entryKey, timestamps] of this.hits) {
        if (timestamps.length === 0 || timestamps[timestamps.length - 1]! <= cutoff) {
          this.hits.delete(entryKey);
        }
      }
    }
    return true;
  }
}

export type FunnelAnalyticsLogger = (entry: {
  kind: "savvy_funnel_event";
  received_at: string;
  event: string;
  distinct_id: string;
  timestamp: string;
  properties: Record<string, FunnelPrimitive>;
}) => void;

export type FunnelAnalyticsHandlerOptions = {
  logger?: FunnelAnalyticsLogger;
  rateLimiter?: FunnelAnalyticsRateLimiter;
  now?: () => Date;
  maxBodyBytes?: number;
};

class BodyTooLargeError extends Error {
  constructor() {
    super("Request body too large");
  }
}

async function readBoundedBody(request: IncomingMessage, maxBytes: number): Promise<string> {
  return await new Promise<string>((resolve, reject) => {
    const chunks: Buffer[] = [];
    let total = 0;
    let settled = false;

    request.on("data", (chunk: Buffer | string) => {
      if (settled) return;
      const buf = typeof chunk === "string" ? Buffer.from(chunk, "utf8") : chunk;
      total += buf.byteLength;
      if (total > maxBytes) {
        settled = true;
        reject(new BodyTooLargeError());
        return;
      }
      chunks.push(buf);
    });

    request.on("end", () => {
      if (settled) return;
      settled = true;
      resolve(Buffer.concat(chunks).toString("utf8"));
    });

    request.on("error", (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
  });
}

function sendAnalyticsJson(response: ServerResponse, payload: Record<string, unknown>, statusCode: number): void {
  response.statusCode = statusCode;
  response.setHeader("Access-Control-Allow-Origin", "*");
  response.setHeader("Content-Type", "application/json; charset=utf-8");
  response.setHeader("Cache-Control", "no-store");
  response.end(JSON.stringify(payload));
}

function clientIpKey(request: IncomingMessage): string {
  const forwarded = request.headers["x-forwarded-for"];
  const raw = Array.isArray(forwarded) ? forwarded[0] : forwarded;
  if (typeof raw === "string" && raw.trim().length > 0) {
    return raw.split(",")[0]!.trim().slice(0, 64);
  }
  return request.socket?.remoteAddress ?? "unknown";
}

export function createFunnelAnalyticsHandler(options: FunnelAnalyticsHandlerOptions = {}) {
  const logger: FunnelAnalyticsLogger =
    options.logger ?? ((entry) => console.info(JSON.stringify(entry)));
  const rateLimiter = options.rateLimiter ?? new FunnelAnalyticsRateLimiter();
  const now = options.now ?? (() => new Date());
  const maxBodyBytes = options.maxBodyBytes ?? FUNNEL_ANALYTICS_MAX_BODY_BYTES;

  return async function handleFunnelAnalyticsRequest(
    request: IncomingMessage,
    response: ServerResponse,
  ): Promise<void> {
    try {
      if (!rateLimiter.allow(clientIpKey(request))) {
        sendAnalyticsJson(response, { ok: true, accepted: false, reason: "rate_limited" }, 202);
        return;
      }

      let rawText: string;
      try {
        rawText = await readBoundedBody(request, maxBodyBytes);
      } catch (err) {
        if (err instanceof BodyTooLargeError) {
          sendAnalyticsJson(response, { ok: false, error: "Payload too large" }, 413);
          return;
        }
        sendAnalyticsJson(response, { ok: true, accepted: false, reason: "read_error" }, 202);
        return;
      }

      let parsed: unknown;
      try {
        parsed = rawText.trim().length > 0 ? JSON.parse(rawText) : null;
      } catch {
        sendAnalyticsJson(response, { ok: false, error: "Invalid JSON" }, 400);
        return;
      }

      const normalized = normalizeFunnelEventPayload(parsed, now);
      if (!normalized.ok) {
        sendAnalyticsJson(response, { ok: false, error: normalized.error }, 400);
        return;
      }

      try {
        logger({
          kind: "savvy_funnel_event",
          received_at: now().toISOString(),
          ...normalized.value,
        });
      } catch {
        // Fail-open: telemetry logging failure must never fail the request.
      }

      sendAnalyticsJson(response, { ok: true, accepted: true }, 202);
    } catch {
      // Fail-open guarantee.
      if (!response.writableEnded) {
        sendAnalyticsJson(response, { ok: true, accepted: false }, 202);
      }
    }
  };
}
