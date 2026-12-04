export const MAPS_TOOLS_BASE_URL = "https://mapstools.googleapis.com";
export const MAPS_TOOLS_TIMEOUT_MS = 4_000;
export const MAPS_TOOLS_MAX_BATCH_SIZE = 20;
export const MAPS_TOOLS_RESPONSE_MAX_BYTES = 256 * 1_024;
export const MAPS_TOOLS_URL_MAX_CHARS = 2_048;
export const MAPS_TOOLS_NAME_MAX_CHARS = 200;

const GOOGLE_PLACE_ID_PATTERN = /^[A-Za-z0-9_-]{1,180}$/;
const MAPS_GOOGLE_HOST_PATTERN = /^maps\.google\.[a-z]{2,3}(?:\.[a-z]{2})?$/;
const GOOGLE_WEB_HOST_PATTERN = /^(?:www\.)?google\.[a-z]{2,3}(?:\.[a-z]{2})?$/;

export type MapsToolsResolvedPlace = {
  input: string;
  placeId: string;
  resourceName?: string;
};

export type MapsToolsResolveOptions = {
  env?: NodeJS.ProcessEnv;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
};

function stripControlChars(value: string): string {
  return value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/gu, "");
}

export function resolveMapsToolsApiKey(env: NodeJS.ProcessEnv = process.env): string | undefined {
  const key = env.GOOGLE_MAPS_TOOLS_API_KEY?.trim() || env.GOOGLE_PLACES_API_KEY?.trim();
  return key || undefined;
}

export function isValidGooglePlaceId(value: unknown): value is string {
  return typeof value === "string" && GOOGLE_PLACE_ID_PATTERN.test(value);
}

export function extractCanonicalGooglePlaceId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  const stripped = trimmed.startsWith("places/") ? trimmed.slice("places/".length) : trimmed;
  return GOOGLE_PLACE_ID_PATTERN.test(stripped) ? stripped : null;
}

/**
 * Validates strictly public HTTPS Google Maps URLs suitable for Google's
 * Maps Experience Agent Tools (`resolveMapsUrls`) and Gemini Maps Grounding.
 */
export function normalizeGoogleMapsUrl(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const cleaned = stripControlChars(raw).trim();
  if (!cleaned || cleaned.length > MAPS_TOOLS_URL_MAX_CHARS) return null;
  if (/[\u0000-\u001f\u007f]/u.test(raw)) return null;

  let parsed: URL;
  try {
    parsed = new URL(cleaned);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.port) {
    return null;
  }

  const host = parsed.hostname.toLowerCase();
  const path = parsed.pathname;

  if (host === "maps.app.goo.gl") {
    return path.length > 1 ? parsed.href : null;
  }
  if (host === "goo.gl") {
    return path.startsWith("/maps/") && path.length > "/maps/".length ? parsed.href : null;
  }
  if (MAPS_GOOGLE_HOST_PATTERN.test(host)) {
    return parsed.href;
  }
  if (GOOGLE_WEB_HOST_PATTERN.test(host) && (path === "/maps" || path.startsWith("/maps/"))) {
    return parsed.href;
  }
  return null;
}

export function isGoogleMapsShareUrl(raw: unknown): raw is string {
  return normalizeGoogleMapsUrl(raw) !== null;
}

function normalizePlaceNameInput(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const cleaned = stripControlChars(raw).trim();
  if (!cleaned) return null;
  const chars = Array.from(cleaned);
  return chars.length <= MAPS_TOOLS_NAME_MAX_CHARS
    ? cleaned
    : chars.slice(0, MAPS_TOOLS_NAME_MAX_CHARS).join("").trim();
}

async function readBoundedJson(response: Response, maxBytes: number): Promise<unknown> {
  const declaredLength = Number(response.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    await response.body?.cancel().catch(() => {});
    throw new Error("Maps Tools response exceeded size limit");
  }
  if (!response.body) return null;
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
        await reader.cancel().catch(() => {});
        throw new Error("Maps Tools response exceeded size limit");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const text = Buffer.concat(chunks, total).toString("utf8").trim();
  return text ? JSON.parse(text) : null;
}

function parseResolvedEntries(
  parsed: unknown,
  inputs: string[],
  inputFieldNames: readonly string[],
): MapsToolsResolvedPlace[] {
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return [];
  const root = parsed as Record<string, unknown>;
  // Official Google Maps Tools REST schemas:
  // - v1:resolveMapsUrls -> { entities: [{ place: "places/ChIJ..." }, ...] }
  // - v1:resolveNames    -> { results: [{ entity: { place: "places/ChIJ..." } }, ...] }
  const rawList =
    (Array.isArray(root.entities) && root.entities)
    || (Array.isArray(root.results) && root.results)
    || (Array.isArray(root.places) && root.places)
    || (Array.isArray(root.resolvedPlaces) && root.resolvedPlaces)
    || (Array.isArray(root.resolvedUrls) && root.resolvedUrls)
    || [];

  const allowedInputs = new Set(inputs);
  const out: MapsToolsResolvedPlace[] = [];
  const seen = new Set<string>();

  for (let i = 0; i < rawList.length; i += 1) {
    const entry = rawList[i];
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue;
    const obj = entry as Record<string, unknown>;
    const entityObj =
      obj.entity && typeof obj.entity === "object" && !Array.isArray(obj.entity)
        ? (obj.entity as Record<string, unknown>)
        : undefined;

    const rawPlace =
      entityObj?.place
      ?? entityObj?.placeId
      ?? entityObj?.place_id
      ?? entityObj?.id
      ?? obj.place
      ?? obj.placeId
      ?? obj.place_id
      ?? obj.id;
    const placeId = extractCanonicalGooglePlaceId(rawPlace);
    if (!placeId) continue;

    let matchedInput: string | undefined;
    for (const field of inputFieldNames) {
      const candidate = obj[field] ?? entityObj?.[field];
      if (typeof candidate === "string") {
        const trimmed = candidate.trim();
        if (allowedInputs.has(trimmed)) {
          matchedInput = trimmed;
          break;
        }
      }
    }
    if (!matchedInput && i < inputs.length) {
      matchedInput = inputs[i];
    }
    if (!matchedInput) continue;

    const dedupKey = `${matchedInput}\u0000${placeId}`;
    if (seen.has(dedupKey)) continue;
    seen.add(dedupKey);

    const rawResource = typeof entityObj?.place === "string"
      ? entityObj.place
      : typeof obj.place === "string"
        ? obj.place
        : undefined;
    const resourceName = rawResource?.startsWith("places/")
      ? `places/${placeId}`
      : undefined;
    out.push({
      input: matchedInput,
      placeId,
      ...(resourceName ? { resourceName } : {}),
    });
  }

  return out;
}

/**
 * Resolves public HTTPS Google Maps share URLs into canonical Google Place IDs
 * via Google's `$0` Maps Experience Agent Tools endpoint (`v1:resolveMapsUrls`).
 *
 * Returns `null` when unconfigured or on any upstream error (`403`/`404`/timeout/network)
 * so callers can fall back transparently to existing resolvers.
 */
export async function resolveMapsUrlsWithMapsTools(
  urls: readonly string[],
  options: MapsToolsResolveOptions = {},
): Promise<MapsToolsResolvedPlace[] | null> {
  if (!Array.isArray(urls)) return [];
  const validUrls: string[] = [];
  const seen = new Set<string>();
  for (const raw of urls) {
    const normalized = normalizeGoogleMapsUrl(raw);
    if (!normalized || seen.has(normalized)) continue;
    seen.add(normalized);
    validUrls.push(normalized);
    if (validUrls.length >= MAPS_TOOLS_MAX_BATCH_SIZE) break;
  }
  if (validUrls.length === 0) return [];

  const apiKey = resolveMapsToolsApiKey(options.env ?? process.env);
  if (!apiKey) return null;

  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? MAPS_TOOLS_TIMEOUT_MS;

  try {
    const response = await fetchImpl(`${MAPS_TOOLS_BASE_URL}/v1:resolveMapsUrls`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-Goog-Api-Key": apiKey,
        "User-Agent": "Savvy backend maps-tools/1.0",
      },
      body: JSON.stringify({ urls: validUrls }),
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (response.status >= 300 && response.status < 400) {
      await response.body?.cancel().catch(() => {});
      console.warn(`[maps-tools] resolveMapsUrls status=${response.status}`);
      return null;
    }
    if (!response.ok) {
      await response.body?.cancel().catch(() => {});
      if (response.status !== 403 && response.status !== 404) {
        console.warn(`[maps-tools] resolveMapsUrls status=${response.status}`);
      }
      return null;
    }
    const parsed = await readBoundedJson(response, MAPS_TOOLS_RESPONSE_MAX_BYTES);
    return parseResolvedEntries(parsed, validUrls, ["url", "mapsUrl", "originalUrl", "inputUrl"]);
  } catch {
    return null;
  }
}

/**
 * Resolves place name strings into canonical Google Place IDs via Google's
 * `$0` Maps Experience Agent Tools endpoint (`v1:resolveNames`).
 *
 * Returns `null` when unconfigured or on any upstream error (`403`/`404`/timeout/network)
 * so callers can fall back transparently to existing resolvers.
 */
export async function resolveNamesWithMapsTools(
  names: readonly string[],
  options: MapsToolsResolveOptions = {},
): Promise<MapsToolsResolvedPlace[] | null> {
  if (!Array.isArray(names)) return [];
  const validNames: string[] = [];
  const seen = new Set<string>();
  for (const raw of names) {
    const normalized = normalizePlaceNameInput(raw);
    if (!normalized || seen.has(normalized)) continue;
    seen.add(normalized);
    validNames.push(normalized);
    if (validNames.length >= MAPS_TOOLS_MAX_BATCH_SIZE) break;
  }
  if (validNames.length === 0) return [];

  const apiKey = resolveMapsToolsApiKey(options.env ?? process.env);
  if (!apiKey) return null;

  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? MAPS_TOOLS_TIMEOUT_MS;

  try {
    const response = await fetchImpl(`${MAPS_TOOLS_BASE_URL}/v1:resolveNames`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-Goog-Api-Key": apiKey,
        "User-Agent": "Savvy backend maps-tools/1.0",
      },
      body: JSON.stringify({ queries: validNames.map((text) => ({ text })) }),
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (response.status >= 300 && response.status < 400) {
      await response.body?.cancel().catch(() => {});
      console.warn(`[maps-tools] resolveNames status=${response.status}`);
      return null;
    }
    if (!response.ok) {
      await response.body?.cancel().catch(() => {});
      if (response.status !== 403 && response.status !== 404) {
        console.warn(`[maps-tools] resolveNames status=${response.status}`);
      }
      return null;
    }
    const parsed = await readBoundedJson(response, MAPS_TOOLS_RESPONSE_MAX_BYTES);
    return parseResolvedEntries(parsed, validNames, ["name", "query", "inputName", "text"]);
  } catch {
    return null;
  }
}
