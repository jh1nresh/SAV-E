import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  applyDailyAIQuotaHeaders,
  dailyAILimitExceededBody,
  DailyAIQuotaStore,
  FREE_DAILY_AI_LIMIT,
} from "./aiQuota.js";

test("DailyAIQuotaStore allows 10 free calls per UTC day and blocks the 11th with daily_ai_limit_reached", () => {
  assert.equal(FREE_DAILY_AI_LIMIT, 10);
  const nowMs = Date.UTC(2026, 11, 6, 15, 30, 0);
  const store = new DailyAIQuotaStore(10, 100, () => nowMs);

  for (let i = 1; i <= 10; i += 1) {
    const decision = store.consume("user-free", "free");
    assert.equal(decision.allowed, true, `call ${i} must be allowed`);
    if (decision.allowed && decision.tier === "free") {
      assert.equal(decision.limit, 10);
      assert.equal(decision.used, i);
      assert.equal(decision.remaining, 10 - i);
      assert.equal(decision.resetAt, "2026-12-07T00:00:00.000Z");
    }
  }

  const blocked = store.consume("user-free", "free");
  assert.equal(blocked.allowed, false);
  if (!blocked.allowed) {
    assert.equal(blocked.limit, 10);
    assert.equal(blocked.used, 10);
    assert.equal(blocked.remaining, 0);
    assert.equal(blocked.resetAt, "2026-12-07T00:00:00.000Z");
    assert.ok(blocked.retryAfterSeconds > 0);
    const body = dailyAILimitExceededBody(blocked);
    assert.deepEqual(body, {
      code: "daily_ai_limit_reached",
      error: "Daily free Savvy AI limit reached (10/day). Upgrade to Savvy Pro for unlimited AI.",
      limit: 10,
      used: 10,
      resetAt: "2026-12-07T00:00:00.000Z",
    });
  }
});

test("DailyAIQuotaStore bypasses daily limit for Pro users and resets free users on UTC day rollover", () => {
  let nowMs = Date.UTC(2026, 11, 6, 23, 59, 50);
  const store = new DailyAIQuotaStore(10, 100, () => nowMs);

  // Pro user gets unlimited calls
  for (let i = 0; i < 25; i += 1) {
    const proDecision = store.consume("user-pro", "pro");
    assert.equal(proDecision.allowed, true);
    assert.equal(proDecision.tier, "pro");
    const headers: Record<string, string> = {};
    applyDailyAIQuotaHeaders({ setHeader: (k, v) => { headers[k] = String(v); } }, proDecision);
    assert.equal(headers["X-Savvy-AI-Tier"], "pro");
    assert.equal(headers["X-Savvy-AI-Limit"], "unlimited");
    assert.equal(headers["X-Savvy-AI-Remaining"], "unlimited");
  }

  // Free user exhausts day 1
  for (let i = 0; i < 10; i += 1) {
    assert.equal(store.consume("user-rollover", "free").allowed, true);
  }
  assert.equal(store.consume("user-rollover", "free").allowed, false);

  // Advance 15 seconds across UTC midnight -> resets to 10/day
  nowMs += 15_000;
  const afterMidnight = store.consume("user-rollover", "free");
  assert.equal(afterMidnight.allowed, true);
  if (afterMidnight.allowed && afterMidnight.tier === "free") {
    assert.equal(afterMidnight.used, 1);
    assert.equal(afterMidnight.remaining, 9);
    assert.equal(afterMidnight.resetAt, "2026-12-08T00:00:00.000Z");
    const headers: Record<string, string> = {};
    applyDailyAIQuotaHeaders({ setHeader: (k, v) => { headers[k] = String(v); } }, afterMidnight);
    assert.equal(headers["X-Savvy-AI-Tier"], "free");
    assert.equal(headers["X-Savvy-AI-Limit"], "10");
    assert.equal(headers["X-Savvy-AI-Remaining"], "9");
  }
});

test("DailyAIQuotaStore supports refund on invalid 400 requests and enforces bounded memory", () => {
  let nowMs = Date.UTC(2026, 11, 6, 10, 0, 0);
  const store = new DailyAIQuotaStore(10, 3, () => nowMs);

  const first = store.consume("u1", "free");
  assert.equal(first.allowed, true);
  store.refund("u1", first.dayKey);
  const retry = store.consume("u1", "free");
  assert.equal(retry.allowed, true);
  if (retry.allowed && retry.tier === "free") {
    assert.equal(retry.used, 1);
    assert.equal(retry.remaining, 9);
  }

  // Fill beyond maxTrackedUsers = 3 -> bounded
  store.consume("u2", "free");
  store.consume("u3", "free");
  store.consume("u4", "free");
  store.consume("u5", "free");
  assert.ok(store.trackedUserCount <= 3);
});

test("server.ts shares DailyAIQuotaStore across POST /v0/assistant/query and POST /v0/capture/screenshot", async () => {
  const source = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  assert.match(source, /const dailyAIQuotaStore = new DailyAIQuotaStore\(\)/);

  const assistantStart = source.indexOf("async function handleAssistantQuery");
  const screenshotStart = source.indexOf("async function handleScreenshotCapture");
  assert.ok(assistantStart > 0 && screenshotStart > 0);
  const assistantHandler = source.slice(assistantStart, screenshotStart);
  const screenshotHandler = source.slice(screenshotStart, screenshotStart + 2400);

  for (const [label, handler] of [
    ["handleAssistantQuery", assistantHandler],
    ["handleScreenshotCapture", screenshotHandler],
  ] as const) {
    assert.match(handler, /currentEntitlementTier\(userId\)/, `${label} must check entitlement tier`);
    assert.match(handler, /dailyAIQuotaStore\.consume\(userId, tier\)/, `${label} must consume shared daily quota`);
    assert.match(handler, /applyDailyAIQuotaHeaders\(response, dailyQuota\)/, `${label} must set X-Savvy-AI-* headers`);
    assert.match(handler, /dailyAILimitExceededBody\(dailyQuota\)/, `${label} must return daily_ai_limit_reached 429`);
  }
});
