import assert from "node:assert/strict";
import test from "node:test";
import {
  extractCanonicalGooglePlaceId,
  isGoogleMapsShareUrl,
  MAPS_TOOLS_BASE_URL,
  MAPS_TOOLS_MAX_BATCH_SIZE,
  normalizeGoogleMapsUrl,
  resolveMapsToolsApiKey,
  resolveMapsUrlsWithMapsTools,
  resolveNamesWithMapsTools,
} from "./mapsExperienceTools.js";
import { AnalysisControlError } from "./analysisUsage.js";
import { runSourceSearchRecovery } from "./sourceSearchWorker.js";

function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state |= 0;
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

test("property: normalizeGoogleMapsUrl accepts public HTTPS Google Maps URLs and rejects SSRF/non-Maps/insecure URLs across 100+ adversarial inputs", () => {
  const validUrls = [
    "https://maps.app.goo.gl/abc123XYZ",
    "https://goo.gl/maps/xyz789ABC",
    "https://maps.google.com/?cid=1234567890",
    "https://maps.google.com.tw/maps?q=Taipei+101",
    "https://www.google.com/maps/place/Taipei+101/@25.0339,121.5644,17z",
    "https://google.co.jp/maps/search/?api=1&query=Ramen",
  ];
  for (const url of validUrls) {
    assert.ok(normalizeGoogleMapsUrl(url), `expected valid Google Maps URL: ${url}`);
    assert.equal(isGoogleMapsShareUrl(url), true);
  }

  const adversarial = [
    "",
    "http://maps.app.goo.gl/abc123",
    "http://maps.google.com/?cid=1",
    "javascript:alert(1)",
    "file:///etc/passwd",
    "https://169.254.169.254/latest/meta-data",
    "https://user:pass@maps.google.com/?cid=1",
    "https://maps.google.com:8443/?cid=1",
    "https://maps.app.goo.gl/",
    "https://goo.gl/notmaps/abc",
    "https://www.google.com/search?q=coffee",
    "https://evil-maps.google.com.attacker.example/maps",
    "https://maps.google.com.evil.com/?cid=1",
    "https://maps.app.goo.gl/abc\nInjected: 1",
    "https://maps.google.com/?" + "a".repeat(2_050),
  ];
  for (const bad of adversarial) {
    assert.equal(normalizeGoogleMapsUrl(bad), null, `must reject adversarial URL: ${bad.slice(0, 80)}`);
    assert.equal(isGoogleMapsShareUrl(bad), false);
  }

  const rng = mulberry32(20261204);
  const badHosts = [
    "localhost",
    "127.0.0.1",
    "169.254.169.254",
    "maps.google.com.evil.org",
    "google.com.evil.org",
    "evil.example",
    "notgoogle.com",
  ];
  for (let i = 0; i < 100; i += 1) {
    const host = badHosts[Math.floor(rng() * badHosts.length)]!;
    const candidate = `https://${host}/maps/place/Test${i}`;
    assert.equal(normalizeGoogleMapsUrl(candidate), null, `trial ${i}: must reject ${candidate}`);
  }
});

test("resolveMapsToolsApiKey prefers GOOGLE_MAPS_TOOLS_API_KEY and falls back to GOOGLE_PLACES_API_KEY", () => {
  assert.equal(
    resolveMapsToolsApiKey({ GOOGLE_MAPS_TOOLS_API_KEY: "tools-key", GOOGLE_PLACES_API_KEY: "places-key" }),
    "tools-key",
  );
  assert.equal(resolveMapsToolsApiKey({ GOOGLE_PLACES_API_KEY: "places-key" }), "places-key");
  assert.equal(resolveMapsToolsApiKey({}), undefined);
});

test("extractCanonicalGooglePlaceId strips places/ prefix and rejects malformed IDs", () => {
  assert.equal(extractCanonicalGooglePlaceId("ChIJN1t_tDeuEmsRUsoyG83frY4"), "ChIJN1t_tDeuEmsRUsoyG83frY4");
  assert.equal(extractCanonicalGooglePlaceId("places/ChIJN1t_tDeuEmsRUsoyG83frY4"), "ChIJN1t_tDeuEmsRUsoyG83frY4");
  assert.equal(extractCanonicalGooglePlaceId("places/../../etc/passwd"), null);
  assert.equal(extractCanonicalGooglePlaceId("ChIJ?key=leak"), null);
});

test("resolveMapsUrlsWithMapsTools validates, dedupes, caps at 20, parses placeIds, and returns null cleanly on 403/404/redirect/timeout", async () => {
  // Unconfigured returns null with 0 fetches
  let unconfiguredCalls = 0;
  assert.equal(
    await resolveMapsUrlsWithMapsTools(["https://maps.app.goo.gl/abc123"], {
      env: {},
      fetchImpl: async () => {
        unconfiguredCalls += 1;
        return Response.json({});
      },
    }),
    null,
  );
  assert.equal(unconfiguredCalls, 0);

  // Only invalid URLs returns [] with 0 fetches
  assert.deepEqual(
    await resolveMapsUrlsWithMapsTools(["http://evil.example/maps"], {
      env: { GOOGLE_MAPS_TOOLS_API_KEY: "k" },
      fetchImpl: async () => {
        throw new Error("should not call fetch");
      },
    }),
    [],
  );

  // Happy path: dedupes, filters invalid URLs, caps at 20, sends X-Goog-Api-Key
  const batchInput = [
    "https://maps.app.goo.gl/valid0",
    "https://maps.app.goo.gl/valid0", // duplicate
    "http://insecure.example/bad", // invalid
    ...Array.from({ length: 25 }, (_, i) => `https://maps.app.goo.gl/valid${i + 1}`),
  ];
  let sentBody: { urls?: string[] } | undefined;
  let sentApiKey: string | null = null;
  let sentUrl = "";
  const resolved = await resolveMapsUrlsWithMapsTools(batchInput, {
    env: { GOOGLE_MAPS_TOOLS_API_KEY: "tools-secret" },
    fetchImpl: async (input, init) => {
      sentUrl = String(input);
      sentApiKey = new Headers(init?.headers).get("x-goog-api-key");
      sentBody = JSON.parse(String(init?.body ?? "{}")) as { urls?: string[] };
      return Response.json({
        entities: [
          { place: "places/ChIJ_taipei_000" },
          { place: "places/ChIJ_taipei_001" },
          { place: "places/invalid/../../id" }, // rejected
        ],
      });
    },
  });

  assert.equal(sentUrl, `${MAPS_TOOLS_BASE_URL}/v1:resolveMapsUrls`);
  assert.equal(sentApiKey, "tools-secret");
  assert.equal(sentBody?.urls?.length, MAPS_TOOLS_MAX_BATCH_SIZE);
  assert.deepEqual(resolved, [
    { input: "https://maps.app.goo.gl/valid0", placeId: "ChIJ_taipei_000", resourceName: "places/ChIJ_taipei_000" },
    { input: "https://maps.app.goo.gl/valid1", placeId: "ChIJ_taipei_001", resourceName: "places/ChIJ_taipei_001" },
  ]);

  // Clean null fallback on 403, 404, 302 redirect, and network error
  for (const status of [403, 404, 500, 302]) {
    const out = await resolveMapsUrlsWithMapsTools(["https://maps.app.goo.gl/abc123"], {
      env: { GOOGLE_PLACES_API_KEY: "k" },
      fetchImpl: async () => new Response(null, { status, headers: status === 302 ? { location: "https://evil.example" } : {} }),
    });
    assert.equal(out, null, `status ${status} must fall back cleanly to null`);
  }
  const networkFail = await resolveMapsUrlsWithMapsTools(["https://maps.app.goo.gl/abc123"], {
    env: { GOOGLE_PLACES_API_KEY: "k" },
    fetchImpl: async () => {
      throw new Error("ECONNRESET");
    },
  });
  assert.equal(networkFail, null);
});

test("resolveNamesWithMapsTools encodes queries[{text}] and parses documented results[{entity:{place}}] with null fallback on upstream error", async () => {
  let sentUrl = "";
  let sentBody: { queries?: Array<{ text?: string }> } | undefined;
  const resolved = await resolveNamesWithMapsTools(
    ["阜杭豆漿 台北", "  阜杭豆漿 台北  ", "", "興波咖啡 Simple Kaffa\u0007"],
    {
      env: { GOOGLE_PLACES_API_KEY: "places-key" },
      fetchImpl: async (input, init) => {
        sentUrl = String(input);
        sentBody = JSON.parse(String(init?.body ?? "{}")) as { queries?: Array<{ text?: string }> };
        return Response.json({
          results: [
            { entity: { place: "places/ChIJ_fuhang_001" } },
            { entity: { place: "places/ChIJ_simple_kaffa" } },
          ],
        });
      },
    },
  );
  assert.equal(sentUrl, `${MAPS_TOOLS_BASE_URL}/v1:resolveNames`);
  assert.deepEqual(sentBody, {
    queries: [{ text: "阜杭豆漿 台北" }, { text: "興波咖啡 Simple Kaffa" }],
  });
  assert.deepEqual(resolved, [
    { input: "阜杭豆漿 台北", placeId: "ChIJ_fuhang_001", resourceName: "places/ChIJ_fuhang_001" },
    { input: "興波咖啡 Simple Kaffa", placeId: "ChIJ_simple_kaffa", resourceName: "places/ChIJ_simple_kaffa" },
  ]);

  const forbidden = await resolveNamesWithMapsTools(["Simple Kaffa"], {
    env: { GOOGLE_PLACES_API_KEY: "places-key" },
    fetchImpl: async () => new Response("forbidden", { status: 403 }),
  });
  assert.equal(forbidden, null);
});

test("sourceSearchWorker pre-resolves Google Maps share links via Maps Tools and transparently falls back when unavailable", async () => {
  let htmlFetches = 0;
  const fastResult = await runSourceSearchRecovery(
    { sourceUrl: "https://maps.app.goo.gl/TaipeiFuhang123" },
    async () => {
      htmlFetches += 1;
      return "<html></html>";
    },
    async () => [],
    {
      includeMediaEvidence: false,
      mapsUrlResolver: async (urls) => {
        assert.deepEqual(urls, ["https://maps.app.goo.gl/TaipeiFuhang123"]);
        return [{ input: "https://maps.app.goo.gl/TaipeiFuhang123", placeId: "ChIJ_fuhang_taipei" }];
      },
      googlePlaceDetailsResolver: async (placeId) => {
        assert.equal(placeId, "ChIJ_fuhang_taipei");
        return {
          placeId: "ChIJ_fuhang_taipei",
          name: "阜杭豆漿",
          address: "100台灣台北市中正區忠孝東路一段108號2樓",
          latitude: 25.0442,
          longitude: 121.5248,
        };
      },
    },
  );

  assert.equal(htmlFetches, 0, "Maps Tools fast path must skip HTML scraping and public search");
  assert.equal(fastResult.candidates.length, 1);
  assert.equal(fastResult.candidates[0]?.placeId, "ChIJ_fuhang_taipei");
  assert.equal(fastResult.candidates[0]?.name, "阜杭豆漿");
  assert.equal(fastResult.candidates[0]?.latitude, 25.0442);
  assert.equal(fastResult.sourceResolution?.status, "resolved");

  // Fallback path: Maps Tools returns null (e.g., 403 disabled) -> existing legacy recovery runs transparently
  let fallbackResolverCalled = 0;
  const fallbackResult = await runSourceSearchRecovery(
    { sourceUrl: "https://maps.app.goo.gl/TaipeiFuhang123" },
    async () => "<html></html>",
    async () => [],
    {
      includeMediaEvidence: false,
      mapsUrlResolver: async () => null,
      sourceDocumentResolver: async (url) => {
        fallbackResolverCalled += 1;
        return {
          html: "<html><title>阜杭豆漿</title></html>",
          resolution: {
            originalURL: url,
            resolvedURL: url,
            redirectChain: [url],
            status: "resolved",
            title: "阜杭豆漿",
          },
        };
      },
      placesCorroborator: async () => undefined,
    },
  );
  assert.equal(fallbackResolverCalled, 1, "must fall back transparently to existing resolver when Maps Tools returns null");
  assert.equal(fallbackResult.sourceResolution?.status, "resolved");

  // AnalysisControlError (quota/admission denial) must NEVER be swallowed by Maps Tools pre-resolver
  await assert.rejects(
    () =>
      runSourceSearchRecovery(
        { sourceUrl: "https://maps.app.goo.gl/TaipeiFuhang123" },
        async () => "<html></html>",
        async () => [],
        {
          includeMediaEvidence: false,
          mapsUrlResolver: async () => [{ input: "https://maps.app.goo.gl/TaipeiFuhang123", placeId: "ChIJ_fuhang_taipei" }],
          googlePlaceDetailsResolver: async () => {
            throw new AnalysisControlError(429, "analysis_quota_exceeded", "Quota exceeded");
          },
        },
      ),
    (err: unknown) => err instanceof AnalysisControlError && err.code === "analysis_quota_exceeded",
  );
  await assert.rejects(
    () =>
      runSourceSearchRecovery(
        { sourceUrl: "https://maps.app.goo.gl/TaipeiFuhang123" },
        async () => "<html></html>",
        async () => [],
        {
          includeMediaEvidence: false,
          mapsUrlResolver: async () => {
            throw new AnalysisControlError(429, "analysis_quota_exceeded", "Quota exceeded");
          },
        },
      ),
    (err: unknown) => err instanceof AnalysisControlError && err.code === "analysis_quota_exceeded",
  );
});
