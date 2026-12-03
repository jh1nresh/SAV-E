import {
  normalizeChinaPlaceResolveRequest,
  resolveChinaPlace,
} from "./chinaPlaceResolver.js";
import {
  RelatedPlaceSourcesOwnerRateLimiter,
  type RelatedPlaceSourcesQuotaResult,
} from "./relatedPlaceSourcesEndpoint.js";

export type PlacePhotoResolveRequest = {
  name: string;
  address?: string;
  latitude?: number;
  longitude?: number;
  googlePlaceId?: string;
  providerPlaceId?: string;
  locationProvider?: string;
};

export type PlacePhotoResolveResult =
  | {
      provider: "amap";
      url: string;
      requiresGoogleAttribution: false;
      attribution: "AMap";
    }
  | {
      provider: "google_places";
      url: string;
      requiresGoogleAttribution: true;
      attribution: "Google Maps";
      authorName?: string;
    };

export const PLACE_PHOTO_RESOLVE_MAX_BODY_BYTES = 16 * 1_024;
export const PLACE_PHOTO_PROXY_MAX_BYTES = 4 * 1_024 * 1_024;
export const PLACE_PHOTO_TIMEOUT_MS = 8_000;
export const PLACE_PHOTO_DEFAULT_MAX_WIDTH = 800;
export const PLACE_PHOTO_MIN_WIDTH = 200;
export const PLACE_PHOTO_MAX_WIDTH = 1_200;
export const PLACE_PHOTO_CACHE_TTL_MS = 30 * 60 * 1_000;
export const PLACE_PHOTO_NEGATIVE_CACHE_TTL_MS = 5 * 60 * 1_000;
export const PLACE_PHOTO_CACHE_MAX_ENTRIES = 1_000;

const GOOGLE_PHOTO_REF_PATTERN = /^places\/[A-Za-z0-9_-]{1,200}\/photos\/[A-Za-z0-9_-]{1,400}$/;
const GOOGLE_PLACE_ID_PATTERN = /^[A-Za-z0-9_-]{1,180}$/;
const ALLOWED_IMAGE_MIME_TYPES = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
  "image/avif",
  "image/gif",
]);

export class PlacePhotoInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "PlacePhotoInputError";
  }
}

export function createPlacePhotoResolveRateLimiter(
  limit = 60,
  windowMs = 60 * 1_000,
  now: () => number = Date.now,
): RelatedPlaceSourcesOwnerRateLimiter {
  return new RelatedPlaceSourcesOwnerRateLimiter(limit, windowMs, 10_000, now);
}

export function createPlacePhotoProxyRateLimiter(
  limit = 120,
  windowMs = 60 * 1_000,
  now: () => number = Date.now,
): RelatedPlaceSourcesOwnerRateLimiter {
  return new RelatedPlaceSourcesOwnerRateLimiter(limit, windowMs, 10_000, now);
}

type CacheEntry = {
  value: PlacePhotoResolveResult | null;
  expiresAt: number;
};

export class PlacePhotoResolveCache {
  private readonly entries = new Map<string, CacheEntry>();

  constructor(
    private readonly maxEntries = PLACE_PHOTO_CACHE_MAX_ENTRIES,
    private readonly positiveTtlMs = PLACE_PHOTO_CACHE_TTL_MS,
    private readonly negativeTtlMs = PLACE_PHOTO_NEGATIVE_CACHE_TTL_MS,
    private readonly now: () => number = Date.now,
  ) {}

  get(key: string): { hit: true; value: PlacePhotoResolveResult | null } | { hit: false } {
    const entry = this.entries.get(key);
    if (!entry) return { hit: false };
    if (entry.expiresAt <= this.now()) {
      this.entries.delete(key);
      return { hit: false };
    }
    // Refresh LRU order.
    this.entries.delete(key);
    this.entries.set(key, entry);
    return { hit: true, value: entry.value };
  }

  set(key: string, value: PlacePhotoResolveResult | null): void {
    const ttl = value ? this.positiveTtlMs : this.negativeTtlMs;
    if (this.entries.has(key)) {
      this.entries.delete(key);
    } else if (this.entries.size >= this.maxEntries) {
      const oldestKey = this.entries.keys().next().value;
      if (oldestKey !== undefined) this.entries.delete(oldestKey);
    }
    this.entries.set(key, { value, expiresAt: this.now() + ttl });
  }

  get size(): number {
    return this.entries.size;
  }
}

function cleanBoundedText(value: unknown, maxChars: number): string | undefined {
  if (typeof value !== "string") return undefined;
  const clean = value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/gu, "").trim();
  if (!clean) return undefined;
  const chars = Array.from(clean);
  return chars.length <= maxChars ? clean : chars.slice(0, maxChars).join("");
}

export function normalizePlacePhotoResolveRequest(raw: unknown): PlacePhotoResolveRequest {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new PlacePhotoInputError("Request body must be a JSON object");
  }
  const body = raw as Record<string, unknown>;
  const name = cleanBoundedText(body.name, 200);
  if (!name) {
    throw new PlacePhotoInputError("name is required");
  }
  const address = cleanBoundedText(body.address, 300);
  const googlePlaceId = cleanBoundedText(body.googlePlaceId, 180);
  const providerPlaceId = cleanBoundedText(body.providerPlaceId, 200);
  const locationProvider = cleanBoundedText(body.locationProvider, 40)?.toLowerCase();

  let latitude: number | undefined;
  let longitude: number | undefined;
  if (body.latitude !== undefined && body.latitude !== null) {
    if (typeof body.latitude !== "number" || !Number.isFinite(body.latitude) || body.latitude < -90 || body.latitude > 90) {
      throw new PlacePhotoInputError("latitude must be a finite number between -90 and 90");
    }
    latitude = body.latitude;
  }
  if (body.longitude !== undefined && body.longitude !== null) {
    if (typeof body.longitude !== "number" || !Number.isFinite(body.longitude) || body.longitude < -180 || body.longitude > 180) {
      throw new PlacePhotoInputError("longitude must be a finite number between -180 and 180");
    }
    longitude = body.longitude;
  }
  if ((latitude !== undefined) !== (longitude !== undefined)) {
    throw new PlacePhotoInputError("latitude and longitude must be provided together");
  }
  if (latitude === 0 && longitude === 0) {
    latitude = undefined;
    longitude = undefined;
  }

  return {
    name,
    ...(address ? { address } : {}),
    ...(latitude !== undefined && longitude !== undefined ? { latitude, longitude } : {}),
    ...(googlePlaceId ? { googlePlaceId } : {}),
    ...(providerPlaceId ? { providerPlaceId } : {}),
    ...(locationProvider ? { locationProvider } : {}),
  };
}

export function isValidGooglePhotoRef(ref: unknown): ref is string {
  return typeof ref === "string" && GOOGLE_PHOTO_REF_PATTERN.test(ref);
}

export function clampPhotoMaxWidth(raw: string | null | undefined): number {
  if (raw === null || raw === undefined || raw.trim() === "") {
    return PLACE_PHOTO_DEFAULT_MAX_WIDTH;
  }
  if (!/^-?\d+(?:\.\d+)?$/.test(raw.trim())) {
    throw new PlacePhotoInputError("maxWidth must be a number");
  }
  const parsed = Math.round(Number(raw.trim()));
  if (!Number.isFinite(parsed)) {
    throw new PlacePhotoInputError("maxWidth must be a finite number");
  }
  return Math.min(PLACE_PHOTO_MAX_WIDTH, Math.max(PLACE_PHOTO_MIN_WIDTH, parsed));
}

export function isInsideMainlandChinaCoords(latitude: number, longitude: number): boolean {
  if (latitude < 18.1 || latitude > 53.6 || longitude < 73.4 || longitude > 135.1) {
    return false;
  }
  // Exclude Taiwan/Penghu/Kinmen/Matsu & HK/Macau boxes matching iOS ChinaCoordinateTransform.
  if (
    (latitude >= 21.75 && latitude <= 25.45 && longitude >= 119.3 && longitude <= 122.3)
    || (latitude >= 24.38 && latitude <= 24.53 && longitude >= 118.2 && longitude <= 118.5)
    || (latitude >= 25.94 && latitude <= 26.4 && longitude >= 119.88 && longitude <= 120.55)
    || (latitude >= 22.1 && latitude <= 22.58 && longitude >= 113.5 && longitude <= 114.45)
  ) {
    return false;
  }
  return true;
}

function shouldPreferAmap(request: PlacePhotoResolveRequest): boolean {
  if (request.locationProvider === "amap") return true;
  if (request.latitude !== undefined && request.longitude !== undefined) {
    return isInsideMainlandChinaCoords(request.latitude, request.longitude);
  }
  return false;
}

function cacheKeyFor(request: PlacePhotoResolveRequest, publicOrigin: string): string {
  const latKey = request.latitude !== undefined ? request.latitude.toFixed(3) : "";
  const lngKey = request.longitude !== undefined ? request.longitude.toFixed(3) : "";
  return JSON.stringify([
    publicOrigin,
    request.locationProvider ?? "",
    request.googlePlaceId ?? "",
    request.providerPlaceId ?? "",
    request.name.toLowerCase(),
    (request.address ?? "").toLowerCase(),
    latKey,
    lngKey,
  ]);
}

function isAllowedGoogleImageHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  return (
    host === "places.googleapis.com"
    || host === "lh3.googleusercontent.com"
    || host.endsWith(".googleusercontent.com")
    || host.endsWith(".ggpht.com")
  );
}

async function readBoundedBytes(response: Response, maxBytes: number): Promise<Buffer> {
  const declaredLength = Number(response.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    throw new Error("Upstream response exceeded size limit");
  }
  if (!response.body) return Buffer.alloc(0);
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
        throw new Error("Upstream response exceeded size limit");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  return Buffer.concat(chunks, total);
}

type GooglePhotoEntry = {
  name?: unknown;
  authorAttributions?: unknown;
};

function extractFirstGooglePhoto(rawPhotos: unknown): { ref: string; authorName?: string } | null {
  if (!Array.isArray(rawPhotos)) return null;
  for (const item of rawPhotos) {
    if (!item || typeof item !== "object" || Array.isArray(item)) continue;
    const photo = item as GooglePhotoEntry;
    if (!isValidGooglePhotoRef(photo.name)) continue;
    let authorName: string | undefined;
    if (Array.isArray(photo.authorAttributions)) {
      const firstAuthor = photo.authorAttributions[0];
      if (firstAuthor && typeof firstAuthor === "object" && !Array.isArray(firstAuthor)) {
        authorName = cleanBoundedText((firstAuthor as Record<string, unknown>).displayName, 120);
      }
    }
    return { ref: photo.name, ...(authorName ? { authorName } : {}) };
  }
  return null;
}

async function lookupGooglePlacePhoto(
  request: PlacePhotoResolveRequest,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
): Promise<{ ref: string; authorName?: string } | null> {
  if (request.googlePlaceId && GOOGLE_PLACE_ID_PATTERN.test(request.googlePlaceId)) {
    try {
      const detailRes = await fetchImpl(
        `https://places.googleapis.com/v1/places/${encodeURIComponent(request.googlePlaceId)}`,
        {
          method: "GET",
          headers: {
            "X-Goog-Api-Key": apiKey,
            "X-Goog-FieldMask": "photos",
            Accept: "application/json",
          },
          redirect: "manual",
          signal: AbortSignal.timeout(timeoutMs),
        },
      );
      if (detailRes.ok) {
        const bytes = await readBoundedBytes(detailRes, 128 * 1_024);
        const parsed = JSON.parse(bytes.toString("utf8")) as { photos?: unknown };
        const found = extractFirstGooglePhoto(parsed.photos);
        if (found) return found;
      }
    } catch {
      // Fall through to searchText.
    }
  }

  const textQuery = [request.name, request.address].filter(Boolean).join(" ").slice(0, 240);
  const body: Record<string, unknown> = {
    textQuery,
    pageSize: 1,
  };
  if (request.latitude !== undefined && request.longitude !== undefined) {
    body.locationBias = {
      circle: {
        center: { latitude: request.latitude, longitude: request.longitude },
        radius: 1_500,
      },
    };
  }
  try {
    const searchRes = await fetchImpl("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": apiKey,
        "X-Goog-FieldMask": "places.id,places.photos",
        Accept: "application/json",
      },
      body: JSON.stringify(body),
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!searchRes.ok) return null;
    const bytes = await readBoundedBytes(searchRes, 128 * 1_024);
    const parsed = JSON.parse(bytes.toString("utf8")) as {
      places?: Array<{ photos?: unknown }>;
    };
    return extractFirstGooglePhoto(parsed.places?.[0]?.photos);
  } catch {
    return null;
  }
}

export function resolvePublicApiOrigin(
  headers: Record<string, string | string[] | undefined>,
  env: NodeJS.ProcessEnv = process.env,
): string {
  const configured = env.SAVE_PUBLIC_API_ORIGIN?.trim();
  if (configured) {
    try {
      const parsed = new URL(configured);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        return parsed.origin;
      }
    } catch {
      // Ignore malformed override.
    }
  }
  const rawHost = Array.isArray(headers.host) ? headers.host[0] : headers.host;
  const host = (rawHost ?? "").trim();
  const isValidHost =
    host.length > 0
    && host.length <= 253
    && !host.includes("..")
    && (/^[a-z0-9.-]+(?::\d{1,5})?$/i.test(host) || /^\[::1\](?::\d{1,5})?$/.test(host));
  if (!isValidHost) {
    return "https://wanderly-api-production.up.railway.app";
  }
  const rawProto = Array.isArray(headers["x-forwarded-proto"])
    ? headers["x-forwarded-proto"][0]
    : headers["x-forwarded-proto"];
  const forwardedProto = (rawProto ?? "").split(",")[0]?.trim().toLowerCase();
  const isLocal = /^(localhost|127\.0\.0\.1|\[::1\])(?::\d+)?$/i.test(host);
  const proto = forwardedProto === "http" || forwardedProto === "https"
    ? forwardedProto
    : (isLocal ? "http" : "https");
  return `${proto}://${host}`;
}

export type ResolvePlacePhotoEndpointResult =
  | { statusCode: 200; body: PlacePhotoResolveResult }
  | { statusCode: 400 | 404 | 503; body: { error: string } }
  | { statusCode: 429; body: { error: string; retry_after_seconds: number }; retryAfterSeconds: number };

export async function executePlacePhotoResolve(
  rawBody: unknown,
  options: {
    publicOrigin: string;
    env?: NodeJS.ProcessEnv;
    fetchImpl?: typeof fetch;
    timeoutMs?: number;
    cache?: PlacePhotoResolveCache;
    consumeQuota?: () => RelatedPlaceSourcesQuotaResult;
  },
): Promise<ResolvePlacePhotoEndpointResult> {
  let request: PlacePhotoResolveRequest;
  try {
    request = normalizePlacePhotoResolveRequest(rawBody);
  } catch (error) {
    return {
      statusCode: 400,
      body: { error: error instanceof Error ? error.message : "Invalid place photo resolve request" },
    };
  }

  if (options.consumeQuota) {
    const quota = options.consumeQuota();
    if (!quota.allowed) {
      return {
        statusCode: 429,
        retryAfterSeconds: quota.retryAfterSeconds,
        body: {
          error: "Too many photo resolve requests; please try again shortly",
          retry_after_seconds: quota.retryAfterSeconds,
        },
      };
    }
  }

  const origin = options.publicOrigin.replace(/\/+$/, "");
  const key = cacheKeyFor(request, origin);
  const cached = options.cache?.get(key);
  if (cached?.hit) {
    return cached.value
      ? { statusCode: 200, body: cached.value }
      : { statusCode: 404, body: { error: "No photo found for place" } };
  }

  const env = options.env ?? process.env;
  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? PLACE_PHOTO_TIMEOUT_MS;
  const amapDomesticKey = env.AMAP_WEB_SERVICE_KEY?.trim();
  const amapIntlKey = env.AMAP_INTERNATIONAL_WEB_SERVICE_KEY?.trim();
  const amapAuthorized = env.AMAP_USAGE_AUTHORIZED === "true";
  const googleApiKey = env.GOOGLE_PLACES_API_KEY?.trim();

  let resolved: PlacePhotoResolveResult | null = null;

  if (shouldPreferAmap(request) && amapAuthorized && (amapDomesticKey || amapIntlKey)) {
    try {
      const queryText = [request.name, request.address].filter(Boolean).join(" ").slice(0, 80);
      const chinaReq = normalizeChinaPlaceResolveRequest({
        query: queryText,
        provider: "china",
        ...(request.latitude !== undefined && request.longitude !== undefined
          ? { near: { latitude: request.latitude, longitude: request.longitude } }
          : {}),
      });
      const pickAmapPhoto = (
        matches: Awaited<ReturnType<typeof resolveChinaPlace>>["matches"],
      ): string | undefined => {
        if (request.providerPlaceId) {
          // Never substitute another branch/business's photo when an exact providerPlaceId was requested.
          return matches.find((m) => m.id === request.providerPlaceId && m.photoUrls.length > 0)?.photoUrls[0];
        }
        return matches.find((m) => m.photoUrls.length > 0)?.photoUrls[0];
      };

      const firstPass = await resolveChinaPlace(chinaReq, {
        usageAuthorized: true,
        internationalApiKey: amapIntlKey,
        domesticApiKey: amapDomesticKey,
        fetcher: fetchImpl,
        timeoutMs,
      });
      let photoUrl = pickAmapPhoto(firstPass.matches);

      // If international AMap returned matches with empty photoUrls, resolveChinaPlace
      // stops before querying domestic AMap (v5 show_fields=photos). Retry domestic directly.
      if (!photoUrl && amapIntlKey && amapDomesticKey && firstPass.matches.length > 0 && firstPass.matches[0]?.coordinateSystem === "WGS84") {
        const domesticPass = await resolveChinaPlace(chinaReq, {
          usageAuthorized: true,
          domesticApiKey: amapDomesticKey,
          fetcher: fetchImpl,
          timeoutMs,
        });
        photoUrl = pickAmapPhoto(domesticPass.matches);
      }

      if (photoUrl) {
        resolved = {
          provider: "amap",
          url: photoUrl,
          requiresGoogleAttribution: false,
          attribution: "AMap",
        };
      }
    } catch {
      // Fall through to Google Places if available.
    }
  }

  if (!resolved && googleApiKey) {
    const googlePhoto = await lookupGooglePlacePhoto(request, googleApiKey, fetchImpl, timeoutMs);
    if (googlePhoto) {
      const proxyUrl = `${origin}/v0/places/photo?ref=${encodeURIComponent(googlePhoto.ref)}&maxWidth=${PLACE_PHOTO_DEFAULT_MAX_WIDTH}`;
      resolved = {
        provider: "google_places",
        url: proxyUrl,
        requiresGoogleAttribution: true,
        attribution: "Google Maps",
        ...(googlePhoto.authorName ? { authorName: googlePhoto.authorName } : {}),
      };
    }
  }

  if (!resolved && !googleApiKey && !(amapAuthorized && (amapDomesticKey || amapIntlKey))) {
    return { statusCode: 503, body: { error: "Place photo resolution is not configured" } };
  }

  options.cache?.set(key, resolved);
  if (!resolved) {
    return { statusCode: 404, body: { error: "No photo found for place" } };
  }
  return { statusCode: 200, body: resolved };
}

export type ProxyPlacePhotoResult =
  | { statusCode: 200; contentType: string; bytes: Buffer }
  | { statusCode: 400 | 404 | 502 | 503; body: { error: string } }
  | { statusCode: 429; body: { error: string; retry_after_seconds: number }; retryAfterSeconds: number };

export async function executePlacePhotoProxy(
  url: URL,
  options: {
    env?: NodeJS.ProcessEnv;
    fetchImpl?: typeof fetch;
    timeoutMs?: number;
    maxBytes?: number;
    consumeQuota?: () => RelatedPlaceSourcesQuotaResult;
  } = {},
): Promise<ProxyPlacePhotoResult> {
  const ref = url.searchParams.get("ref");
  if (!isValidGooglePhotoRef(ref)) {
    return { statusCode: 400, body: { error: "Invalid photo ref" } };
  }

  let maxWidth: number;
  try {
    maxWidth = clampPhotoMaxWidth(url.searchParams.get("maxWidth"));
  } catch (error) {
    return {
      statusCode: 400,
      body: { error: error instanceof Error ? error.message : "Invalid maxWidth" },
    };
  }

  if (options.consumeQuota) {
    const quota = options.consumeQuota();
    if (!quota.allowed) {
      return {
        statusCode: 429,
        retryAfterSeconds: quota.retryAfterSeconds,
        body: {
          error: "Too many photo proxy requests; please try again shortly",
          retry_after_seconds: quota.retryAfterSeconds,
        },
      };
    }
  }

  const env = options.env ?? process.env;
  const apiKey = env.GOOGLE_PLACES_API_KEY?.trim();
  if (!apiKey) {
    return { statusCode: 503, body: { error: "Place photo proxy is not configured" } };
  }

  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? PLACE_PHOTO_TIMEOUT_MS;
  const maxBytes = options.maxBytes ?? PLACE_PHOTO_PROXY_MAX_BYTES;

  let currentUrl = `https://places.googleapis.com/v1/${ref}/media?maxWidthPx=${maxWidth}`;
  let sendApiKey = true;

  for (let hop = 0; hop < 3; hop += 1) {
    let upstream: Response;
    try {
      const headers: Record<string, string> = {
        Accept: "image/jpeg,image/png,image/webp,image/avif,image/*",
      };
      if (sendApiKey) headers["X-Goog-Api-Key"] = apiKey;
      upstream = await fetchImpl(currentUrl, {
        method: "GET",
        headers,
        redirect: "manual",
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      return { statusCode: 502, body: { error: "Upstream photo fetch failed" } };
    }

    if (upstream.status >= 300 && upstream.status < 400) {
      const location = upstream.headers.get("location");
      if (!location || hop === 2) {
        return { statusCode: 502, body: { error: "Photo redirect rejected" } };
      }
      let nextUrl: URL;
      try {
        nextUrl = new URL(location, currentUrl);
      } catch {
        return { statusCode: 502, body: { error: "Photo redirect invalid" } };
      }
      if (
        nextUrl.protocol !== "https:"
        || nextUrl.username
        || nextUrl.password
        || nextUrl.port
        || !isAllowedGoogleImageHost(nextUrl.hostname)
      ) {
        return { statusCode: 502, body: { error: "Photo redirect host not allowed" } };
      }
      currentUrl = nextUrl.href;
      // Never forward Google API key to redirected googleusercontent CDN hosts.
      sendApiKey = nextUrl.hostname.toLowerCase() === "places.googleapis.com";
      continue;
    }

    if (upstream.status === 404) {
      return { statusCode: 404, body: { error: "Photo not found" } };
    }
    if (!upstream.ok) {
      return { statusCode: 502, body: { error: "Upstream photo unavailable" } };
    }

    const rawContentType = (upstream.headers.get("content-type") ?? "").split(";")[0]?.trim().toLowerCase() ?? "";
    if (!ALLOWED_IMAGE_MIME_TYPES.has(rawContentType)) {
      return { statusCode: 502, body: { error: "Upstream response is not a supported image" } };
    }

    try {
      const bytes = await readBoundedBytes(upstream, maxBytes);
      if (bytes.byteLength === 0) {
        return { statusCode: 502, body: { error: "Upstream photo was empty" } };
      }
      return { statusCode: 200, contentType: rawContentType, bytes };
    } catch {
      return { statusCode: 502, body: { error: "Upstream photo exceeded size limit" } };
    }
  }

  return { statusCode: 502, body: { error: "Too many photo redirects" } };
}
