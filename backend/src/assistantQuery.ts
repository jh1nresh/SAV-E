import {
  RelatedPlaceSourcesOwnerRateLimiter,
  type RelatedPlaceSourcesQuotaResult,
} from "./relatedPlaceSourcesEndpoint.js";

export type AssistantLocale = "zh-Hant" | "en";
export type AssistantPlaceStatus = "want_to_go" | "visited";

export type AssistantPlaceInput = {
  id: string;
  name: string;
  address?: string;
  city?: string;
  category?: string;
  status: AssistantPlaceStatus;
  note?: string;
};

export type AssistantQueryRequest = {
  query: string;
  locale: AssistantLocale;
  city?: string;
  places: AssistantPlaceInput[];
};

export type AssistantTaxiCard = {
  placeId: string;
  localName: string;
  localAddress: string;
};

export type AssistantQueryResponse = {
  answer: string;
  matchedPlaceIds: string[];
  detectedUrl: string | null;
  taxiCard: AssistantTaxiCard | null;
  mode: "gemini" | "fallback";
  model?: string;
};

export const ASSISTANT_QUERY_MAX_BODY_BYTES = 128 * 1_024;
export const ASSISTANT_QUERY_MAX_CHARS = 600;
export const ASSISTANT_ANSWER_MAX_CHARS = 600;
export const ASSISTANT_MAX_PLACES = 200;
export const ASSISTANT_MAX_MATCHED_PLACE_IDS = 12;
export const ASSISTANT_GEMINI_TIMEOUT_MS = 8_000;
export const ASSISTANT_GEMINI_RESPONSE_MAX_BYTES = 256 * 1_024;

export class AssistantQueryInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AssistantQueryInputError";
  }
}

export function createAssistantQueryRateLimiter(
  limit = 20,
  windowMs = 60 * 1_000,
  now: () => number = Date.now,
): RelatedPlaceSourcesOwnerRateLimiter {
  return new RelatedPlaceSourcesOwnerRateLimiter(limit, windowMs, 10_000, now);
}

function stripControlChars(value: string): string {
  return value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/gu, "");
}

function clampChars(value: string, maxChars: number): string {
  const clean = stripControlChars(value).trim();
  const chars = Array.from(clean);
  if (chars.length <= maxChars) return clean;
  if (maxChars <= 1) return chars.slice(0, maxChars).join("");
  return `${chars.slice(0, maxChars - 1).join("").trimEnd()}…`;
}

function optionalStringField(value: unknown, maxChars: number): string | undefined {
  if (value === undefined || value === null) return undefined;
  if (typeof value !== "string") return undefined;
  const trimmed = clampChars(value, maxChars);
  return trimmed.length > 0 ? trimmed : undefined;
}

function normalizeLocale(value: unknown): AssistantLocale {
  if (value === undefined || value === null) return "zh-Hant";
  if (typeof value !== "string") {
    throw new AssistantQueryInputError("locale must be a string");
  }
  const lowered = value.trim().toLowerCase();
  if (!lowered) return "zh-Hant";
  if (lowered === "en" || lowered.startsWith("en-") || lowered.startsWith("en_")) {
    return "en";
  }
  if (lowered === "zh-hant" || lowered.startsWith("zh")) {
    return "zh-Hant";
  }
  throw new AssistantQueryInputError("locale must be 'zh-Hant' or 'en'");
}

function normalizePlaceStatus(value: unknown): AssistantPlaceStatus {
  if (value === undefined || value === null) return "want_to_go";
  if (typeof value !== "string") return "want_to_go";
  const lowered = value.trim().toLowerCase();
  if (lowered === "visited") return "visited";
  if (lowered === "want_to_go" || lowered === "wanttogo") return "want_to_go";
  return "want_to_go";
}

export function normalizeAssistantQueryRequest(raw: unknown): AssistantQueryRequest {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new AssistantQueryInputError("Request body must be a JSON object");
  }
  const body = raw as Record<string, unknown>;
  if (typeof body.query !== "string") {
    throw new AssistantQueryInputError("query is required");
  }
  const query = stripControlChars(body.query).trim();
  const queryChars = Array.from(query).length;
  if (queryChars < 1 || queryChars > ASSISTANT_QUERY_MAX_CHARS) {
    throw new AssistantQueryInputError(
      `query must be between 1 and ${ASSISTANT_QUERY_MAX_CHARS} characters`,
    );
  }

  const locale = normalizeLocale(body.locale);

  let city: string | undefined;
  if (body.city !== undefined && body.city !== null) {
    if (typeof body.city !== "string") {
      throw new AssistantQueryInputError("city must be a string");
    }
    city = optionalStringField(body.city, 100);
  }

  if (!Array.isArray(body.places)) {
    throw new AssistantQueryInputError("places must be an array");
  }
  if (body.places.length > ASSISTANT_MAX_PLACES) {
    throw new AssistantQueryInputError(`places cannot exceed ${ASSISTANT_MAX_PLACES} items`);
  }

  const places: AssistantPlaceInput[] = [];
  const seenIds = new Set<string>();
  for (let i = 0; i < body.places.length; i += 1) {
    const item = body.places[i];
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      throw new AssistantQueryInputError(`places[${i}] must be an object`);
    }
    const obj = item as Record<string, unknown>;
    if (typeof obj.id !== "string" || typeof obj.name !== "string") {
      throw new AssistantQueryInputError(`places[${i}] requires string id and name`);
    }
    const id = stripControlChars(obj.id).trim();
    const name = clampChars(obj.name, 200);
    if (!id || Array.from(id).length > 120 || !name) {
      throw new AssistantQueryInputError(`places[${i}] has invalid id or name`);
    }
    if (seenIds.has(id)) continue;
    seenIds.add(id);

    const place: AssistantPlaceInput = {
      id,
      name,
      status: normalizePlaceStatus(obj.status),
    };
    const address = optionalStringField(obj.address, 300);
    const placeCity = optionalStringField(obj.city, 100);
    const category = optionalStringField(obj.category, 80);
    const note = optionalStringField(obj.note, 400);
    if (address !== undefined) place.address = address;
    if (placeCity !== undefined) place.city = placeCity;
    if (category !== undefined) place.category = category;
    if (note !== undefined) place.note = note;
    places.push(place);
  }

  return { query, locale, ...(city ? { city } : {}), places };
}

export function extractDetectedUrl(query: string): string | null {
  const match = query.match(/https?:\/\/[^\s<>"{}|\\^`[\]]+/i);
  if (!match) return null;
  const trimmed = match[0].replace(/[),.;!?'"\u3001\u3002\uff0c\uff01\uff1f\uff09\u300d\u300f]+$/u, "");
  if (trimmed.length > 2_048) return null;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return null;
    if (!parsed.hostname) return null;
    return parsed.href;
  } catch {
    return null;
  }
}

export function resolveAssistantGeminiModel(env: NodeJS.ProcessEnv = process.env): string {
  const configured = (env.SAVE_GEMINI_PROXY_MODELS ?? "")
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
  return configured[0] ?? "gemini-2.5-flash";
}

export function resolveAssistantGeminiApiKey(env: NodeJS.ProcessEnv = process.env): string | undefined {
  const key = env.GEMINI_API_KEY?.trim() || env.GOOGLE_GEMINI_API_KEY?.trim();
  return key || undefined;
}

function wantsTaxiCard(query: string): boolean {
  return /(司機卡|司机卡|計程車|计程车|打車|打车|滴滴|地址卡|給司機|给司机|\btaxi\b|\bdriver\b|\bcab\b|\bdidi\b)/iu.test(
    query,
  );
}

function wantsVisitedOnly(query: string): boolean {
  return /(去過|去过|吃過|吃过|已經去|已经去|\bvisited\b|been to)/iu.test(query);
}

function wantsUnvisitedOnly(query: string): boolean {
  return /(沒去過|没去过|還沒去|还没去|想去|未去|\bunvisited\b|want to go|haven't been|not visited)/iu.test(
    query,
  );
}

function tokenizeQuery(query: string): string[] {
  const lowered = query.toLowerCase();
  const tokens = new Set<string>();
  for (const latin of lowered.match(/[a-z0-9]{2,}/g) ?? []) {
    tokens.add(latin);
  }
  const cjkRuns = lowered.match(/[\u4e00-\u9fff]{2,}/gu) ?? [];
  for (const run of cjkRuns) {
    tokens.add(run);
    for (let i = 0; i < run.length - 1; i += 1) {
      tokens.add(run.slice(i, i + 2));
    }
  }
  return [...tokens];
}

function placeSearchBlob(place: AssistantPlaceInput): string {
  return [
    place.name,
    place.address ?? "",
    place.city ?? "",
    place.category ?? "",
    place.note ?? "",
  ]
    .join(" ")
    .toLowerCase();
}

function scorePlaceForFallback(
  place: AssistantPlaceInput,
  tokens: string[],
  activeCity: string | undefined,
  queryLower: string,
): number {
  const blob = placeSearchBlob(place);
  let score = 0;
  const nameLower = place.name.toLowerCase();
  if (nameLower.length >= 2 && queryLower.includes(nameLower)) {
    score += 12;
  }
  for (const token of tokens) {
    if (nameLower.includes(token)) {
      score += 4;
    } else if (blob.includes(token)) {
      score += 2;
    }
  }
  if (activeCity && place.city && place.city.toLowerCase().includes(activeCity.toLowerCase())) {
    score += 1;
  }
  return score;
}

export function buildFallbackAssistantResponse(
  request: AssistantQueryRequest,
): AssistantQueryResponse {
  const detectedUrl = extractDetectedUrl(request.query);
  const taxiRequested = wantsTaxiCard(request.query);
  const unvisitedOnly = wantsUnvisitedOnly(request.query);
  const visitedOnly = !unvisitedOnly && wantsVisitedOnly(request.query);

  if (request.places.length === 0) {
    const answer = request.locale === "en"
      ? (detectedUrl
        ? "I spotted a link in your message, and you don't have any saved places yet. Tap Save Link to extract and add it."
        : "You don't have any saved places yet. Save a few spots or paste a link first, and I'll help narrow them down.")
      : (detectedUrl
        ? "我偵測到你貼了一個連結，目前你的收藏清單還是空的，可以直接點「儲存連結」解析並加入地點。"
        : "你目前還沒有收藏任何地點，先存幾間想去的店或貼上連結，我就能幫你從清單中篩選推薦。");
    return {
      answer: clampChars(answer, ASSISTANT_ANSWER_MAX_CHARS),
      matchedPlaceIds: [],
      detectedUrl,
      taxiCard: null,
      mode: "fallback",
    };
  }

  let pool = request.places;
  if (visitedOnly) {
    pool = pool.filter((place) => place.status === "visited");
  } else if (unvisitedOnly) {
    pool = pool.filter((place) => place.status === "want_to_go");
  }

  if (pool.length === 0) {
    const answer = request.locale === "en"
      ? (visitedOnly
        ? "None of your saved places are marked as visited yet."
        : "You don't have any unvisited saved places left matching that filter.")
      : (visitedOnly
        ? "你目前還沒有標記為「已去過」的收藏地點。"
        : "你目前沒有符合條件的「還沒去過」收藏地點。");
    return {
      answer: clampChars(answer, ASSISTANT_ANSWER_MAX_CHARS),
      matchedPlaceIds: [],
      detectedUrl,
      taxiCard: null,
      mode: "fallback",
    };
  }

  const queryLower = request.query.toLowerCase();
  const tokens = tokenizeQuery(request.query);
  const scored = pool.map((place, index) => ({
    place,
    index,
    score: scorePlaceForFallback(place, tokens, request.city, queryLower),
  }));

  scored.sort((a, b) => b.score - a.score || a.index - b.index);
  const positiveMatches = scored.filter((item) => item.score > 0);
  const chosen = (positiveMatches.length > 0 ? positiveMatches : scored)
    .slice(0, Math.min(5, ASSISTANT_MAX_MATCHED_PLACE_IDS))
    .map((item) => item.place);

  const matchedPlaceIds = chosen.map((place) => place.id);

  let taxiCard: AssistantTaxiCard | null = null;
  if (taxiRequested && chosen.length > 0) {
    const target = chosen.find((place) => Boolean(place.address?.trim())) ?? chosen[0];
    if (target) {
      taxiCard = {
        placeId: target.id,
        localName: clampChars(target.name, 160),
        localAddress: clampChars(target.address || target.city || target.name, 300),
      };
    }
  }

  const names = chosen.slice(0, 3).map((place) => place.name).join("、");
  const namesEn = chosen.slice(0, 3).map((place) => place.name).join(", ");

  let answer: string;
  if (request.locale === "en") {
    if (taxiCard) {
      answer = `Prepared a driver card for ${taxiCard.localName} (${taxiCard.localAddress}) from your saved places.`;
    } else if (detectedUrl) {
      answer = positiveMatches.length > 0
        ? `Detected a link. From your saved places, closest matches: ${namesEn}.`
        : `Detected a link. You can save it directly, or browse your saved spots like ${namesEn}.`;
    } else if (positiveMatches.length > 0) {
      answer = `From your saved places, top matches are ${namesEn}. Tap any card below to view details or open on the map.`;
    } else {
      answer = `Here are ${chosen.length} spots from your saved list (${namesEn}). Add a city, dish, or vibe to narrow them down.`;
    }
  } else {
    if (taxiCard) {
      answer = `已從你的收藏清單整理好「${taxiCard.localName}」的司機地址卡（${taxiCard.localAddress}），上車直接出示或一鍵複製即可。`;
    } else if (detectedUrl) {
      answer = positiveMatches.length > 0
        ? `偵測到你貼了連結；另外在你已存的地點中，最相關的是：${names}。`
        : `偵測到你貼了連結，可直接儲存解析；目前收藏中也有 ${names} 可參考。`;
    } else if (positiveMatches.length > 0) {
      answer = `從你收藏的地點中，最符合條件的是：${names}。點擊下方卡片即可查看地址或在地圖開啟。`;
    } else {
      answer = `先從你的收藏中挑出 ${chosen.length} 個地點（${names}）。可以補充城市、預算或忌口條件讓我更精準篩選。`;
    }
  }

  return {
    answer: clampChars(answer, ASSISTANT_ANSWER_MAX_CHARS),
    matchedPlaceIds,
    detectedUrl,
    taxiCard,
    mode: "fallback",
  };
}

export function sanitizeAssistantModelOutput(
  parsed: unknown,
  request: AssistantQueryRequest,
  model: string,
): AssistantQueryResponse | null {
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null;
  const raw = parsed as Record<string, unknown>;
  if (typeof raw.answer !== "string") return null;
  const answer = clampChars(raw.answer, ASSISTANT_ANSWER_MAX_CHARS);
  if (!answer) return null;

  const placeById = new Map(request.places.map((place) => [place.id, place]));

  const matchedPlaceIds: string[] = [];
  const seen = new Set<string>();
  if (Array.isArray(raw.matchedPlaceIds)) {
    for (const candidate of raw.matchedPlaceIds) {
      if (typeof candidate !== "string") continue;
      const id = candidate.trim();
      if (!placeById.has(id) || seen.has(id)) continue;
      seen.add(id);
      matchedPlaceIds.push(id);
      if (matchedPlaceIds.length >= ASSISTANT_MAX_MATCHED_PLACE_IDS) break;
    }
  }

  let taxiCard: AssistantTaxiCard | null = null;
  if (raw.taxiCard && typeof raw.taxiCard === "object" && !Array.isArray(raw.taxiCard)) {
    const card = raw.taxiCard as Record<string, unknown>;
    const placeId = typeof card.placeId === "string" ? card.placeId.trim() : "";
    const groundedPlace = placeId ? placeById.get(placeId) : undefined;
    if (groundedPlace) {
      const localName =
        optionalStringField(card.localName, 160) ?? clampChars(groundedPlace.name, 160);
      const localAddress =
        optionalStringField(card.localAddress, 300)
        ?? optionalStringField(groundedPlace.address, 300)
        ?? optionalStringField(groundedPlace.city, 300)
        ?? localName;
      if (localName && localAddress) {
        taxiCard = { placeId: groundedPlace.id, localName, localAddress };
        if (!seen.has(groundedPlace.id)) {
          if (matchedPlaceIds.length >= ASSISTANT_MAX_MATCHED_PLACE_IDS) {
            matchedPlaceIds[ASSISTANT_MAX_MATCHED_PLACE_IDS - 1] = groundedPlace.id;
          } else {
            matchedPlaceIds.push(groundedPlace.id);
          }
          seen.add(groundedPlace.id);
        }
      }
    }
  }

  return {
    answer,
    matchedPlaceIds,
    detectedUrl: extractDetectedUrl(request.query),
    taxiCard,
    mode: "gemini",
    model,
  };
}

function buildGeminiAssistantPayload(request: AssistantQueryRequest): Record<string, unknown> {
  const languageHint = request.locale === "en"
    ? "Respond concisely in English (<= 550 characters)."
    : "Respond concisely in Traditional Chinese (繁體中文, <= 550 characters).";

  const systemText = [
    "You are Savvy AI, a grounded travel-list assistant.",
    "STRICT GROUNDING RULES:",
    "1. You may ONLY recommend, mention, or return places that exist in the provided saved_places array, referenced by their exact `id`.",
    "2. NEVER invent venue names, addresses, branches, phone numbers, or coordinates outside saved_places.",
    "3. Answer situational questions (who/elders/kids/vibe/spicy/city/category/want_to_go vs visited/route order among saved places/driver taxi card).",
    "4. If no saved place matches, say so honestly and return matchedPlaceIds: [].",
    "5. Only populate `taxiCard` when the user asks for a driver/taxi/address card; its `placeId` MUST come from saved_places.",
    languageHint,
    "Return strict JSON matching: {\"answer\": string, \"matchedPlaceIds\": string[], \"taxiCard\": {\"placeId\": string, \"localName\": string, \"localAddress\": string} | null}.",
  ].join("\n");

  const userPayload = {
    query: request.query,
    locale: request.locale,
    activeCity: request.city ?? null,
    saved_places: request.places.map((place) => ({
      id: place.id,
      name: place.name,
      address: place.address ?? null,
      city: place.city ?? null,
      category: place.category ?? null,
      status: place.status,
      note: place.note ?? null,
    })),
  };

  return {
    systemInstruction: { parts: [{ text: systemText }] },
    contents: [{ role: "user", parts: [{ text: JSON.stringify(userPayload) }] }],
    generationConfig: {
      temperature: 0.2,
      maxOutputTokens: 512,
      candidateCount: 1,
      responseMimeType: "application/json",
    },
  };
}

function parseGeminiCandidateJson(rawBody: string): unknown {
  const outer = JSON.parse(rawBody) as {
    candidates?: Array<{ content?: { parts?: Array<{ text?: unknown }> } }>;
  };
  const parts = outer.candidates?.[0]?.content?.parts;
  if (!Array.isArray(parts)) return null;
  const text = parts
    .map((part) => (typeof part?.text === "string" ? part.text : ""))
    .join("")
    .trim();
  if (!text) return null;
  const cleaned = text.replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/i, "").trim();
  return JSON.parse(cleaned);
}

async function readBoundedText(response: Response, maxBytes: number): Promise<string> {
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      total += value.byteLength;
      if (total > maxBytes) {
        throw new Error("Gemini assistant response exceeded size limit");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  return Buffer.concat(chunks, total).toString("utf8");
}

export type AssistantGeminiTelemetryEvent = {
  model: string;
  outcome: "success" | "upstream_failure" | "transport_failure" | "invalid_response";
  upstreamStatus?: number;
  latencyMs: number;
};

export type ExecuteAssistantQueryOptions = {
  env?: NodeJS.ProcessEnv;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
  consumeQuota?: () => RelatedPlaceSourcesQuotaResult;
  onTelemetry?: (event: AssistantGeminiTelemetryEvent) => Promise<void> | void;
};

export type AssistantEndpointResult =
  | { statusCode: 200; body: AssistantQueryResponse }
  | { statusCode: 400; body: { error: string } }
  | { statusCode: 429; body: { error: string; retry_after_seconds: number }; retryAfterSeconds: number };

export async function executeAssistantQuery(
  rawBody: unknown,
  options: ExecuteAssistantQueryOptions = {},
): Promise<AssistantEndpointResult> {
  let request: AssistantQueryRequest;
  try {
    request = normalizeAssistantQueryRequest(rawBody);
  } catch (error) {
    return {
      statusCode: 400,
      body: { error: error instanceof Error ? error.message : "Invalid assistant query" },
    };
  }

  if (options.consumeQuota) {
    const quota = options.consumeQuota();
    if (!quota.allowed) {
      return {
        statusCode: 429,
        retryAfterSeconds: quota.retryAfterSeconds,
        body: {
          error: "Too many assistant requests; please try again shortly",
          retry_after_seconds: quota.retryAfterSeconds,
        },
      };
    }
  }

  const env = options.env ?? process.env;
  const apiKey = resolveAssistantGeminiApiKey(env);
  if (!apiKey || request.places.length === 0) {
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  const model = resolveAssistantGeminiModel(env);
  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? ASSISTANT_GEMINI_TIMEOUT_MS;
  const startedAt = Date.now();

  let upstream: Response;
  try {
    upstream = await fetchImpl(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(apiKey)}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "User-Agent": "Savvy backend assistant/1.0",
        },
        body: JSON.stringify(buildGeminiAssistantPayload(request)),
        redirect: "manual",
        signal: AbortSignal.timeout(timeoutMs),
      },
    );
  } catch {
    await options.onTelemetry?.({
      model,
      outcome: "transport_failure",
      latencyMs: Date.now() - startedAt,
    });
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  if (upstream.status >= 300 && upstream.status < 400) {
    await options.onTelemetry?.({
      model,
      outcome: "upstream_failure",
      upstreamStatus: upstream.status,
      latencyMs: Date.now() - startedAt,
    });
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  if (!upstream.ok) {
    await options.onTelemetry?.({
      model,
      outcome: "upstream_failure",
      upstreamStatus: upstream.status,
      latencyMs: Date.now() - startedAt,
    });
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  let parsed: unknown;
  try {
    const rawText = await readBoundedText(upstream, ASSISTANT_GEMINI_RESPONSE_MAX_BYTES);
    parsed = parseGeminiCandidateJson(rawText);
  } catch {
    await options.onTelemetry?.({
      model,
      outcome: "invalid_response",
      upstreamStatus: upstream.status,
      latencyMs: Date.now() - startedAt,
    });
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  const sanitized = sanitizeAssistantModelOutput(parsed, request, model);
  if (!sanitized) {
    await options.onTelemetry?.({
      model,
      outcome: "invalid_response",
      upstreamStatus: upstream.status,
      latencyMs: Date.now() - startedAt,
    });
    return { statusCode: 200, body: buildFallbackAssistantResponse(request) };
  }

  await options.onTelemetry?.({
    model,
    outcome: "success",
    upstreamStatus: upstream.status,
    latencyMs: Date.now() - startedAt,
  });
  return { statusCode: 200, body: sanitized };
}
