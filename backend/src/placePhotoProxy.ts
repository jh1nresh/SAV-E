import type { LookupAddress } from "node:dns";
import { lookup as dnsLookup } from "node:dns/promises";
import type { ClientRequest, IncomingMessage } from "node:http";
import { request as httpsRequest, type RequestOptions as HttpsRequestOptions } from "node:https";
import { isIP } from "node:net";
import {
  normalizeChinaPlaceResolveRequest,
  resolveChinaPlace,
} from "./chinaPlaceResolver.js";
import { gcj02ToWgs84, isInsideMainlandChinaBoundary } from "./publicDiscovery.js";
import {
  RelatedPlaceSourcesOwnerRateLimiter,
  type RelatedPlaceSourcesQuotaResult,
} from "./relatedPlaceSourcesEndpoint.js";
import {
  isPrivateIPAddress,
  isSafePublicHTTPURLByHostname,
} from "./sourceSearchWorker.js";

export type PlacePhotoResolveRequest = {
  name: string;
  address?: string;
  latitude?: number;
  longitude?: number;
  coordinateSystem?: string;
  googlePlaceId?: string;
  providerPlaceId?: string;
  locationProvider?: string;
  mapSafeOnly?: boolean;
  sourceUrl?: string;
};

export type PlacePhotoItem = {
  url: string;
  authorName?: string;
};

export type PlacePhotoResolveResult =
  | {
      provider: "amap";
      url: string;
      photoUrls: string[];
      photos: PlacePhotoItem[];
      requiresGoogleAttribution: false;
      attribution: "AMap";
    }
  | {
      provider: "source_og";
      url: string;
      photoUrls: string[];
      photos: PlacePhotoItem[];
      requiresGoogleAttribution: false;
      attribution: "Source Preview";
    }
  | {
      provider: "wikimedia";
      url: string;
      photoUrls: string[];
      photos: PlacePhotoItem[];
      requiresGoogleAttribution: false;
      attribution: "Wikimedia Commons";
    }
  | {
      provider: "google_places";
      url: string;
      photoUrls: string[];
      photos: PlacePhotoItem[];
      requiresGoogleAttribution: true;
      attribution: "Google Maps";
      authorName?: string;
    };

export const PLACE_PHOTO_RESOLVE_MAX_BODY_BYTES = 16 * 1_024;
export const PLACE_PHOTO_PROXY_MAX_BYTES = 4 * 1_024 * 1_024;
export const PLACE_MEDIA_PROXY_MAX_BYTES = 8 * 1_024 * 1_024;
export const PLACE_MEDIA_PROXY_TIMEOUT_MS = 10_000;
export const PLACE_MEDIA_PROXY_MAX_REDIRECTS = 2;
export const PLACE_PHOTO_TIMEOUT_MS = 8_000;
export const PLACE_PHOTO_DEFAULT_MAX_WIDTH = 800;
export const PLACE_PHOTO_MIN_WIDTH = 200;
export const PLACE_PHOTO_MAX_WIDTH = 1_200;
export const PLACE_PHOTO_MAX_GALLERY_COUNT = 6;
export const PLACE_PHOTO_CANDIDATE_MAX_DISTANCE_METERS = 300;
export const PLACE_PHOTO_LARGE_VENUE_MAX_DISTANCE_METERS = 600;
const PLACE_PHOTO_NEARBY_RADIUS_METERS = 60;
const PLACE_PHOTO_NEARBY_ROOFTOP_MAX_DISTANCE_METERS = 25;
const PLACE_PHOTO_NEARBY_COMPETING_RADIUS_METERS = 35;
const GOOGLE_V1_SEARCH_PAGE_SIZE = 10;
const GOOGLE_LEGACY_MAX_CANDIDATES = 20;
export const PLACE_PHOTO_CACHE_TTL_MS = 30 * 60 * 1_000;
export const PLACE_PHOTO_NEGATIVE_CACHE_TTL_MS = 5 * 60 * 1_000;
export const PLACE_PHOTO_CACHE_MAX_ENTRIES = 1_000;

const GOOGLE_PHOTO_REF_PATTERN = /^places\/[A-Za-z0-9_-]{1,200}\/photos\/[A-Za-z0-9_-]{1,1200}$/;
const LEGACY_GOOGLE_PHOTO_TOKEN_PATTERN = /^[A-Za-z0-9_-]{10,1200}$/;
const LEGACY_GOOGLE_PHOTO_REF_PATTERN = /^legacy:([A-Za-z0-9_-]{10,1200})$/;
const GOOGLE_PLACE_ID_PATTERN = /^[A-Za-z0-9_-]{1,180}$/;
const ALLOWED_IMAGE_MIME_TYPES = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
  "image/avif",
  "image/gif",
]);
const ALLOWED_MEDIA_IMAGE_MIME_TYPES = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
  "image/gif",
  "image/avif",
  "image/heic",
]);
const MEDIA_PROXY_ACCEPT_HEADER = "image/avif,image/webp,image/jpeg,image/png,image/*;q=0.8";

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
  const coordinateSystem = cleanBoundedText(body.coordinateSystem, 20)?.toUpperCase();
  const googlePlaceId = cleanBoundedText(body.googlePlaceId, 180);
  const providerPlaceId = cleanBoundedText(body.providerPlaceId, 200);
  const locationProvider = cleanBoundedText(body.locationProvider, 40)?.toLowerCase();
  const sourceUrl = cleanBoundedText(body.sourceUrl, 2_048);

  let mapSafeOnly: boolean | undefined;
  if (body.mapSafeOnly !== undefined && body.mapSafeOnly !== null) {
    if (typeof body.mapSafeOnly !== "boolean") {
      throw new PlacePhotoInputError("mapSafeOnly must be a boolean");
    }
    mapSafeOnly = body.mapSafeOnly;
  }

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
    ...(coordinateSystem ? { coordinateSystem } : {}),
    ...(googlePlaceId ? { googlePlaceId } : {}),
    ...(providerPlaceId ? { providerPlaceId } : {}),
    ...(locationProvider ? { locationProvider } : {}),
    ...(mapSafeOnly !== undefined ? { mapSafeOnly } : {}),
    ...(sourceUrl ? { sourceUrl } : {}),
  };
}

export function isValidGooglePhotoRef(ref: unknown): ref is string {
  return (
    typeof ref === "string"
    && (GOOGLE_PHOTO_REF_PATTERN.test(ref) || LEGACY_GOOGLE_PHOTO_REF_PATTERN.test(ref))
  );
}

export function extractLegacyGooglePhotoToken(ref: string): string | null {
  const match = LEGACY_GOOGLE_PHOTO_REF_PATTERN.exec(ref);
  return match?.[1] ?? null;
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
  return isInsideMainlandChinaBoundary(latitude, longitude);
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
    request.mapSafeOnly === true ? "map_safe" : "full",
    request.sourceUrl ?? "",
    request.locationProvider ?? "",
    request.coordinateSystem ?? "",
    request.googlePlaceId ?? "",
    request.providerPlaceId ?? "",
    request.name.toLowerCase(),
    (request.address ?? "").toLowerCase(),
    latKey,
    lngKey,
  ]);
}

const GOOGLE_FORBIDDEN_MAP_HOST_PATTERN =
  /(?:^|\.)(?:google\.[a-z]{2,3}(?:\.[a-z]{2})?|googleapis\.com|googleusercontent\.com|ggpht\.com|gstatic\.com|goo\.gl|g\.co)$/i;
const PRIVATE_HOSTNAME_SUFFIX_PATTERN = /\.(?:local|internal|localhost|home\.arpa)$/i;
const WIKIMEDIA_GENERIC_ASSET_PATTERN =
  /(?:\.svg(?:\.png)?(?:$|\/|\?)|(?:^|\/)(?:Flag_of_|Map_|Locator_|Nuvola_|Disambig|Question_book|Commons-logo|Wiki_letter|Ambox_))/i;
const WIKIMEDIA_THUMBNAIL_HOSTS = new Set(["upload.wikimedia.org", "thumb.wikimedia.org"]);
const WIKIMEDIA_USER_AGENT = "SavvyApp/1.0 (https://savvy.app; contact@savvy.app)";
const MAP_SAFE_HTML_MAX_BYTES = 64 * 1_024;
const MAP_SAFE_WIKIMEDIA_JSON_MAX_BYTES = 64 * 1_024;
const WIKIMEDIA_TITLE_MAX_DISTANCE_METERS = 1_500;

export type HostLookupFn = (hostname: string) => Promise<Array<{ address: string }>>;
export type PinnedHttpsRequestFn = (
  options: HttpsRequestOptions,
  callback: (res: IncomingMessage) => void,
) => ClientRequest;

type ResolvedPublicAddress = {
  host: string;
  address: string;
  family: 4 | 6;
};

function normalizeHostname(url: URL): string {
  return url.hostname.toLowerCase().replace(/^\[/, "").replace(/\]$/, "").replace(/\.+$/, "");
}

function containsPlacesPhotoProxyPath(pathname: string): boolean {
  const segments: string[] = [];
  for (const rawSegment of pathname.split("/")) {
    if (!rawSegment) continue;
    let decoded = rawSegment;
    try {
      decoded = decodeURIComponent(rawSegment);
    } catch {
      // Keep malformed percent-escape literal.
    }
    for (const part of decoded.toLowerCase().split("/")) {
      if (part) segments.push(part);
    }
  }
  for (let i = 0; i <= segments.length - 3; i += 1) {
    if (
      segments[i] === "v0"
      && segments[i + 1] === "places"
      && (segments[i + 2] === "photo" || segments[i + 2] === "media")
    ) {
      return true;
    }
  }
  return false;
}

export function normalizeMapSafePublicHttpsUrl(
  raw: unknown,
  publicOrigin?: string,
): string | null {
  if (typeof raw !== "string") return null;
  if (/[\u0000-\u001f\u007f]/u.test(raw)) return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 2_048) return null;
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.port) {
    return null;
  }
  if (!isSafePublicHTTPURLByHostname(parsed)) return null;
  const host = normalizeHostname(parsed);
  if (
    !host
    || host === "localhost"
    || host.startsWith(".")
    || host.includes("..")
    || PRIVATE_HOSTNAME_SUFFIX_PATTERN.test(host)
  ) {
    return null;
  }
  if (host.includes(":") || isIP(host) !== 0) {
    if (isPrivateIPAddress(host)) return null;
  } else if (!host.includes(".")) {
    return null;
  }
  if (GOOGLE_FORBIDDEN_MAP_HOST_PATTERN.test(host)) {
    return null;
  }
  if (containsPlacesPhotoProxyPath(parsed.pathname)) {
    return null;
  }
  if (publicOrigin) {
    try {
      const originUrl = new URL(publicOrigin);
      if (normalizeHostname(originUrl) === host && containsPlacesPhotoProxyPath(parsed.pathname)) {
        return null;
      }
    } catch {
      // Ignore malformed origin override.
    }
  }
  return parsed.href;
}

export function normalizeWikimediaThumbnailUrl(raw: unknown): string | null {
  const safe = normalizeMapSafePublicHttpsUrl(raw);
  if (!safe) return null;
  const parsed = new URL(safe);
  if (!WIKIMEDIA_THUMBNAIL_HOSTS.has(parsed.hostname.toLowerCase())) return null;
  if (parsed.pathname.length <= 1 || WIKIMEDIA_GENERIC_ASSET_PATTERN.test(parsed.pathname)) {
    return null;
  }
  return safe;
}

async function resolveSafePublicAddress(
  urlHref: string,
  options: { lookupImpl?: HostLookupFn; hasCustomFetch: boolean },
): Promise<ResolvedPublicAddress | null> {
  let parsed: URL;
  try {
    parsed = new URL(urlHref);
  } catch {
    return null;
  }
  const host = normalizeHostname(parsed);
  if (
    !host
    || host === "localhost"
    || host.startsWith(".")
    || host.includes("..")
    || PRIVATE_HOSTNAME_SUFFIX_PATTERN.test(host)
  ) {
    return null;
  }
  const ipFamily = isIP(host);
  if (host.includes(":") || ipFamily !== 0) {
    if ((ipFamily !== 4 && ipFamily !== 6) || isPrivateIPAddress(host)) return null;
    return { host, address: host, family: ipFamily };
  }
  if (!options.lookupImpl && options.hasCustomFetch) {
    // Unit tests injecting synthetic fetchImpl without lookupImpl still enforce full syntactic SSRF checks above.
    return { host, address: host, family: 4 };
  }
  const resolver: HostLookupFn = options.lookupImpl
    ?? (async (hostname) => dnsLookup(hostname, { all: true, verbatim: true }));
  try {
    const records = await resolver(host);
    if (records.length === 0) return null;
    let firstValid: { address: string; family: 4 | 6 } | null = null;
    for (const record of records) {
      const addr = record.address.trim().replace(/^\[/, "").replace(/\]$/, "");
      const family = isIP(addr);
      if ((family !== 4 && family !== 6) || isPrivateIPAddress(addr)) {
        return null;
      }
      if (!firstValid) {
        firstValid = { address: addr, family };
      }
    }
    return firstValid ? { host, ...firstValid } : null;
  } catch {
    return null;
  }
}

type SourceHtmlFetchOutcome =
  | { kind: "html"; html: string }
  | { kind: "skip"; hadUpstreamError: boolean };

function fetchPinnedSourceHtml(
  urlHref: string,
  pinned: ResolvedPublicAddress,
  timeoutMs: number,
  requestImpl: PinnedHttpsRequestFn = httpsRequest,
): Promise<SourceHtmlFetchOutcome> {
  const parsed = new URL(urlHref);
  return new Promise<SourceHtmlFetchOutcome>((resolve) => {
    let settled = false;
    let req: ClientRequest | undefined;
    let activeRes: IncomingMessage | undefined;

    const finish = (outcome: SourceHtmlFetchOutcome) => {
      if (settled) return;
      settled = true;
      clearTimeout(deadlineTimer);
      resolve(outcome);
    };

    const deadlineTimer = setTimeout(() => {
      activeRes?.destroy();
      req?.destroy();
      finish({ kind: "skip", hadUpstreamError: true });
    }, timeoutMs);

    const pinnedLookup: NonNullable<HttpsRequestOptions["lookup"]> = (
      _hostname,
      lookupOptions,
      callback,
    ) => {
      if (typeof lookupOptions === "function") {
        (lookupOptions as (err: NodeJS.ErrnoException | null, address: string, family: number) => void)(
          null,
          pinned.address,
          pinned.family,
        );
        return;
      }
      if (lookupOptions && typeof lookupOptions === "object" && lookupOptions.all) {
        (callback as (err: NodeJS.ErrnoException | null, addresses: LookupAddress[]) => void)(
          null,
          [{ address: pinned.address, family: pinned.family }],
        );
        return;
      }
      (callback as (err: NodeJS.ErrnoException | null, address: string, family: number) => void)(
        null,
        pinned.address,
        pinned.family,
      );
    };

    const hostHeader = isIP(pinned.host) === 6 ? `[${pinned.host}]` : pinned.host;
    const reqOptions: HttpsRequestOptions = {
      protocol: "https:",
      hostname: pinned.host,
      port: 443,
      path: `${parsed.pathname}${parsed.search}`,
      method: "GET",
      headers: {
        Host: hostHeader,
        Accept: "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
        "User-Agent": "SavvyBackend/1.0 (+https://savvy.app)",
      },
      ...(isIP(pinned.host) === 0 ? { servername: pinned.host } : {}),
      lookup: pinnedLookup,
      agent: false,
      timeout: timeoutMs,
    };

    try {
      req = requestImpl(reqOptions, (res) => {
        activeRes = res;
        const status = res.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          res.destroy();
          finish({ kind: "skip", hadUpstreamError: false });
          return;
        }
        if (status < 200 || status >= 300) {
          res.destroy();
          finish({ kind: "skip", hadUpstreamError: status >= 500 });
          return;
        }
        const rawCt = res.headers["content-type"];
        const contentType = (Array.isArray(rawCt) ? rawCt.join("; ") : (rawCt ?? "")).toLowerCase();
        if (contentType && !contentType.includes("html") && !contentType.includes("xhtml")) {
          res.destroy();
          finish({ kind: "skip", hadUpstreamError: false });
          return;
        }

        const chunks: Buffer[] = [];
        let total = 0;
        res.on("data", (chunk: Buffer | string) => {
          if (settled) return;
          const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk, "utf8");
          const remaining = MAP_SAFE_HTML_MAX_BYTES - total;
          if (remaining <= 0) {
            res.destroy();
            return;
          }
          const slice = buf.byteLength > remaining ? buf.subarray(0, remaining) : buf;
          chunks.push(slice);
          total += slice.byteLength;
          if (total >= MAP_SAFE_HTML_MAX_BYTES) {
            res.destroy();
            finish({ kind: "html", html: Buffer.concat(chunks, total).toString("utf8") });
          }
        });
        res.on("end", () => {
          finish({ kind: "html", html: Buffer.concat(chunks, total).toString("utf8") });
        });
        res.on("close", () => {
          if (!settled) {
            finish({ kind: "skip", hadUpstreamError: true });
          }
        });
        res.on("error", () => {
          finish({ kind: "skip", hadUpstreamError: true });
        });
      });
    } catch {
      finish({ kind: "skip", hadUpstreamError: true });
      return;
    }

    req.on("timeout", () => {
      activeRes?.destroy();
      req?.destroy();
      finish({ kind: "skip", hadUpstreamError: true });
    });
    req.on("error", () => {
      finish({ kind: "skip", hadUpstreamError: true });
    });
    req.end();
  });
}

async function readBoundedPrefixText(response: Response, maxBytes: number): Promise<string> {
  if (!response.body) {
    const raw = await response.text();
    return Buffer.byteLength(raw, "utf8") <= maxBytes
      ? raw
      : Buffer.from(raw, "utf8").subarray(0, maxBytes).toString("utf8");
  }
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (total < maxBytes) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      const remaining = maxBytes - total;
      const slice = value.byteLength > remaining ? value.subarray(0, remaining) : value;
      chunks.push(slice);
      total += slice.byteLength;
      if (value.byteLength >= remaining) break;
    }
  } finally {
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
  return Buffer.concat(chunks, total).toString("utf8");
}

async function readStrictBoundedJson(response: Response, maxBytes: number): Promise<unknown> {
  const declaredLength = Number(response.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    await response.body?.cancel().catch(() => {});
    throw new Error("Upstream JSON response exceeded size limit");
  }
  if (!response.body) {
    const text = await response.text();
    if (Buffer.byteLength(text, "utf8") > maxBytes) {
      throw new Error("Upstream JSON response exceeded size limit");
    }
    return text.trim() ? JSON.parse(text) : null;
  }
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
        throw new Error("Upstream JSON response exceeded size limit");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const text = Buffer.concat(chunks, total).toString("utf8").trim();
  return text ? JSON.parse(text) : null;
}

function decodeHtmlAttributeEntities(raw: string): string {
  return raw
    .replace(/&amp;/gi, "&")
    .replace(/&#38;/g, "&")
    .replace(/&#x26;/gi, "&")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/g, "'");
}

export function extractOpenGraphImageCandidates(html: string): string[] {
  const priorityBuckets: Record<number, string[]> = { 1: [], 2: [], 3: [] };
  const metaTagPattern = /<meta\b[^>]{1,2048}>/gi;
  const attrPattern = /\b(property|name|content)\s*=\s*(?:"([^"]{0,2048})"|'([^']{0,2048})'|([^\s"'=<>`]{1,2048}))/gi;
  let tagMatch: RegExpExecArray | null;
  while ((tagMatch = metaTagPattern.exec(html)) !== null) {
    const tag = tagMatch[0];
    let key = "";
    let content = "";
    attrPattern.lastIndex = 0;
    let attrMatch: RegExpExecArray | null;
    while ((attrMatch = attrPattern.exec(tag)) !== null) {
      const attrName = (attrMatch[1] ?? "").toLowerCase();
      const attrVal = (attrMatch[2] ?? attrMatch[3] ?? attrMatch[4] ?? "").trim();
      if (attrName === "property" || attrName === "name") {
        key = attrVal.toLowerCase();
      } else if (attrName === "content") {
        content = attrVal;
      }
    }
    if (!key || !content) continue;
    const decoded = decodeHtmlAttributeEntities(content).trim();
    if (!decoded) continue;
    if (key === "og:image:secure_url") priorityBuckets[1]!.push(decoded);
    else if (key === "og:image") priorityBuckets[2]!.push(decoded);
    else if (key === "twitter:image" || key === "twitter:image:src") priorityBuckets[3]!.push(decoded);
  }
  return [...priorityBuckets[1]!, ...priorityBuckets[2]!, ...priorityBuckets[3]!];
}

function normalizePlaceTitleForMatch(raw: string): string {
  return raw
    .normalize("NFKC")
    .toLowerCase()
    .replace(/臺/g, "台")
    .replace(/\([^)]*\)|（[^）]*）/g, " ")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

function wikimediaTitleMatchesPlace(pageTitle: string, placeName: string): boolean {
  const normPage = normalizePlaceTitleForMatch(pageTitle);
  const normPlace = normalizePlaceTitleForMatch(placeName);
  if (!normPage || !normPlace) return false;
  const compactPage = normPage.replace(/\s+/g, "");
  const compactPlace = normPlace.replace(/\s+/g, "");
  if (compactPage.length >= 2 && compactPlace.length >= 2) {
    if (compactPage.includes(compactPlace) || compactPlace.includes(compactPage)) {
      return true;
    }
  }
  const pageTokens = new Set(normPage.split(/\s+/).filter((t) => t.length >= 2));
  const placeTokens = normPlace.split(/\s+/).filter((t) => t.length >= 2);
  if (pageTokens.size > 0 && placeTokens.length > 0) {
    const overlap = placeTokens.filter((t) => pageTokens.has(t)).length;
    if (overlap / Math.min(pageTokens.size, placeTokens.length) >= 0.5) {
      return true;
    }
  }
  return false;
}

async function lookupSourceOgPhoto(
  request: PlacePhotoResolveRequest,
  publicOrigin: string,
  fetchImpl: typeof fetch,
  deadlineMs: number,
  dnsOptions: {
    lookupImpl?: HostLookupFn;
    httpsRequestImpl?: PinnedHttpsRequestFn;
    hasCustomFetch: boolean;
  },
): Promise<{ url: string | null; hadUpstreamError: boolean }> {
  if (!request.sourceUrl) return { url: null, hadUpstreamError: false };
  const safeSourceUrl = normalizeMapSafePublicHttpsUrl(request.sourceUrl, publicOrigin);
  if (!safeSourceUrl) return { url: null, hadUpstreamError: false };
  const pinnedSource = await resolveSafePublicAddress(safeSourceUrl, dnsOptions);
  if (!pinnedSource) {
    return { url: null, hadUpstreamError: false };
  }
  const remainingMs = deadlineMs - Date.now();
  if (remainingMs < 500) return { url: null, hadUpstreamError: false };
  const requestTimeoutMs = Math.min(4_000, Math.max(500, remainingMs));

  let html: string;
  if (dnsOptions.httpsRequestImpl || !dnsOptions.hasCustomFetch) {
    // Pin TCP socket directly to the pre-validated IP address with TLS SNI/cert verification
    // on pinnedSource.host so DNS rebinding cannot redirect the connection to a private IP.
    const pinnedOutcome = await fetchPinnedSourceHtml(
      safeSourceUrl,
      pinnedSource,
      requestTimeoutMs,
      dnsOptions.httpsRequestImpl ?? httpsRequest,
    );
    if (pinnedOutcome.kind !== "html") {
      return { url: null, hadUpstreamError: pinnedOutcome.hadUpstreamError };
    }
    html = pinnedOutcome.html;
  } else {
    try {
      const response = await fetchImpl(safeSourceUrl, {
        method: "GET",
        headers: {
          Accept: "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
          "User-Agent": "SavvyBackend/1.0 (+https://savvy.app)",
        },
        redirect: "manual",
        signal: AbortSignal.timeout(requestTimeoutMs),
      });
      if (response.status >= 300 && response.status < 400) {
        await response.body?.cancel().catch(() => {});
        return { url: null, hadUpstreamError: false };
      }
      if (!response.ok) {
        await response.body?.cancel().catch(() => {});
        return { url: null, hadUpstreamError: response.status >= 500 };
      }
      const contentType = (response.headers.get("content-type") ?? "").toLowerCase();
      if (contentType && !contentType.includes("html") && !contentType.includes("xhtml")) {
        await response.body?.cancel().catch(() => {});
        return { url: null, hadUpstreamError: false };
      }
      html = await readBoundedPrefixText(response, MAP_SAFE_HTML_MAX_BYTES);
    } catch {
      return { url: null, hadUpstreamError: true };
    }
  }

  const candidates = extractOpenGraphImageCandidates(html);
  for (const candidate of candidates) {
    let resolvedHref: string;
    try {
      resolvedHref = new URL(candidate, safeSourceUrl).href;
    } catch {
      continue;
    }
    const safeImage = normalizeMapSafePublicHttpsUrl(resolvedHref, publicOrigin);
    if (!safeImage) continue;
    if (!(await resolveSafePublicAddress(safeImage, dnsOptions))) continue;
    return { url: safeImage, hadUpstreamError: false };
  }
  return { url: null, hadUpstreamError: false };
}

type WikipediaCoordBound = {
  latitude: number;
  longitude: number;
  maxDistanceMeters: number;
};

async function queryWikipediaThumbnail(
  apiUrl: string,
  placeName: string,
  requireTitleMatch: boolean,
  fetchImpl: typeof fetch,
  deadlineMs: number,
  expectedCoords?: WikipediaCoordBound,
): Promise<{ url: string | null; hadUpstreamError: boolean }> {
  const remainingMs = deadlineMs - Date.now();
  if (remainingMs < 500) return { url: null, hadUpstreamError: false };
  try {
    const response = await fetchImpl(apiUrl, {
      method: "GET",
      headers: {
        Accept: "application/json",
        "User-Agent": WIKIMEDIA_USER_AGENT,
      },
      redirect: "manual",
      signal: AbortSignal.timeout(Math.min(3_500, Math.max(500, remainingMs))),
    });
    if (response.status >= 300 && response.status < 400) {
      await response.body?.cancel().catch(() => {});
      return { url: null, hadUpstreamError: false };
    }
    if (!response.ok) {
      await response.body?.cancel().catch(() => {});
      return { url: null, hadUpstreamError: response.status >= 500 || response.status === 429 };
    }
    const data = (await readStrictBoundedJson(response, MAP_SAFE_WIKIMEDIA_JSON_MAX_BYTES)) as {
      query?: {
        pages?: Record<
          string,
          {
            title?: unknown;
            missing?: unknown;
            thumbnail?: { source?: unknown };
            coordinates?: Array<{ lat?: unknown; lon?: unknown; globe?: unknown }>;
          }
        >;
      };
    } | null;
    const pages = data?.query?.pages;
    if (!pages || typeof pages !== "object") return { url: null, hadUpstreamError: false };
    for (const page of Object.values(pages)) {
      if (!page || typeof page !== "object" || page.missing !== undefined) continue;
      const thumbUrl = normalizeWikimediaThumbnailUrl(page.thumbnail?.source);
      if (!thumbUrl) continue;
      const title = typeof page.title === "string" ? page.title : "";
      if (requireTitleMatch && !wikimediaTitleMatchesPlace(title, placeName)) continue;
      if (expectedCoords) {
        const coords = Array.isArray(page.coordinates) ? page.coordinates : [];
        const earthCoord = coords.find(
          (entry) =>
            entry
            && typeof entry === "object"
            && (entry.globe === undefined || entry.globe === "earth")
            && typeof entry.lat === "number"
            && Number.isFinite(entry.lat)
            && typeof entry.lon === "number"
            && Number.isFinite(entry.lon),
        );
        if (!earthCoord) continue;
        const distance = haversineDistanceMeters(
          expectedCoords.latitude,
          expectedCoords.longitude,
          earthCoord.lat as number,
          earthCoord.lon as number,
        );
        if (distance > expectedCoords.maxDistanceMeters) continue;
      }
      return { url: thumbUrl, hadUpstreamError: false };
    }
    return { url: null, hadUpstreamError: false };
  } catch {
    return { url: null, hadUpstreamError: true };
  }
}

async function lookupWikimediaPhoto(
  request: PlacePhotoResolveRequest,
  fetchImpl: typeof fetch,
  deadlineMs: number,
): Promise<{ url: string | null; hadUpstreamError: boolean }> {
  let hadUpstreamError = false;
  const hasCoords = request.latitude !== undefined && request.longitude !== undefined;
  const wgsCoords = hasCoords
    ? (isDeclaredGcj02(request)
      ? gcj02ToWgs84(request.latitude!, request.longitude!)
      : { latitude: request.latitude!, longitude: request.longitude! })
    : undefined;

  const cleanTitle = request.name.replace(/\|/g, " ").trim();
  const baseTitle = cleanTitle.replace(/\s*(?:\([^)]*\)|（[^）]*）)\s*/g, " ").replace(/\s+/g, " ").trim();
  const titleParam = baseTitle.length >= 2 && baseTitle !== cleanTitle
    ? `${cleanTitle}|${baseTitle}`
    : cleanTitle;

  for (const lang of ["zh", "en"] as const) {
    if (wgsCoords && deadlineMs - Date.now() >= 500) {
      const geoUrl =
        `https://${lang}.wikipedia.org/w/api.php?action=query&format=json&generator=geosearch`
        + `&ggscoord=${encodeURIComponent(`${wgsCoords.latitude}|${wgsCoords.longitude}`)}`
        + `&ggsradius=500&ggslimit=8&prop=pageimages&pithumbsize=320&piprop=thumbnail`;
      const geoRes = await queryWikipediaThumbnail(geoUrl, request.name, true, fetchImpl, deadlineMs);
      if (geoRes.hadUpstreamError) hadUpstreamError = true;
      if (geoRes.url) return { url: geoRes.url, hadUpstreamError };
    }
    if (titleParam && deadlineMs - Date.now() >= 500) {
      const prop = wgsCoords ? "pageimages%7Ccoordinates&colimit=1" : "pageimages";
      const titleUrl =
        `https://${lang}.wikipedia.org/w/api.php?action=query&format=json`
        + `&titles=${encodeURIComponent(titleParam)}`
        + `&prop=${prop}&pithumbsize=320&piprop=thumbnail&redirects=1`;
      const titleRes = await queryWikipediaThumbnail(
        titleUrl,
        request.name,
        false,
        fetchImpl,
        deadlineMs,
        wgsCoords
          ? {
              latitude: wgsCoords.latitude,
              longitude: wgsCoords.longitude,
              maxDistanceMeters: WIKIMEDIA_TITLE_MAX_DISTANCE_METERS,
            }
          : undefined,
      );
      if (titleRes.hadUpstreamError) hadUpstreamError = true;
      if (titleRes.url) return { url: titleRes.url, hadUpstreamError };
    }
  }
  return { url: null, hadUpstreamError };
}

function isAllowedGoogleImageHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  return (
    host === "places.googleapis.com"
    || host === "maps.googleapis.com"
    || host === "lh3.googleusercontent.com"
    || host.endsWith(".googleusercontent.com")
    || host.endsWith(".ggpht.com")
  );
}

function haversineDistanceMeters(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2
    + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * 6_371_000 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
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

type LegacyGooglePhotoEntry = {
  photo_reference?: unknown;
  html_attributions?: unknown;
};

type ExtractedGooglePhoto = {
  ref: string;
  authorName?: string;
};

type GooglePhotoLookupStats = {
  v1Count: number;
  legacyCount: number;
  nearbyCount: number;
  minDistMeters?: number;
};

type GooglePhotoLookupOutcome = {
  photos: ExtractedGooglePhoto[];
  hadUpstreamError: boolean;
  stats: GooglePhotoLookupStats;
};

type CandidateWithLocation = {
  photos: ExtractedGooglePhoto[];
  placeId?: string;
  displayName?: string;
  latitude?: number;
  longitude?: number;
};

type CandidateNameMatch = "strong" | "weak" | "none";

const GENERIC_VENUE_TOKENS = new Set([
  "the", "and", "for", "of", "in", "at", "by", "to", "co", "inc", "ltd",
  "shop", "store", "cafe", "coffee", "bar", "restaurant", "hotel", "mall",
  "park", "station", "plaza", "center", "centre", "house", "kitchen",
  "bakery", "market", "club", "lounge", "bistro", "branch", "taipei",
  "tokyo", "shanghai", "beijing", "taiwan", "japan", "china",
]);

const GENERIC_CJK_VENUE_TERMS = [
  "咖啡", "餐廳", "餐厅", "飯店", "饭店", "酒店", "旅館", "旅馆",
  "公園", "公园", "車站", "车站", "廣場", "广场", "百貨", "百货",
  "商場", "商场", "夜市", "市場", "市场", "拉麵", "拉面", "火鍋", "火锅",
  "酒吧", "書店", "书店", "麵包", "面包", "烘焙", "小吃", "美食",
  "商店", "超商", "便利", "門市", "门市", "分店", "本店", "總店", "总店",
  "牛排", "燒肉", "烧肉", "壽司", "寿司", "料理", "食堂", "居酒屋",
  "台北", "台中", "高雄", "台南", "台灣", "台湾", "上海", "北京",
  "東京", "东京", "大阪", "京都", "日本", "中國", "中国",
] as const;

const GENERIC_CJK_VENUE_TERM_SET = new Set<string>(GENERIC_CJK_VENUE_TERMS);
const GENERIC_CJK_SPLIT_PATTERN = new RegExp(GENERIC_CJK_VENUE_TERMS.join("|"), "gu");

function normalizePlaceNameCompact(raw: string): string {
  return raw
    .normalize("NFKC")
    .replace(/臺/g, "台")
    .toLowerCase()
    .replace(/[\s\p{P}\p{S}]+/gu, "");
}

function stripParentheticalSuffix(raw: string): string {
  return raw
    .normalize("NFKC")
    .replace(/臺/g, "台")
    .replace(/\([^)]*\)/g, " ")
    .trim();
}

function extractParentheticalQualifiers(raw: string): string[] {
  const normalized = raw.normalize("NFKC").replace(/臺/g, "台");
  const out: string[] = [];
  for (const match of normalized.matchAll(/\(([^)]+)\)/g)) {
    const compact = normalizePlaceNameCompact(match[1] ?? "");
    if (compact.length > 0) out.push(compact);
  }
  return out;
}

function containsCjk(value: string): boolean {
  return /[\u3400-\u9fff\uf900-\ufaff]/u.test(value);
}

function isGenericCompactName(compact: string): boolean {
  return GENERIC_VENUE_TOKENS.has(compact) || GENERIC_CJK_VENUE_TERM_SET.has(compact);
}

function hasDistinctiveContent(compact: string, raw: string): boolean {
  if (!compact || isGenericCompactName(compact)) return false;
  if (containsCjk(compact)) {
    const residual = compact
      .replace(GENERIC_CJK_SPLIT_PATTERN, "")
      .replace(/[店館馆屋坊]+$/gu, "");
    return Array.from(residual).length >= 2;
  }
  return extractMeaningfulLatinTokens(raw).length > 0;
}

function extractMeaningfulLatinTokens(raw: string): string[] {
  return raw
    .normalize("NFKC")
    .toLowerCase()
    .split(/[^a-z0-9]+/u)
    .filter((token) => token.length >= 3 && !GENERIC_VENUE_TOKENS.has(token));
}

function extractDistinctiveCjkBigrams(compact: string): Set<string> {
  const out = new Set<string>();
  const segments = compact
    .replace(/[^\u3400-\u9fff\uf900-\ufaff]+/gu, " ")
    .replace(GENERIC_CJK_SPLIT_PATTERN, " ")
    .split(/\s+/u)
    .filter(Boolean);
  for (const seg of segments) {
    const chars = Array.from(seg);
    for (let i = 0; i < chars.length - 1; i += 1) {
      const bigram = chars[i]! + chars[i + 1]!;
      if (!GENERIC_CJK_VENUE_TERM_SET.has(bigram)) {
        out.add(bigram);
      }
    }
  }
  return out;
}

export function classifyCandidateNameMatch(
  candidateName: string | undefined,
  requestName: string,
): CandidateNameMatch {
  if (!candidateName) return "none";
  const candCompact = normalizePlaceNameCompact(candidateName);
  const reqCompact = normalizePlaceNameCompact(requestName);
  if (!candCompact || !reqCompact) return "none";
  if (candCompact === reqCompact) {
    return hasDistinctiveContent(reqCompact, requestName) ? "strong" : "none";
  }

  const candBaseRaw = stripParentheticalSuffix(candidateName);
  const reqBaseRaw = stripParentheticalSuffix(requestName);
  const candBase = normalizePlaceNameCompact(candBaseRaw);
  const reqBase = normalizePlaceNameCompact(reqBaseRaw);
  const candQualifiers = extractParentheticalQualifiers(candidateName);
  const reqQualifiers = extractParentheticalQualifiers(requestName);
  const hasConflictingBranchQualifier =
    candQualifiers.length > 0
    && reqQualifiers.length > 0
    && !candQualifiers.some((cq) => reqQualifiers.some((rq) => cq.includes(rq) || rq.includes(cq)));

  if (candBase.length >= 2 && candBase === reqBase && hasDistinctiveContent(reqBase, reqBaseRaw)) {
    return hasConflictingBranchQualifier ? "weak" : "strong";
  }

  const shorterIsCand = candBase.length <= reqBase.length;
  const shorter = shorterIsCand ? candBase : reqBase;
  const shorterRaw = shorterIsCand ? candBaseRaw : reqBaseRaw;
  const longer = shorterIsCand ? reqBase : candBase;
  const minSubLen = containsCjk(shorter) ? 2 : 3;
  if (
    shorter.length >= minSubLen
    && longer.includes(shorter)
    && hasDistinctiveContent(shorter, shorterRaw)
  ) {
    return hasConflictingBranchQualifier ? "weak" : "strong";
  }

  const reqTokens = new Set(extractMeaningfulLatinTokens(requestName));
  if (reqTokens.size > 0) {
    for (const token of extractMeaningfulLatinTokens(candidateName)) {
      if (reqTokens.has(token)) return "weak";
    }
  }

  const reqBigrams = extractDistinctiveCjkBigrams(reqBase);
  if (reqBigrams.size > 0) {
    for (const bigram of extractDistinctiveCjkBigrams(candBase)) {
      if (reqBigrams.has(bigram)) return "weak";
    }
  }

  return "none";
}

export function buildAddressQualifiedQuery(name: string, address?: string): string {
  const trimmedName = name.trim();
  const trimmedAddress = address?.trim();
  if (!trimmedAddress) return trimmedName;

  const normName = trimmedName.normalize("NFKC").toLowerCase();
  const normAddr = trimmedAddress.normalize("NFKC").toLowerCase();
  let cleanedAddress = trimmedAddress;
  if (normName && normAddr.startsWith(normName)) {
    const rest = trimmedAddress.normalize("NFKC").slice(normName.length);
    if (!rest || /^[\s,，·•\-–—/|]+/u.test(rest)) {
      cleanedAddress = rest.replace(/^[\s,，·•\-–—/|]+/u, "").trim();
    }
  }
  return cleanedAddress ? `${trimmedName} ${cleanedAddress}` : trimmedName;
}

function extractGoogleV1Photos(
  rawPhotos: unknown,
  maxPhotos = PLACE_PHOTO_MAX_GALLERY_COUNT,
): ExtractedGooglePhoto[] {
  if (!Array.isArray(rawPhotos)) return [];
  const out: ExtractedGooglePhoto[] = [];
  const seen = new Set<string>();
  for (const item of rawPhotos) {
    if (!item || typeof item !== "object" || Array.isArray(item)) continue;
    const photo = item as GooglePhotoEntry;
    if (typeof photo.name !== "string" || !GOOGLE_PHOTO_REF_PATTERN.test(photo.name)) continue;
    if (seen.has(photo.name)) continue;
    seen.add(photo.name);
    let authorName: string | undefined;
    if (Array.isArray(photo.authorAttributions)) {
      const firstAuthor = photo.authorAttributions[0];
      if (firstAuthor && typeof firstAuthor === "object" && !Array.isArray(firstAuthor)) {
        authorName = cleanBoundedText((firstAuthor as Record<string, unknown>).displayName, 120);
      }
    }
    out.push({ ref: photo.name, ...(authorName ? { authorName } : {}) });
    if (out.length >= maxPhotos) break;
  }
  return out;
}

function extractLegacyGooglePhotos(
  rawPhotos: unknown,
  maxPhotos = PLACE_PHOTO_MAX_GALLERY_COUNT,
): ExtractedGooglePhoto[] {
  if (!Array.isArray(rawPhotos)) return [];
  const out: ExtractedGooglePhoto[] = [];
  const seen = new Set<string>();
  for (const item of rawPhotos) {
    if (!item || typeof item !== "object" || Array.isArray(item)) continue;
    const photo = item as LegacyGooglePhotoEntry;
    if (typeof photo.photo_reference !== "string" || !LEGACY_GOOGLE_PHOTO_TOKEN_PATTERN.test(photo.photo_reference)) {
      continue;
    }
    const ref = `legacy:${photo.photo_reference}`;
    if (seen.has(ref)) continue;
    seen.add(ref);
    let authorName: string | undefined;
    if (Array.isArray(photo.html_attributions) && typeof photo.html_attributions[0] === "string") {
      const stripped = photo.html_attributions[0].replace(/<[^>]*>/g, "");
      authorName = cleanBoundedText(stripped, 120);
    }
    out.push({ ref, ...(authorName ? { authorName } : {}) });
    if (out.length >= maxPhotos) break;
  }
  return out;
}

function isDeclaredGcj02(request: PlacePhotoResolveRequest): boolean {
  return (
    request.coordinateSystem === "GCJ02"
    || request.coordinateSystem === "GCJ-02"
  );
}

function isDeclaredWgs84(request: PlacePhotoResolveRequest): boolean {
  return (
    request.coordinateSystem === "WGS84"
    || request.coordinateSystem === "WGS-84"
  );
}

function googleBiasCoordsFor(
  request: PlacePhotoResolveRequest,
): { latitude: number; longitude: number } | undefined {
  if (request.latitude === undefined || request.longitude === undefined) return undefined;
  if (isDeclaredGcj02(request)) {
    return gcj02ToWgs84(request.latitude, request.longitude);
  }
  return { latitude: request.latitude, longitude: request.longitude };
}

function googleRetryRadiusMeters(request: PlacePhotoResolveRequest): number {
  if (
    !isDeclaredGcj02(request)
    && !isDeclaredWgs84(request)
    && request.latitude !== undefined
    && request.longitude !== undefined
    && isInsideMainlandChinaCoords(request.latitude, request.longitude)
  ) {
    // Unlabelled Mainland China coords may be either GCJ-02 or WGS-84 (~500m apart).
    return 900;
  }
  return 500;
}

function googleCandidateDistanceMeters(
  request: PlacePhotoResolveRequest,
  candidateLat: number,
  candidateLng: number,
  candidateDatum: "google_ambiguous" | "wgs84" = "google_ambiguous",
): number {
  const reqLat = request.latitude!;
  const reqLng = request.longitude!;
  if (isDeclaredGcj02(request)) {
    const wgs = gcj02ToWgs84(reqLat, reqLng);
    const wgsDist = haversineDistanceMeters(wgs.latitude, wgs.longitude, candidateLat, candidateLng);
    if (candidateDatum === "google_ambiguous" && isInsideMainlandChinaCoords(candidateLat, candidateLng)) {
      // Google Places returns GCJ-02 for many Mainland China POIs and WGS-84 for others.
      // Compare both common datums so an exact Mainland GCJ-02 match is never rejected by the ~480m shift.
      const gcjDist = haversineDistanceMeters(reqLat, reqLng, candidateLat, candidateLng);
      return Math.min(wgsDist, gcjDist);
    }
    return wgsDist;
  }
  const rawDistance = haversineDistanceMeters(reqLat, reqLng, candidateLat, candidateLng);
  if (isInsideMainlandChinaCoords(reqLat, reqLng)) {
    const reqWgs = gcj02ToWgs84(reqLat, reqLng);
    const reqConvertedDist = haversineDistanceMeters(reqWgs.latitude, reqWgs.longitude, candidateLat, candidateLng);
    if (candidateDatum === "wgs84") {
      // Candidate is already known to be WGS-84 (e.g. AMap match normalized in pickAmapPhotos).
      // Only allow GCJ-02->WGS-84 conversion on an unlabelled request; never shift a known WGS-84 candidate.
      return isDeclaredWgs84(request) ? rawDistance : Math.min(rawDistance, reqConvertedDist);
    }
    // Inside Mainland China, either an unlabelled request or a Google Places candidate may be in GCJ-02.
    // Normalize across both datums so exact WGS-84 <-> GCJ-02 pairs match within 300m while distant branches fail.
    const candWgs = isInsideMainlandChinaCoords(candidateLat, candidateLng)
      ? gcj02ToWgs84(candidateLat, candidateLng)
      : { latitude: candidateLat, longitude: candidateLng };
    const candConvertedDist = haversineDistanceMeters(reqLat, reqLng, candWgs.latitude, candWgs.longitude);
    return isDeclaredWgs84(request)
      ? Math.min(rawDistance, candConvertedDist)
      : Math.min(rawDistance, reqConvertedDist, candConvertedDist);
  }
  return rawDistance;
}

function candidateMinDistanceMeters(
  candidates: CandidateWithLocation[],
  request: PlacePhotoResolveRequest,
): number | undefined {
  if (request.latitude === undefined || request.longitude === undefined) return undefined;
  let minDist: number | undefined;
  for (const candidate of candidates) {
    if (
      typeof candidate.latitude !== "number"
      || typeof candidate.longitude !== "number"
      || !Number.isFinite(candidate.latitude)
      || !Number.isFinite(candidate.longitude)
    ) {
      continue;
    }
    const distance = googleCandidateDistanceMeters(request, candidate.latitude, candidate.longitude);
    if (minDist === undefined || distance < minDist) {
      minDist = distance;
    }
  }
  return minDist !== undefined ? Math.round(minDist) : undefined;
}

function mergeMinDistance(current: number | undefined, next: number | undefined): number | undefined {
  if (current === undefined) return next;
  if (next === undefined) return current;
  return Math.min(current, next);
}

function selectBestCandidate(
  candidates: CandidateWithLocation[],
  request: PlacePhotoResolveRequest,
): CandidateWithLocation | null {
  const withPhotos = candidates.filter((c) => c.photos.length > 0);
  if (withPhotos.length === 0) return null;
  if (request.latitude === undefined || request.longitude === undefined) {
    return withPhotos[0]!;
  }
  const withCoords = withPhotos.filter(
    (c): c is CandidateWithLocation & { latitude: number; longitude: number } =>
      typeof c.latitude === "number"
      && typeof c.longitude === "number"
      && Number.isFinite(c.latitude)
      && Number.isFinite(c.longitude),
  );
  if (withCoords.length === 0) {
    return withPhotos[0]!;
  }
  let best: { candidate: CandidateWithLocation; tier: number; distance: number } | null = null;
  for (const candidate of withCoords) {
    const distance = googleCandidateDistanceMeters(
      request,
      candidate.latitude,
      candidate.longitude,
    );
    const nameMatch = classifyCandidateNameMatch(candidate.displayName, request.name);
    let tier: number | null = null;
    if (distance <= PLACE_PHOTO_CANDIDATE_MAX_DISTANCE_METERS) {
      tier = nameMatch === "strong" ? 1 : nameMatch === "weak" ? 2 : 3;
    } else if (
      distance <= PLACE_PHOTO_LARGE_VENUE_MAX_DISTANCE_METERS
      && nameMatch === "strong"
    ) {
      tier = 4;
    }
    if (
      tier !== null
      && (!best || tier < best.tier || (tier === best.tier && distance < best.distance))
    ) {
      best = { candidate, tier, distance };
    }
  }
  return best ? best.candidate : null;
}

function selectBestNearbyCandidate(
  candidates: CandidateWithLocation[],
  request: PlacePhotoResolveRequest,
): CandidateWithLocation | null {
  if (request.latitude === undefined || request.longitude === undefined) return null;
  const located = candidates
    .filter(
      (c): c is CandidateWithLocation & { latitude: number; longitude: number } =>
        typeof c.latitude === "number"
        && typeof c.longitude === "number"
        && Number.isFinite(c.latitude)
        && Number.isFinite(c.longitude),
    )
    .map((candidate) => ({
      candidate,
      distance: googleCandidateDistanceMeters(request, candidate.latitude, candidate.longitude),
      nameMatch: classifyCandidateNameMatch(candidate.displayName, request.name),
    }));

  // (a) Name-matched candidate within tight 60m circle.
  let bestNamed: { candidate: CandidateWithLocation; rank: number; distance: number } | null = null;
  for (const entry of located) {
    if (entry.candidate.photos.length === 0) continue;
    if (entry.distance > PLACE_PHOTO_NEARBY_RADIUS_METERS || entry.nameMatch === "none") continue;
    const rank = entry.nameMatch === "strong" ? 1 : 2;
    if (!bestNamed || rank < bestNamed.rank || (rank === bestNamed.rank && entry.distance < bestNamed.distance)) {
      bestNamed = { candidate: entry.candidate, rank, distance: entry.distance };
    }
  }
  if (bestNamed) return bestNamed.candidate;

  // (b) Cross-script rooftop match: distance <= 25m and sole POI within 35m (no competing neighbor).
  const withinCompetingRadius = located.filter(
    (entry) => entry.distance <= PLACE_PHOTO_NEARBY_COMPETING_RADIUS_METERS,
  );
  if (withinCompetingRadius.length === 1) {
    const sole = withinCompetingRadius[0]!;
    if (sole.candidate.photos.length > 0 && sole.distance <= PLACE_PHOTO_NEARBY_ROOFTOP_MAX_DISTANCE_METERS) {
      return sole.candidate;
    }
  }
  return null;
}

function selectBestCandidatePhotos(
  candidates: CandidateWithLocation[],
  request: PlacePhotoResolveRequest,
): ExtractedGooglePhoto[] {
  return selectBestCandidate(candidates, request)?.photos ?? [];
}

async function searchGoogleV1Text(
  textQuery: string,
  radiusMeters: number,
  request: PlacePhotoResolveRequest,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
  rankByDistance = false,
): Promise<{
  photos: ExtractedGooglePhoto[];
  hadUpstreamError: boolean;
  authBlocked: boolean;
  candidateCount: number;
  minDistMeters?: number;
}> {
  const body: Record<string, unknown> = {
    textQuery,
    pageSize: GOOGLE_V1_SEARCH_PAGE_SIZE,
  };
  const biasCoords = googleBiasCoordsFor(request);
  if (biasCoords) {
    body.locationBias = {
      circle: {
        center: { latitude: biasCoords.latitude, longitude: biasCoords.longitude },
        radius: radiusMeters,
      },
    };
    if (rankByDistance) {
      body.rankPreference = "DISTANCE";
    }
  }
  try {
    const searchRes = await fetchImpl("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": apiKey,
        "X-Goog-FieldMask": "places.id,places.displayName,places.location,places.photos",
        Accept: "application/json",
      },
      body: JSON.stringify(body),
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!searchRes.ok) {
      console.warn(`[place-photo] google_v1_search status=${searchRes.status}`);
      return {
        photos: [],
        hadUpstreamError: true,
        authBlocked: searchRes.status === 401 || searchRes.status === 403,
        candidateCount: 0,
      };
    }
    const bytes = await readBoundedBytes(searchRes, 256 * 1_024);
    const parsed = JSON.parse(bytes.toString("utf8")) as {
      places?: Array<{
        displayName?: { text?: unknown };
        location?: { latitude?: unknown; longitude?: unknown };
        photos?: unknown;
      }>;
    };
    const candidates: CandidateWithLocation[] = (parsed.places ?? [])
      .slice(0, GOOGLE_V1_SEARCH_PAGE_SIZE)
      .map((place) => ({
        photos: extractGoogleV1Photos(place.photos),
        displayName: typeof place.displayName?.text === "string" ? place.displayName.text : undefined,
        latitude: typeof place.location?.latitude === "number" ? place.location.latitude : undefined,
        longitude: typeof place.location?.longitude === "number" ? place.location.longitude : undefined,
      }));
    return {
      photos: selectBestCandidatePhotos(candidates, request),
      hadUpstreamError: false,
      authBlocked: false,
      candidateCount: candidates.length,
      minDistMeters: candidateMinDistanceMeters(candidates, request),
    };
  } catch {
    console.warn("[place-photo] google_v1_search error=network_or_timeout");
    return { photos: [], hadUpstreamError: true, authBlocked: false, candidateCount: 0 };
  }
}

async function searchGoogleV1Nearby(
  request: PlacePhotoResolveRequest,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
): Promise<{
  photos: ExtractedGooglePhoto[];
  hadUpstreamError: boolean;
  authBlocked: boolean;
  candidateCount: number;
  minDistMeters?: number;
}> {
  const biasCoords = googleBiasCoordsFor(request);
  if (!biasCoords) {
    return { photos: [], hadUpstreamError: false, authBlocked: false, candidateCount: 0 };
  }
  const body = {
    maxResultCount: 5,
    rankPreference: "DISTANCE",
    locationRestriction: {
      circle: {
        center: { latitude: biasCoords.latitude, longitude: biasCoords.longitude },
        radius: PLACE_PHOTO_NEARBY_RADIUS_METERS,
      },
    },
  };
  try {
    const nearbyRes = await fetchImpl("https://places.googleapis.com/v1/places:searchNearby", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": apiKey,
        "X-Goog-FieldMask": "places.id,places.displayName,places.location,places.photos",
        Accept: "application/json",
      },
      body: JSON.stringify(body),
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!nearbyRes.ok) {
      console.warn(`[place-photo] google_v1_nearby status=${nearbyRes.status}`);
      return {
        photos: [],
        hadUpstreamError: true,
        authBlocked: nearbyRes.status === 401 || nearbyRes.status === 403,
        candidateCount: 0,
      };
    }
    const bytes = await readBoundedBytes(nearbyRes, 256 * 1_024);
    const parsed = JSON.parse(bytes.toString("utf8")) as {
      places?: Array<{
        displayName?: { text?: unknown };
        location?: { latitude?: unknown; longitude?: unknown };
        photos?: unknown;
      }>;
    };
    const candidates: CandidateWithLocation[] = (parsed.places ?? []).slice(0, 5).map((place) => ({
      photos: extractGoogleV1Photos(place.photos),
      displayName: typeof place.displayName?.text === "string" ? place.displayName.text : undefined,
      latitude: typeof place.location?.latitude === "number" ? place.location.latitude : undefined,
      longitude: typeof place.location?.longitude === "number" ? place.location.longitude : undefined,
    }));
    const best = selectBestNearbyCandidate(candidates, request);
    return {
      photos: best?.photos ?? [],
      hadUpstreamError: false,
      authBlocked: false,
      candidateCount: candidates.length,
      minDistMeters: candidateMinDistanceMeters(candidates, request),
    };
  } catch {
    console.warn("[place-photo] google_v1_nearby error=network_or_timeout");
    return { photos: [], hadUpstreamError: true, authBlocked: false, candidateCount: 0 };
  }
}

async function lookupGoogleLegacyPlaceDetails(
  placeId: string,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
): Promise<{ photos: ExtractedGooglePhoto[]; hadUpstreamError: boolean; authBlocked: boolean }> {
  const detailParams = new URLSearchParams({
    place_id: placeId,
    fields: "photos",
    key: apiKey,
  });
  try {
    const legacyDetailRes = await fetchImpl(
      `https://maps.googleapis.com/maps/api/place/details/json?${detailParams.toString()}`,
      {
        method: "GET",
        headers: { Accept: "application/json" },
        redirect: "manual",
        signal: AbortSignal.timeout(timeoutMs),
      },
    );
    if (!legacyDetailRes.ok) {
      console.warn(`[place-photo] google_legacy_detail status=${legacyDetailRes.status}`);
      return {
        photos: [],
        hadUpstreamError: true,
        authBlocked: legacyDetailRes.status === 401 || legacyDetailRes.status === 403,
      };
    }
    const bytes = await readBoundedBytes(legacyDetailRes, 256 * 1_024);
    const parsed = JSON.parse(bytes.toString("utf8")) as {
      status?: unknown;
      result?: { photos?: unknown };
    };
    const apiStatus = typeof parsed.status === "string" ? parsed.status : "UNKNOWN";
    if (apiStatus === "OK") {
      return {
        photos: extractLegacyGooglePhotos(parsed.result?.photos),
        hadUpstreamError: false,
        authBlocked: false,
      };
    }
    if (apiStatus === "ZERO_RESULTS" || apiStatus === "NOT_FOUND") {
      return { photos: [], hadUpstreamError: false, authBlocked: false };
    }
    console.warn(`[place-photo] google_legacy_detail api_status=${apiStatus}`);
    return {
      photos: [],
      hadUpstreamError: true,
      authBlocked: apiStatus === "REQUEST_DENIED",
    };
  } catch {
    console.warn("[place-photo] google_legacy_detail error=network_or_timeout");
    return { photos: [], hadUpstreamError: true, authBlocked: false };
  }
}

async function searchGoogleLegacyText(
  textQuery: string,
  radiusMeters: number,
  request: PlacePhotoResolveRequest,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
): Promise<{
  photos: ExtractedGooglePhoto[];
  placeId?: string;
  hadUpstreamError: boolean;
  authBlocked: boolean;
  candidateCount: number;
  minDistMeters?: number;
}> {
  const params = new URLSearchParams({
    query: textQuery,
    key: apiKey,
  });
  const biasCoords = googleBiasCoordsFor(request);
  if (biasCoords) {
    params.set("location", `${biasCoords.latitude},${biasCoords.longitude}`);
    params.set("radius", String(radiusMeters));
  }
  try {
    const res = await fetchImpl(
      `https://maps.googleapis.com/maps/api/place/textsearch/json?${params.toString()}`,
      {
        method: "GET",
        headers: { Accept: "application/json" },
        redirect: "manual",
        signal: AbortSignal.timeout(timeoutMs),
      },
    );
    if (!res.ok) {
      console.warn(`[place-photo] google_legacy_search status=${res.status}`);
      return {
        photos: [],
        hadUpstreamError: true,
        authBlocked: res.status === 401 || res.status === 403,
        candidateCount: 0,
      };
    }
    const bytes = await readBoundedBytes(res, 256 * 1_024);
    const parsed = JSON.parse(bytes.toString("utf8")) as {
      status?: unknown;
      results?: Array<{
        place_id?: unknown;
        name?: unknown;
        geometry?: { location?: { lat?: unknown; lng?: unknown } };
        photos?: unknown;
      }>;
    };
    const apiStatus = typeof parsed.status === "string" ? parsed.status : "UNKNOWN";
    if (apiStatus === "ZERO_RESULTS") {
      return { photos: [], hadUpstreamError: false, authBlocked: false, candidateCount: 0 };
    }
    if (apiStatus !== "OK") {
      console.warn(`[place-photo] google_legacy_search api_status=${apiStatus}`);
      return {
        photos: [],
        hadUpstreamError: true,
        authBlocked: apiStatus === "REQUEST_DENIED",
        candidateCount: 0,
      };
    }
    const candidates: CandidateWithLocation[] = (parsed.results ?? [])
      .slice(0, GOOGLE_LEGACY_MAX_CANDIDATES)
      .map((item) => ({
        photos: extractLegacyGooglePhotos(item.photos),
        placeId: typeof item.place_id === "string" && GOOGLE_PLACE_ID_PATTERN.test(item.place_id)
          ? item.place_id
          : undefined,
        displayName: typeof item.name === "string" ? item.name : undefined,
        latitude: typeof item.geometry?.location?.lat === "number" ? item.geometry.location.lat : undefined,
        longitude: typeof item.geometry?.location?.lng === "number" ? item.geometry.location.lng : undefined,
      }));
    const best = selectBestCandidate(candidates, request);
    return {
      photos: best?.photos ?? [],
      ...(best?.placeId ? { placeId: best.placeId } : {}),
      hadUpstreamError: false,
      authBlocked: false,
      candidateCount: candidates.length,
      minDistMeters: candidateMinDistanceMeters(candidates, request),
    };
  } catch {
    console.warn("[place-photo] google_legacy_search error=network_or_timeout");
    return { photos: [], hadUpstreamError: true, authBlocked: false, candidateCount: 0 };
  }
}

async function lookupGooglePlacePhotos(
  request: PlacePhotoResolveRequest,
  apiKey: string,
  fetchImpl: typeof fetch,
  timeoutMs: number,
  deadlineMs: number = Date.now() + timeoutMs,
): Promise<GooglePhotoLookupOutcome> {
  let hadUpstreamError = false;
  let v1AuthBlocked = false;
  const stats: GooglePhotoLookupStats = { v1Count: 0, legacyCount: 0, nearbyCount: 0 };
  const remainingTimeoutMs = (): number => Math.max(0, Math.min(timeoutMs, deadlineMs - Date.now()));
  const hasValidGooglePlaceId = Boolean(
    request.googlePlaceId && GOOGLE_PLACE_ID_PATTERN.test(request.googlePlaceId),
  );

  // Stage 1: Google Places API (New) v1
  if (hasValidGooglePlaceId) {
    const budgetMs = remainingTimeoutMs();
    if (budgetMs < 100) {
      return { photos: [], hadUpstreamError: true, stats };
    }
    try {
      const detailRes = await fetchImpl(
        `https://places.googleapis.com/v1/places/${encodeURIComponent(request.googlePlaceId!)}`,
        {
          method: "GET",
          headers: {
            "X-Goog-Api-Key": apiKey,
            "X-Goog-FieldMask": "photos",
            Accept: "application/json",
          },
          redirect: "manual",
          signal: AbortSignal.timeout(budgetMs),
        },
      );
      if (detailRes.ok) {
        const bytes = await readBoundedBytes(detailRes, 256 * 1_024);
        const parsed = JSON.parse(bytes.toString("utf8")) as { photos?: unknown };
        const found = extractGoogleV1Photos(parsed.photos);
        if (found.length > 0) return { photos: found, hadUpstreamError: false, stats };
      } else if (detailRes.status !== 404) {
        hadUpstreamError = true;
        v1AuthBlocked = detailRes.status === 401 || detailRes.status === 403;
        console.warn(`[place-photo] google_v1_detail status=${detailRes.status}`);
      }
    } catch {
      hadUpstreamError = true;
      console.warn("[place-photo] google_v1_detail error=network_or_timeout");
    }
  }

  const queryWithAddress = buildAddressQualifiedQuery(request.name, request.address).slice(0, 240);
  const nameOnlyQuery = request.name.slice(0, 240);
  const hasCoords = request.latitude !== undefined && request.longitude !== undefined;
  const firstIsNameOnly = queryWithAddress === nameOnlyQuery;

  if (!v1AuthBlocked) {
    const firstBudgetMs = remainingTimeoutMs();
    if (firstBudgetMs < 100) {
      return { photos: [], hadUpstreamError: true, stats };
    }
    const firstV1 = await searchGoogleV1Text(
      queryWithAddress,
      1_500,
      request,
      apiKey,
      fetchImpl,
      firstBudgetMs,
      firstIsNameOnly && hasCoords,
    );
    stats.v1Count += firstV1.candidateCount;
    stats.minDistMeters = mergeMinDistance(stats.minDistMeters, firstV1.minDistMeters);
    if (firstV1.photos.length > 0) {
      return { photos: firstV1.photos, hadUpstreamError: false, stats };
    }
    if (firstV1.hadUpstreamError) hadUpstreamError = true;
    if (firstV1.authBlocked) v1AuthBlocked = true;

    if (!v1AuthBlocked && !firstV1.hadUpstreamError && hasCoords && request.address && !firstIsNameOnly) {
      const retryBudgetMs = remainingTimeoutMs();
      if (retryBudgetMs >= 100) {
        const retryV1 = await searchGoogleV1Text(
          nameOnlyQuery,
          googleRetryRadiusMeters(request),
          request,
          apiKey,
          fetchImpl,
          retryBudgetMs,
          true,
        );
        stats.v1Count += retryV1.candidateCount;
        stats.minDistMeters = mergeMinDistance(stats.minDistMeters, retryV1.minDistMeters);
        if (retryV1.photos.length > 0) {
          return { photos: retryV1.photos, hadUpstreamError: false, stats };
        }
        if (retryV1.hadUpstreamError) hadUpstreamError = true;
        if (retryV1.authBlocked) v1AuthBlocked = true;
      }
    }
  }

  // Stage 2: Legacy Google Places API fallback (handles projects where Places API (New) is disabled or returned no photos)
  let legacyAuthBlocked = false;
  if (hasValidGooglePlaceId) {
    const detailBudgetMs = remainingTimeoutMs();
    if (detailBudgetMs < 100) {
      return { photos: [], hadUpstreamError: true, stats };
    }
    const legacyDetail = await lookupGoogleLegacyPlaceDetails(
      request.googlePlaceId!,
      apiKey,
      fetchImpl,
      detailBudgetMs,
    );
    if (legacyDetail.photos.length > 0) {
      return { photos: legacyDetail.photos, hadUpstreamError: false, stats };
    }
    if (legacyDetail.hadUpstreamError) hadUpstreamError = true;
    if (legacyDetail.authBlocked) legacyAuthBlocked = true;
  }

  // Legacy textsearch/json returns at most 1 photo per result; when it matches a valid place_id,
  // hydrate up to 6 business photos via a single Details call bounded strictly inside the client deadline
  // (skipping if < 400ms remains after a 500ms reserve, and gracefully falling back to the 1 photo on error).
  const hydrateLegacyGallery = async (
    matched: { photos: ExtractedGooglePhoto[]; placeId?: string },
  ): Promise<ExtractedGooglePhoto[]> => {
    if (
      matched.photos.length < 2
      && matched.placeId
      && matched.placeId !== request.googlePlaceId
    ) {
      const remainingMs = deadlineMs - Date.now();
      const hydrationTimeoutMs = Math.min(2_500, remainingMs - 500);
      if (hydrationTimeoutMs < 400) {
        return matched.photos;
      }
      const details = await lookupGoogleLegacyPlaceDetails(
        matched.placeId,
        apiKey,
        fetchImpl,
        hydrationTimeoutMs,
      );
      if (details.photos.length > matched.photos.length) {
        return details.photos;
      }
    }
    return matched.photos;
  };

  if (!legacyAuthBlocked) {
    const firstBudgetMs = remainingTimeoutMs();
    if (firstBudgetMs < 100) {
      return { photos: [], hadUpstreamError: true, stats };
    }
    const firstLegacy = await searchGoogleLegacyText(
      queryWithAddress,
      1_500,
      request,
      apiKey,
      fetchImpl,
      firstBudgetMs,
    );
    stats.legacyCount += firstLegacy.candidateCount;
    stats.minDistMeters = mergeMinDistance(stats.minDistMeters, firstLegacy.minDistMeters);
    if (firstLegacy.photos.length > 0) {
      return { photos: await hydrateLegacyGallery(firstLegacy), hadUpstreamError: false, stats };
    }
    if (firstLegacy.hadUpstreamError) hadUpstreamError = true;
    if (firstLegacy.authBlocked) legacyAuthBlocked = true;

    if (!legacyAuthBlocked && !firstLegacy.hadUpstreamError && hasCoords && request.address && !firstIsNameOnly) {
      const retryBudgetMs = remainingTimeoutMs();
      if (retryBudgetMs >= 100) {
        const retryLegacy = await searchGoogleLegacyText(
          nameOnlyQuery,
          googleRetryRadiusMeters(request),
          request,
          apiKey,
          fetchImpl,
          retryBudgetMs,
        );
        stats.legacyCount += retryLegacy.candidateCount;
        stats.minDistMeters = mergeMinDistance(stats.minDistMeters, retryLegacy.minDistMeters);
        if (retryLegacy.photos.length > 0) {
          return { photos: await hydrateLegacyGallery(retryLegacy), hadUpstreamError: false, stats };
        }
        if (retryLegacy.hadUpstreamError) hadUpstreamError = true;
      }
    }
  }

  // Stage 3: Tight coordinate-anchored places:searchNearby fallback when text search missed
  // (recovers Apple Maps vs Google Maps script/name mismatches without guessing across neighbors).
  if (!v1AuthBlocked && hasCoords) {
    const nearbyBudgetMs = remainingTimeoutMs();
    if (nearbyBudgetMs >= 400) {
      const nearby = await searchGoogleV1Nearby(request, apiKey, fetchImpl, nearbyBudgetMs);
      stats.nearbyCount += nearby.candidateCount;
      stats.minDistMeters = mergeMinDistance(stats.minDistMeters, nearby.minDistMeters);
      if (nearby.photos.length > 0) {
        return { photos: nearby.photos, hadUpstreamError: false, stats };
      }
      if (nearby.hadUpstreamError) hadUpstreamError = true;
    }
  }

  return { photos: [], hadUpstreamError, stats };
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
    return "https://save-backend-production.up.railway.app";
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
    lookupImpl?: HostLookupFn;
    httpsRequestImpl?: PinnedHttpsRequestFn;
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
  const startedAtMs = Date.now();
  const deadlineMs = startedAtMs + timeoutMs;
  const amapDomesticKey = env.AMAP_WEB_SERVICE_KEY?.trim();
  const amapIntlKey = env.AMAP_INTERNATIONAL_WEB_SERVICE_KEY?.trim();
  const amapAuthorized = env.AMAP_USAGE_AUTHORIZED === "true";
  const googleApiKey = env.GOOGLE_PLACES_API_KEY?.trim();

  let resolved: PlacePhotoResolveResult | null = null;
  let hadUpstreamError = false;
  const isChina = shouldPreferAmap(request);
  const hasCoords = request.latitude !== undefined && request.longitude !== undefined;
  let amapCount = 0;
  let v1Count = 0;
  let legacyCount = 0;
  let nearbyCount = 0;
  let minDistMeters: number | undefined;

  if (isChina && amapAuthorized && (amapDomesticKey || amapIntlKey)) {
    const enforceExactBranchId = request.locationProvider === "amap" && Boolean(request.providerPlaceId);
    const pickAmapPhotos = (
      matches: Awaited<ReturnType<typeof resolveChinaPlace>>["matches"],
    ): string[] => {
      amapCount += matches.length;
      if (enforceExactBranchId) {
        // Never substitute another branch/business's photo when an exact AMap providerPlaceId was requested.
        const exact = matches.find((m) => m.id === request.providerPlaceId && m.photoUrls.length > 0);
        return exact ? exact.photoUrls.slice(0, PLACE_PHOTO_MAX_GALLERY_COUNT) : [];
      }
      const withPhotos = matches.filter((m) => m.photoUrls.length > 0);
      if (withPhotos.length === 0) return [];
      if (request.latitude === undefined || request.longitude === undefined) {
        return withPhotos[0]!.photoUrls.slice(0, PLACE_PHOTO_MAX_GALLERY_COUNT);
      }
      let best: { photoUrls: string[]; distance: number } | null = null;
      for (const match of withPhotos) {
        const matchWgs = match.coordinateSystem === "GCJ-02"
          ? gcj02ToWgs84(match.latitude, match.longitude)
          : { latitude: match.latitude, longitude: match.longitude };
        const distance = googleCandidateDistanceMeters(
          request,
          matchWgs.latitude,
          matchWgs.longitude,
          "wgs84",
        );
        minDistMeters = mergeMinDistance(minDistMeters, Math.round(distance));
        if (distance <= PLACE_PHOTO_CANDIDATE_MAX_DISTANCE_METERS && (!best || distance < best.distance)) {
          best = { photoUrls: match.photoUrls, distance };
        }
      }
      return best ? best.photoUrls.slice(0, PLACE_PHOTO_MAX_GALLERY_COUNT) : [];
    };

    const runAmapPass = async (queryText: string, allowAroundFallback: boolean): Promise<string[]> => {
      const remainingFirstMs = deadlineMs - Date.now();
      if (remainingFirstMs < 500) return [];
      const chinaReq = normalizeChinaPlaceResolveRequest({
        query: queryText,
        provider: "china",
        ...(request.latitude !== undefined && request.longitude !== undefined
          ? { near: { latitude: request.latitude, longitude: request.longitude } }
          : {}),
      });
      const nearCoordinateSystem = isDeclaredGcj02(request) ? "GCJ-02" : "WGS84";
      const firstPass = await resolveChinaPlace(chinaReq, {
        usageAuthorized: true,
        internationalApiKey: amapIntlKey,
        domesticApiKey: amapDomesticKey,
        fetcher: fetchImpl,
        timeoutMs: Math.min(timeoutMs, Math.max(500, remainingFirstMs)),
        allowAroundFallback,
        nearCoordinateSystem,
      });
      if (firstPass.hadUpstreamError) {
        hadUpstreamError = true;
        console.warn("[place-photo] amap_lookup error=upstream_failed");
      }
      let photoUrls = pickAmapPhotos(firstPass.matches);

      // If international AMap returned matches with empty photoUrls, resolveChinaPlace
      // stops before querying domestic AMap (v5 show_fields=photos). Retry domestic directly.
      const remainingDomesticMs = deadlineMs - Date.now();
      if (
        photoUrls.length === 0
        && remainingDomesticMs >= 500
        && amapIntlKey
        && amapDomesticKey
        && firstPass.matches.length > 0
        && firstPass.matches[0]?.coordinateSystem === "WGS84"
      ) {
        const domesticPass = await resolveChinaPlace(chinaReq, {
          usageAuthorized: true,
          domesticApiKey: amapDomesticKey,
          fetcher: fetchImpl,
          timeoutMs: Math.min(timeoutMs, Math.max(500, remainingDomesticMs)),
          allowAroundFallback,
          nearCoordinateSystem,
        });
        if (domesticPass.hadUpstreamError) {
          hadUpstreamError = true;
          console.warn("[place-photo] amap_lookup error=upstream_failed");
        }
        photoUrls = pickAmapPhotos(domesticPass.matches);
      }
      return photoUrls;
    };

    try {
      const clampQuery = (value: string, maxUtf16Units: number): string => {
        if (value.length <= maxUtf16Units) return value;
        let end = maxUtf16Units;
        const lastCode = value.charCodeAt(end - 1);
        if (lastCode >= 0xd800 && lastCode <= 0xdbff) {
          end -= 1;
        }
        return value.slice(0, end).trim();
      };
      const queryWithAddress = clampQuery(buildAddressQualifiedQuery(request.name, request.address), 80);
      const nameOnlyQuery = clampQuery(request.name, 80);
      const willRetryNameOnly = hasCoords && Boolean(request.address) && nameOnlyQuery !== queryWithAddress;
      let photoUrls = await runAmapPass(queryWithAddress, !willRetryNameOnly);
      if (photoUrls.length === 0 && willRetryNameOnly) {
        photoUrls = await runAmapPass(nameOnlyQuery, true);
      }

      if (photoUrls.length > 0) {
        resolved = {
          provider: "amap",
          url: photoUrls[0]!,
          photoUrls,
          photos: photoUrls.map((url) => ({ url })),
          requiresGoogleAttribution: false,
          attribution: "AMap",
        };
      }
    } catch {
      hadUpstreamError = true;
      console.warn("[place-photo] amap_lookup error=upstream_failed");
      // Fall through to Google Places if available.
    }
  }

  const mapSafeOnly = request.mapSafeOnly === true;

  if (!resolved && mapSafeOnly) {
    // STRICT Google G6 INVARIANT: mapSafeOnly MUST NEVER call Google Places or return any Google/proxy photo URL.
    const dnsOptions = {
      lookupImpl: options.lookupImpl,
      httpsRequestImpl: options.httpsRequestImpl,
      hasCustomFetch: options.fetchImpl !== undefined,
    };

    const ogOutcome = await lookupSourceOgPhoto(
      request,
      origin,
      fetchImpl,
      deadlineMs,
      dnsOptions,
    );
    if (ogOutcome.hadUpstreamError) hadUpstreamError = true;
    if (ogOutcome.url) {
      resolved = {
        provider: "source_og",
        url: ogOutcome.url,
        photoUrls: [ogOutcome.url],
        photos: [{ url: ogOutcome.url }],
        requiresGoogleAttribution: false,
        attribution: "Source Preview",
      };
    }

    if (!resolved) {
      const wikiOutcome = await lookupWikimediaPhoto(request, fetchImpl, deadlineMs);
      if (wikiOutcome.hadUpstreamError) hadUpstreamError = true;
      if (wikiOutcome.url) {
        resolved = {
          provider: "wikimedia",
          url: wikiOutcome.url,
          photoUrls: [wikiOutcome.url],
          photos: [{ url: wikiOutcome.url }],
          requiresGoogleAttribution: false,
          attribution: "Wikimedia Commons",
        };
      }
    }
  } else if (!resolved && googleApiKey) {
    const googleOutcome = await lookupGooglePlacePhotos(
      request,
      googleApiKey,
      fetchImpl,
      timeoutMs,
      deadlineMs,
    );
    v1Count = googleOutcome.stats.v1Count;
    legacyCount = googleOutcome.stats.legacyCount;
    nearbyCount = googleOutcome.stats.nearbyCount;
    minDistMeters = mergeMinDistance(minDistMeters, googleOutcome.stats.minDistMeters);
    if (googleOutcome.hadUpstreamError) {
      hadUpstreamError = true;
    }
    if (googleOutcome.photos.length > 0) {
      const photos: PlacePhotoItem[] = googleOutcome.photos
        .slice(0, PLACE_PHOTO_MAX_GALLERY_COUNT)
        .map((photo) => ({
          url: `${origin}/v0/places/photo?ref=${encodeURIComponent(photo.ref)}&maxWidth=${PLACE_PHOTO_DEFAULT_MAX_WIDTH}`,
          ...(photo.authorName ? { authorName: photo.authorName } : {}),
        }));
      const photoUrls = photos.map((photo) => photo.url);
      resolved = {
        provider: "google_places",
        url: photoUrls[0]!,
        photoUrls,
        photos,
        requiresGoogleAttribution: true,
        attribution: "Google Maps",
        ...(photos[0]?.authorName ? { authorName: photos[0].authorName } : {}),
      };
    }
  }

  // Defense-in-depth G6 enforcement: never allow any Google/proxy URL out of mapSafeOnly mode.
  if (resolved && mapSafeOnly) {
    const safeUrls = resolved.photoUrls
      .map((u) => normalizeMapSafePublicHttpsUrl(u, origin))
      .filter((u): u is string => u !== null);
    if (resolved.requiresGoogleAttribution || safeUrls.length === 0) {
      resolved = null;
    } else if (safeUrls.length !== resolved.photoUrls.length) {
      resolved = {
        ...resolved,
        url: safeUrls[0]!,
        photoUrls: safeUrls,
        photos: safeUrls.map((url) => ({ url })),
      };
    }
  }

  if (!resolved && !mapSafeOnly && !googleApiKey && !(amapAuthorized && (amapDomesticKey || amapIntlKey))) {
    return { statusCode: 503, body: { error: "Place photo resolution is not configured" } };
  }

  if (resolved) {
    options.cache?.set(key, resolved);
    return { statusCode: 200, body: resolved };
  }

  // Only negative-cache confirmed no_photo responses; never cache upstream errors (403/5xx/timeout).
  if (!hadUpstreamError) {
    options.cache?.set(key, null);
  }
  console.info(
    `[place-photo] resolve_404 mapSafeOnly=${mapSafeOnly} hasGooglePlaceId=${Boolean(request.googlePlaceId)}`
    + ` hasCoords=${hasCoords} isChina=${isChina} amapCount=${amapCount} v1Count=${v1Count}`
    + ` legacyCount=${legacyCount} nearbyCount=${nearbyCount} minDistMeters=${minDistMeters ?? "none"}`
    + ` hadUpstreamError=${hadUpstreamError} elapsedMs=${Date.now() - startedAtMs}`,
  );
  return { statusCode: 404, body: { error: "No photo found for place" } };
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

  const legacyToken = extractLegacyGooglePhotoToken(ref);
  let currentUrl = legacyToken
    ? `https://maps.googleapis.com/maps/api/place/photo?maxwidth=${maxWidth}&photo_reference=${encodeURIComponent(legacyToken)}&key=${encodeURIComponent(apiKey)}`
    : `https://places.googleapis.com/v1/${ref}/media?maxWidthPx=${maxWidth}`;
  let sendApiKeyHeader = !legacyToken;

  for (let hop = 0; hop < 3; hop += 1) {
    let upstream: Response;
    try {
      const headers: Record<string, string> = {
        Accept: "image/jpeg,image/png,image/webp,image/avif,image/*",
      };
      if (sendApiKeyHeader) headers["X-Goog-Api-Key"] = apiKey;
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
      await upstream.body?.cancel().catch(() => {});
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
      const nextHost = nextUrl.hostname.toLowerCase();
      // Never forward Google API keys (header or query param) to redirected googleusercontent/ggpht CDN hosts.
      if (nextHost !== "places.googleapis.com" && nextHost !== "maps.googleapis.com") {
        for (const paramKey of [...nextUrl.searchParams.keys()]) {
          if (paramKey.toLowerCase() === "key") nextUrl.searchParams.delete(paramKey);
        }
      }
      currentUrl = nextUrl.href;
      sendApiKeyHeader = nextHost === "places.googleapis.com";
      continue;
    }

    if (upstream.status === 404) {
      await upstream.body?.cancel().catch(() => {});
      return { statusCode: 404, body: { error: "Photo not found" } };
    }
    if (!upstream.ok) {
      await upstream.body?.cancel().catch(() => {});
      return { statusCode: 502, body: { error: "Upstream photo unavailable" } };
    }

    const rawContentType = (upstream.headers.get("content-type") ?? "").split(";")[0]?.trim().toLowerCase() ?? "";
    if (!ALLOWED_IMAGE_MIME_TYPES.has(rawContentType)) {
      await upstream.body?.cancel().catch(() => {});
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

export type MediaProxyUrlValidationResult =
  | { ok: true; href: string; host: string }
  | { ok: false; statusCode: 400 | 403; error: string };

export function validateMediaProxyTargetUrl(
  raw: unknown,
  publicOrigin?: string,
): MediaProxyUrlValidationResult {
  if (typeof raw !== "string") {
    return { ok: false, statusCode: 400, error: "Missing media url" };
  }
  if (/[\u0000-\u001f\u007f]/u.test(raw)) {
    return { ok: false, statusCode: 400, error: "Invalid media url" };
  }
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 2_048) {
    return { ok: false, statusCode: 400, error: "Invalid media url" };
  }
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return { ok: false, statusCode: 400, error: "Invalid media url" };
  }
  if (parsed.protocol !== "https:") {
    return { ok: false, statusCode: 400, error: "Media url must use https" };
  }
  if (parsed.username || parsed.password) {
    return { ok: false, statusCode: 400, error: "Media url must not contain credentials" };
  }
  if (parsed.port) {
    return { ok: false, statusCode: 400, error: "Media url must use default HTTPS port 443" };
  }
  const host = normalizeHostname(parsed);
  if (
    !host
    || host === "localhost"
    || host.startsWith(".")
    || host.includes("..")
    || host.includes(":")
    || isIP(host) !== 0
    || !host.includes(".")
    || PRIVATE_HOSTNAME_SUFFIX_PATTERN.test(host)
    || !isSafePublicHTTPURLByHostname(parsed)
  ) {
    return { ok: false, statusCode: 403, error: "Media host not allowed" };
  }
  if (containsPlacesPhotoProxyPath(parsed.pathname)) {
    return { ok: false, statusCode: 403, error: "Proxy loop target not allowed" };
  }
  if (publicOrigin) {
    try {
      const originUrl = new URL(publicOrigin);
      if (normalizeHostname(originUrl) === host && parsed.pathname.toLowerCase().startsWith("/v0/places/")) {
        return { ok: false, statusCode: 403, error: "Proxy loop target not allowed" };
      }
    } catch {
      // Ignore malformed origin override.
    }
  }
  return { ok: true, href: parsed.href, host };
}

type MediaHopOutcome =
  | { kind: "image"; contentType: string; bytes: Buffer }
  | { kind: "redirect"; location: string | null }
  | { kind: "error"; statusCode: 404 | 413 | 415 | 502; error: string };

function normalizeAllowedMediaImageMime(rawHeader: string | string[] | null | undefined): string | null {
  const joined = Array.isArray(rawHeader) ? rawHeader[0] : rawHeader;
  const mime = (joined ?? "").split(";")[0]?.trim().toLowerCase() ?? "";
  return ALLOWED_MEDIA_IMAGE_MIME_TYPES.has(mime) ? mime : null;
}

function fetchPinnedMediaHop(
  urlHref: string,
  pinned: ResolvedPublicAddress,
  timeoutMs: number,
  maxBytes: number,
  requestImpl: PinnedHttpsRequestFn = httpsRequest,
): Promise<MediaHopOutcome> {
  const parsed = new URL(urlHref);
  return new Promise<MediaHopOutcome>((resolve) => {
    let settled = false;
    let req: ClientRequest | undefined;
    let activeRes: IncomingMessage | undefined;

    const finish = (outcome: MediaHopOutcome) => {
      if (settled) return;
      settled = true;
      clearTimeout(deadlineTimer);
      resolve(outcome);
    };

    const deadlineTimer = setTimeout(() => {
      activeRes?.destroy();
      req?.destroy();
      finish({ kind: "error", statusCode: 502, error: "Upstream media timed out" });
    }, timeoutMs);

    const pinnedLookup: NonNullable<HttpsRequestOptions["lookup"]> = (
      _hostname,
      lookupOptions,
      callback,
    ) => {
      if (typeof lookupOptions === "function") {
        (lookupOptions as (err: NodeJS.ErrnoException | null, address: string, family: number) => void)(
          null,
          pinned.address,
          pinned.family,
        );
        return;
      }
      if (lookupOptions && typeof lookupOptions === "object" && lookupOptions.all) {
        (callback as (err: NodeJS.ErrnoException | null, addresses: LookupAddress[]) => void)(
          null,
          [{ address: pinned.address, family: pinned.family }],
        );
        return;
      }
      (callback as (err: NodeJS.ErrnoException | null, address: string, family: number) => void)(
        null,
        pinned.address,
        pinned.family,
      );
    };

    const reqOptions: HttpsRequestOptions = {
      protocol: "https:",
      hostname: pinned.host,
      port: 443,
      path: `${parsed.pathname}${parsed.search}`,
      method: "GET",
      headers: {
        Host: pinned.host,
        Accept: MEDIA_PROXY_ACCEPT_HEADER,
        "User-Agent": WIKIMEDIA_USER_AGENT,
      },
      servername: pinned.host,
      lookup: pinnedLookup,
      agent: false,
      timeout: timeoutMs,
    };

    try {
      req = requestImpl(reqOptions, (res) => {
        activeRes = res;
        const status = res.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          const rawLocation = res.headers.location;
          const location = Array.isArray(rawLocation) ? (rawLocation[0] ?? null) : (rawLocation ?? null);
          res.destroy();
          finish({ kind: "redirect", location });
          return;
        }
        if (status === 404) {
          res.destroy();
          finish({ kind: "error", statusCode: 404, error: "Media not found" });
          return;
        }
        if (status < 200 || status >= 300) {
          res.destroy();
          finish({ kind: "error", statusCode: 502, error: "Upstream media unavailable" });
          return;
        }

        const contentType = normalizeAllowedMediaImageMime(res.headers["content-type"]);
        if (!contentType) {
          res.destroy();
          finish({ kind: "error", statusCode: 415, error: "Upstream response is not a supported image type" });
          return;
        }

        const rawLength = Array.isArray(res.headers["content-length"])
          ? res.headers["content-length"][0]
          : res.headers["content-length"];
        const declaredLength = Number(rawLength ?? 0);
        if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
          res.destroy();
          finish({ kind: "error", statusCode: 413, error: "Upstream media exceeded size limit" });
          return;
        }

        const chunks: Buffer[] = [];
        let total = 0;
        res.on("data", (chunk: Buffer | string) => {
          if (settled) return;
          const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk, "utf8");
          total += buf.byteLength;
          if (total > maxBytes) {
            res.destroy();
            finish({ kind: "error", statusCode: 413, error: "Upstream media exceeded size limit" });
            return;
          }
          chunks.push(buf);
        });
        res.on("end", () => {
          if (total === 0) {
            finish({ kind: "error", statusCode: 502, error: "Upstream media was empty" });
            return;
          }
          finish({ kind: "image", contentType, bytes: Buffer.concat(chunks, total) });
        });
        res.on("close", () => {
          if (!settled) {
            finish({ kind: "error", statusCode: 502, error: "Upstream media stream interrupted" });
          }
        });
        res.on("error", () => {
          finish({ kind: "error", statusCode: 502, error: "Upstream media fetch failed" });
        });
      });
    } catch {
      finish({ kind: "error", statusCode: 502, error: "Upstream media fetch failed" });
      return;
    }

    req.on("timeout", () => {
      activeRes?.destroy();
      req?.destroy();
      finish({ kind: "error", statusCode: 502, error: "Upstream media timed out" });
    });
    req.on("error", () => {
      finish({ kind: "error", statusCode: 502, error: "Upstream media fetch failed" });
    });
    req.end();
  });
}

async function fetchMockMediaHop(
  urlHref: string,
  timeoutMs: number,
  maxBytes: number,
  fetchImpl: typeof fetch,
): Promise<MediaHopOutcome> {
  let upstream: Response;
  try {
    upstream = await fetchImpl(urlHref, {
      method: "GET",
      headers: {
        Accept: MEDIA_PROXY_ACCEPT_HEADER,
        "User-Agent": WIKIMEDIA_USER_AGENT,
      },
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch {
    return { kind: "error", statusCode: 502, error: "Upstream media fetch failed" };
  }

  if (upstream.status >= 300 && upstream.status < 400) {
    const location = upstream.headers.get("location");
    await upstream.body?.cancel().catch(() => {});
    return { kind: "redirect", location };
  }
  if (upstream.status === 404) {
    await upstream.body?.cancel().catch(() => {});
    return { kind: "error", statusCode: 404, error: "Media not found" };
  }
  if (!upstream.ok) {
    await upstream.body?.cancel().catch(() => {});
    return { kind: "error", statusCode: 502, error: "Upstream media unavailable" };
  }

  const contentType = normalizeAllowedMediaImageMime(upstream.headers.get("content-type"));
  if (!contentType) {
    await upstream.body?.cancel().catch(() => {});
    return { kind: "error", statusCode: 415, error: "Upstream response is not a supported image type" };
  }

  const declaredLength = Number(upstream.headers.get("content-length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    await upstream.body?.cancel().catch(() => {});
    return { kind: "error", statusCode: 413, error: "Upstream media exceeded size limit" };
  }

  if (!upstream.body) {
    return { kind: "error", statusCode: 502, error: "Upstream media was empty" };
  }
  const reader = upstream.body.getReader();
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
        return { kind: "error", statusCode: 413, error: "Upstream media exceeded size limit" };
      }
      chunks.push(value);
    }
  } catch {
    return { kind: "error", statusCode: 502, error: "Upstream media fetch failed" };
  } finally {
    reader.releaseLock();
  }
  if (total === 0) {
    return { kind: "error", statusCode: 502, error: "Upstream media was empty" };
  }
  return { kind: "image", contentType, bytes: Buffer.concat(chunks, total) };
}

export type ProxyPlaceMediaResult =
  | { statusCode: 200; contentType: string; bytes: Buffer }
  | { statusCode: 400 | 403 | 404 | 413 | 415 | 502; body: { error: string } }
  | { statusCode: 429; body: { error: string; retry_after_seconds: number }; retryAfterSeconds: number };

export async function executePlaceMediaProxy(
  requestUrl: URL,
  options: {
    publicOrigin?: string;
    fetchImpl?: typeof fetch;
    lookupImpl?: HostLookupFn;
    httpsRequestImpl?: PinnedHttpsRequestFn;
    timeoutMs?: number;
    maxBytes?: number;
    consumeQuota?: () => RelatedPlaceSourcesQuotaResult;
  } = {},
): Promise<ProxyPlaceMediaResult> {
  const initialTarget = validateMediaProxyTargetUrl(
    requestUrl.searchParams.get("url"),
    options.publicOrigin,
  );
  if (!initialTarget.ok) {
    return { statusCode: initialTarget.statusCode, body: { error: initialTarget.error } };
  }

  if (options.consumeQuota) {
    const quota = options.consumeQuota();
    if (!quota.allowed) {
      return {
        statusCode: 429,
        retryAfterSeconds: quota.retryAfterSeconds,
        body: {
          error: "Too many media proxy requests; please try again shortly",
          retry_after_seconds: quota.retryAfterSeconds,
        },
      };
    }
  }

  const timeoutMs = options.timeoutMs ?? PLACE_MEDIA_PROXY_TIMEOUT_MS;
  const maxBytes = options.maxBytes ?? PLACE_MEDIA_PROXY_MAX_BYTES;
  const deadlineMs = Date.now() + timeoutMs;
  const dnsOptions = {
    lookupImpl: options.lookupImpl,
    hasCustomFetch: options.fetchImpl !== undefined && options.httpsRequestImpl === undefined,
  };

  let currentHref = initialTarget.href;

  for (let hop = 0; hop <= PLACE_MEDIA_PROXY_MAX_REDIRECTS; hop += 1) {
    const pinned = await resolveSafePublicAddress(currentHref, dnsOptions);
    if (!pinned || isIP(pinned.host) !== 0) {
      return { statusCode: 403, body: { error: "Media destination resolves to a disallowed IP address" } };
    }
    const remainingMs = deadlineMs - Date.now();
    if (remainingMs < 200) {
      return { statusCode: 502, body: { error: "Upstream media timed out" } };
    }

    const outcome = options.httpsRequestImpl || !options.fetchImpl
      ? await fetchPinnedMediaHop(
          currentHref,
          pinned,
          remainingMs,
          maxBytes,
          options.httpsRequestImpl ?? httpsRequest,
        )
      : await fetchMockMediaHop(currentHref, remainingMs, maxBytes, options.fetchImpl);

    if (outcome.kind === "image") {
      return { statusCode: 200, contentType: outcome.contentType, bytes: outcome.bytes };
    }
    if (outcome.kind === "error") {
      return { statusCode: outcome.statusCode, body: { error: outcome.error } };
    }

    if (hop === PLACE_MEDIA_PROXY_MAX_REDIRECTS) {
      return { statusCode: 502, body: { error: "Too many media redirects" } };
    }
    if (!outcome.location) {
      return { statusCode: 502, body: { error: "Media redirect missing location" } };
    }
    let nextUrl: URL;
    try {
      nextUrl = new URL(outcome.location, currentHref);
    } catch {
      return { statusCode: 502, body: { error: "Media redirect invalid" } };
    }
    const validatedNext = validateMediaProxyTargetUrl(nextUrl.href, options.publicOrigin);
    if (!validatedNext.ok) {
      return { statusCode: 403, body: { error: validatedNext.error } };
    }
    currentHref = validatedNext.href;
  }

  return { statusCode: 502, body: { error: "Too many media redirects" } };
}
