import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { analysisPrices } from "./analysisUsage.js";

// A fallback shipped in the app must be accepted by the default proxy policy
// and have an explicit pricing entry for metered analysis accounting.
// An explicit deployment allowlist remains authoritative.
test("default Gemini proxy accepts and prices every shipped iOS fallback model", () => {
  const client = readFileSync(new URL("../../SAV-EShared/SAVEProductionConfig.swift", import.meta.url), "utf8");
  const server = readFileSync(new URL("../src/server.ts", import.meta.url), "utf8");
  const clientDefaults = client.match(/defaultGeminiModelFallbacks\s*=\s*\[([^\]]+)\]/)?.[1];
  const proxyDefaults = server.match(/SAVE_GEMINI_PROXY_MODELS\s*\?\?\s*"([^"]+)"/)?.[1];
  assert.ok(clientDefaults, "iOS fallback declaration must be inspectable");
  assert.ok(proxyDefaults, "proxy default allowlist must be inspectable");
  const models = [...clientDefaults.matchAll(/"([^"]+)"/g)].map((match) => match[1]);
  const allowedList = proxyDefaults.split(",").map((model) => model.trim()).filter(Boolean);
  const allowed = new Set(allowedList);
  assert.ok(models.length > 0);
  for (const model of models) assert.ok(allowed.has(model), `proxy rejects shipped fallback ${model}`);
  for (const model of allowedList) {
    assert.ok(analysisPrices[`gemini:${model}`], `analysisPrices missing entry for default proxy model ${model}`);
  }
});
