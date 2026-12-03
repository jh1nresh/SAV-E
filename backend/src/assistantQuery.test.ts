import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  ASSISTANT_ANSWER_MAX_CHARS,
  ASSISTANT_MAX_MATCHED_PLACE_IDS,
  ASSISTANT_MAX_PLACES,
  ASSISTANT_QUERY_MAX_CHARS,
  buildFallbackAssistantResponse,
  createAssistantQueryRateLimiter,
  executeAssistantQuery,
  extractDetectedUrl,
  normalizeAssistantQueryRequest,
  resolveAssistantGeminiModel,
  sanitizeAssistantModelOutput,
  type AssistantPlaceInput,
  type AssistantQueryRequest,
} from "./assistantQuery.js";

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

test("property: sanitizeAssistantModelOutput NEVER leaks hallucinated IDs or exceeds bounds across 100 seeded trials", () => {
  const rng = mulberry32(20261203);
  const cities = ["上海", "台北", "東京", "Shanghai", "Taipei"];
  const categories = ["food", "cafe", "bar", "attraction"];

  for (let trial = 0; trial < 100; trial += 1) {
    const placeCount = Math.floor(rng() * 40);
    const places: AssistantPlaceInput[] = [];
    for (let i = 0; i < placeCount; i += 1) {
      places.push({
        id: `place-${trial}-${i}`,
        name: `Venue ${i} ${cities[i % cities.length]}`,
        address: `No. ${i + 1} Main St`,
        city: cities[i % cities.length],
        category: categories[i % categories.length],
        status: rng() > 0.5 ? "visited" : "want_to_go",
        note: rng() > 0.4 ? "不辣適合長輩" : undefined,
      });
    }
    const validIds = new Set(places.map((p) => p.id));
    const request: AssistantQueryRequest = {
      query: trial % 3 === 0 ? "Give me a taxi card for Shanghai" : "帶長輩吃不辣的店",
      locale: trial % 2 === 0 ? "zh-Hant" : "en",
      city: cities[trial % cities.length],
      places,
    };

    // Mix valid IDs, duplicate IDs, hallucinated IDs, and non-string values.
    const rawMatched: unknown[] = [];
    const candidateCount = Math.floor(rng() * 30);
    for (let j = 0; j < candidateCount; j += 1) {
      const roll = rng();
      if (roll < 0.35 && places.length > 0) {
        rawMatched.push(places[Math.floor(rng() * places.length)]!.id);
      } else if (roll < 0.85) {
        rawMatched.push(`hallucinated-venue-${trial}-${j}`);
      } else {
        rawMatched.push(j);
      }
    }

    const useValidTaxi = rng() < 0.4 && places.length > 0;
    const rawTaxi = rng() < 0.75
      ? {
          placeId: useValidTaxi
            ? places[Math.floor(rng() * places.length)]!.id
            : `hallucinated-taxi-${trial}`,
          localName: rng() < 0.5 ? "本地店名" : "",
          localAddress: rng() < 0.5 ? "上海市静安区南京西路100号" : "",
        }
      : null;

    const rawAnswer = "推薦 ".repeat(Math.floor(rng() * 300) + 1) + "\u0007";
    const result = sanitizeAssistantModelOutput(
      { answer: rawAnswer, matchedPlaceIds: rawMatched, taxiCard: rawTaxi },
      request,
      "gemini-2.5-flash",
    );

    assert.ok(result, `trial ${trial}: expected sanitized output`);
    assert.ok(
      Array.from(result.answer).length <= ASSISTANT_ANSWER_MAX_CHARS,
      `trial ${trial}: answer exceeded ${ASSISTANT_ANSWER_MAX_CHARS} chars`,
    );
    assert.ok(
      !/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/u.test(result.answer),
      `trial ${trial}: control chars leaked`,
    );
    assert.ok(
      result.matchedPlaceIds.length <= ASSISTANT_MAX_MATCHED_PLACE_IDS,
      `trial ${trial}: matchedPlaceIds exceeded cap`,
    );
    assert.equal(
      new Set(result.matchedPlaceIds).size,
      result.matchedPlaceIds.length,
      `trial ${trial}: duplicate matchedPlaceIds`,
    );
    for (const id of result.matchedPlaceIds) {
      assert.ok(validIds.has(id), `trial ${trial}: hallucinated ID ${id} leaked`);
    }
    if (result.taxiCard !== null) {
      assert.ok(
        validIds.has(result.taxiCard.placeId),
        `trial ${trial}: hallucinated taxiCard.placeId leaked`,
      );
      assert.ok(result.matchedPlaceIds.includes(result.taxiCard.placeId));
      assert.ok(result.taxiCard.localName.length > 0);
      assert.ok(result.taxiCard.localAddress.length > 0);
    }
  }
});

test("normalizeAssistantQueryRequest enforces strict payload bounds and normalizes Swift status enums", () => {
  assert.throws(() => normalizeAssistantQueryRequest(null), /JSON object/);
  assert.throws(() => normalizeAssistantQueryRequest({ query: "   ", places: [] }), /between 1 and 600/);
  assert.throws(
    () => normalizeAssistantQueryRequest({ query: "a".repeat(ASSISTANT_QUERY_MAX_CHARS + 1), places: [] }),
    /between 1 and 600/,
  );
  assert.throws(() => normalizeAssistantQueryRequest({ query: "hi", locale: "fr", places: [] }), /locale/);
  assert.throws(
    () =>
      normalizeAssistantQueryRequest({
        query: "hi",
        places: Array.from({ length: ASSISTANT_MAX_PLACES + 1 }, (_, i) => ({ id: `p${i}`, name: `P${i}` })),
      }),
    /cannot exceed 200/,
  );

  const normalized = normalizeAssistantQueryRequest({
    query: "帶長輩去靜安寺",
    locale: "zh-Hant",
    city: "上海",
    places: [
      { id: "p1", name: "蘭心餐廳", status: "wantToGo", note: "濃油赤醬不辣" },
      { id: "p1", name: "Duplicate ignored", status: "visited" },
      { id: "p2", name: "大壺春", status: "visited" },
    ],
  });
  assert.equal(normalized.places.length, 2);
  assert.equal(normalized.places[0]?.status, "want_to_go");
  assert.equal(normalized.places[1]?.status, "visited");
});

test("resolveAssistantGeminiModel prefers first SAVE_GEMINI_PROXY_MODELS entry and falls back to gemini-2.5-flash", () => {
  assert.equal(resolveAssistantGeminiModel({ SAVE_GEMINI_PROXY_MODELS: "gemini-3.5-flash,gemini-2.5-flash" }), "gemini-3.5-flash");
  assert.equal(resolveAssistantGeminiModel({}), "gemini-2.5-flash");
  assert.equal(resolveAssistantGeminiModel({ SAVE_GEMINI_PROXY_MODELS: " , " }), "gemini-2.5-flash");
});

test("executeAssistantQuery uses Gemini response, strips hallucinated IDs, and returns grounded taxiCard + detectedUrl", async () => {
  const telemetry: Array<{ model: string; outcome: string }> = [];
  const fetchImpl: typeof fetch = async (input) => {
    assert.match(String(input), /models\/gemini-3\.5-flash:generateContent\?key=test-key/);
    return new Response(
      JSON.stringify({
        candidates: [
          {
            content: {
              parts: [
                {
                  text: JSON.stringify({
                    answer: "帶長輩推薦蘭心餐廳（本幫菜不辣），已準備好司機地址卡。",
                    matchedPlaceIds: ["p1", "hallucinated-999", "p1"],
                    taxiCard: {
                      placeId: "p1",
                      localName: "兰心餐厅（进贤路店）",
                      localAddress: "上海市黄浦区进贤路130号",
                    },
                  }),
                },
              ],
            },
          },
        ],
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  };

  const result = await executeAssistantQuery(
    {
      query: "幫我開蘭心餐廳的司機卡 https://www.threads.com/@savvysave_/post/Dgbt9Luj4xB。",
      locale: "zh-Hant",
      city: "上海",
      places: [
        {
          id: "p1",
          name: "蘭心餐廳",
          address: "上海市黄浦区进贤路130号",
          city: "上海",
          category: "food",
          status: "want_to_go",
          note: "不辣本幫菜",
        },
      ],
    },
    {
      env: { GEMINI_API_KEY: "test-key", SAVE_GEMINI_PROXY_MODELS: "gemini-3.5-flash,gemini-2.5-flash" },
      fetchImpl,
      onTelemetry: (event) => {
        telemetry.push({ model: event.model, outcome: event.outcome });
      },
    },
  );

  assert.equal(result.statusCode, 200);
  assert.equal(result.body.mode, "gemini");
  assert.equal(result.body.model, "gemini-3.5-flash");
  assert.deepEqual(result.body.matchedPlaceIds, ["p1"]);
  assert.equal(result.body.detectedUrl, "https://www.threads.com/@savvysave_/post/Dgbt9Luj4xB");
  assert.deepEqual(result.body.taxiCard, {
    placeId: "p1",
    localName: "兰心餐厅（进贤路店）",
    localAddress: "上海市黄浦区进贤路130号",
  });
  assert.deepEqual(telemetry, [{ model: "gemini-3.5-flash", outcome: "success" }]);
});

test("executeAssistantQuery falls back deterministically on Gemini timeout, HTTP error, redirect, or malformed JSON", async () => {
  const sampleBody = {
    query: "Give me a taxi card for Jia Jia Tang Bao",
    locale: "en",
    city: "Shanghai",
    places: [
      {
        id: "sh-1",
        name: "Jia Jia Tang Bao",
        address: "90 Huanghe Rd, Huangpu, Shanghai",
        city: "Shanghai",
        category: "food",
        status: "want_to_go",
      },
    ],
  };

  const timeoutFetch: typeof fetch = async () => {
    const err = new Error("TimeoutError");
    err.name = "TimeoutError";
    throw err;
  };
  const timeoutRes = await executeAssistantQuery(sampleBody, {
    env: { GEMINI_API_KEY: "test-key" },
    fetchImpl: timeoutFetch,
  });
  assert.equal(timeoutRes.statusCode, 200);
  assert.equal(timeoutRes.body.mode, "fallback");
  assert.deepEqual(timeoutRes.body.matchedPlaceIds, ["sh-1"]);
  assert.equal(timeoutRes.body.taxiCard?.placeId, "sh-1");

  const redirectRes = await executeAssistantQuery(sampleBody, {
    env: { GEMINI_API_KEY: "test-key" },
    fetchImpl: async () => new Response(null, { status: 302, headers: { location: "https://evil.example" } }),
  });
  assert.equal(redirectRes.statusCode, 200);
  assert.equal(redirectRes.body.mode, "fallback");

  const badJsonRes = await executeAssistantQuery(sampleBody, {
    env: { GEMINI_API_KEY: "test-key" },
    fetchImpl: async () => new Response("not-json", { status: 200 }),
  });
  assert.equal(badJsonRes.statusCode, 200);
  assert.equal(badJsonRes.body.mode, "fallback");
});

test("executeAssistantQuery enforces per-user rate limit with 429 and Retry-After", async () => {
  let now = 1_000;
  const limiter = createAssistantQueryRateLimiter(2, 60_000, () => now);
  const body = { query: "台北咖啡", locale: "zh-Hant", places: [] };

  assert.equal((await executeAssistantQuery(body, { env: {}, consumeQuota: () => limiter.consume("u1") })).statusCode, 200);
  assert.equal((await executeAssistantQuery(body, { env: {}, consumeQuota: () => limiter.consume("u1") })).statusCode, 200);
  const limited = await executeAssistantQuery(body, { env: {}, consumeQuota: () => limiter.consume("u1") });
  assert.equal(limited.statusCode, 429);
  if (limited.statusCode === 429) {
    assert.ok(limited.retryAfterSeconds >= 1);
  }
  now += 61_000;
  assert.equal((await executeAssistantQuery(body, { env: {}, consumeQuota: () => limiter.consume("u1") })).statusCode, 200);
});

test("buildFallbackAssistantResponse prioritizes unvisited negation over visited substring matches", () => {
  const places: AssistantPlaceInput[] = [
    { id: "v1", name: "已去過咖啡", city: "上海", category: "cafe", status: "visited" },
    { id: "w1", name: "還沒去的上海精品咖啡", city: "上海", category: "cafe", status: "want_to_go" },
  ];

  for (const query of ["還沒去過的咖啡", "沒去過的上海店", "not visited cafes"]) {
    const res = buildFallbackAssistantResponse({
      query,
      locale: query.includes("cafes") ? "en" : "zh-Hant",
      city: "上海",
      places,
    });
    assert.deepEqual(res.matchedPlaceIds, ["w1"], `query "${query}" must match want_to_go only`);
  }

  const visitedRes = buildFallbackAssistantResponse({
    query: "我去過的咖啡",
    locale: "zh-Hant",
    city: "上海",
    places,
  });
  assert.deepEqual(visitedRes.matchedPlaceIds, ["v1"]);

  // When an explicit visited/unvisited filter yields 0 matches, never fall back to the opposite status.
  const noUnvisited = buildFallbackAssistantResponse({
    query: "還沒去過的咖啡",
    locale: "zh-Hant",
    city: "上海",
    places: [{ id: "v1", name: "已去過咖啡", city: "上海", category: "cafe", status: "visited" }],
  });
  assert.deepEqual(noUnvisited.matchedPlaceIds, []);
  assert.equal(noUnvisited.taxiCard, null);

  const noVisited = buildFallbackAssistantResponse({
    query: "Show places I visited",
    locale: "en",
    city: "Shanghai",
    places: [{ id: "w1", name: "Unvisited Cafe", city: "Shanghai", category: "cafe", status: "want_to_go" }],
  });
  assert.deepEqual(noVisited.matchedPlaceIds, []);
  assert.equal(noVisited.taxiCard, null);
});

test("extractDetectedUrl strips trailing CJK/ASCII punctuation and rejects non-HTTP schemes", () => {
  assert.equal(
    extractDetectedUrl("看看這家 https://www.instagram.com/reel/C8x123/！"),
    "https://www.instagram.com/reel/C8x123/",
  );
  assert.equal(extractDetectedUrl("javascript:alert(1) ftp://example.com"), null);
  assert.equal(
    buildFallbackAssistantResponse({ query: "hello", locale: "en", places: [] }).matchedPlaceIds.length,
    0,
  );
});

test("server.ts registers POST /v0/assistant/query behind auth, rate limiter, and private no-store headers", async () => {
  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIndex = serverSource.indexOf("const userId = await resolveUserId(request);");
  const routeIndex = serverSource.indexOf('resource === "assistant" && id === "query"');
  assert.ok(authIndex > 0 && routeIndex > authIndex, "assistant/query must run after resolveUserId");
  const handlerStart = serverSource.indexOf("async function handleAssistantQuery");
  const handlerEnd = serverSource.indexOf("async function handleLLMProxy");
  const handler = serverSource.slice(handlerStart, handlerEnd);
  assert.match(handler, /request\.method !== "POST"/);
  assert.match(handler, /Cache-Control", "private, no-store"/);
  assert.match(handler, /assistantQueryRateLimiter\.consume\(userId\)/);
  assert.match(handler, /Retry-After/);
});
