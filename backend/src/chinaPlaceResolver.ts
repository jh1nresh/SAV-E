import { AnalysisControlError, trackAnalysisOperation } from "./analysisUsage.js";
import { gcj02ToWgs84, wgs84ToGcj02 } from "./publicDiscovery.js";
export type ChinaPlaceCoordinateSystem = "WGS84" | "GCJ-02";

export interface ChinaPlaceNearCoordinate {
  latitude: number;
  longitude: number;
}

export interface ChinaPlaceResolveRequest {
  query: string;
  provider: "china";
  near?: ChinaPlaceNearCoordinate;
}

export interface ChinaPlaceMatch {
  provider: "amap";
  id: string;
  name: string;
  address: string;
  pname: string | null;
  cityname: string | null;
  latitude: number;
  longitude: number;
  rating: null;
  reviewCount: null;
  priceLevel: null;
  types: string[];
  coordinateSystem: ChinaPlaceCoordinateSystem;
  mapURL: string;
  photoUrls: string[];
}

export interface ChinaPlaceResolverConfig {
  usageAuthorized?: boolean;
  internationalApiKey?: string;
  domesticApiKey?: string;
  fetcher?: typeof fetch;
  timeoutMs?: number;
  maxResponseBytes?: number;
  allowAroundFallback?: boolean;
  nearCoordinateSystem?: ChinaPlaceCoordinateSystem;
}

export class ChinaPlaceResolverInputError extends Error {}
export class ChinaPlaceResolverConfigurationError extends Error {}

// Food (050000), Shopping (060000), Sports/Leisure/Bars/Parks (080000), Hotels (100000),
// Attractions/Disneyland (110000), Landmarks/Compounds (120000), Culture/Museums (140000),
// Transport/Stations (150000).
export const defaultChinaPlaceTypes = "050000|060000|080000|100000|110000|120000|140000|150000";

const internationalEndpoint = "https://sg-restapi.opnavi.com/v3/place/text";
const domesticEndpoint = "https://restapi.amap.com/v5/place/text";
const domesticAroundEndpoint = "https://restapi.amap.com/v5/place/around";
const domesticAroundRadiusMeters = 1_500;
const defaultTimeoutMs = 6_000;
const maximumTimeoutMs = 10_000;
const defaultMaxResponseBytes = 128 * 1024;
const maximumResponseBytes = 256 * 1024;

type AmapPOI = {
  id?: unknown;
  name?: unknown;
  address?: unknown;
  pname?: unknown;
  cityname?: unknown;
  adname?: unknown;
  location?: unknown;
  type?: unknown;
  photos?: unknown;
};

type AmapResponse = {
  status?: unknown;
  info?: unknown;
  infocode?: unknown;
  pois?: unknown;
};

export function normalizeChinaPlaceResolveRequest(raw: unknown): ChinaPlaceResolveRequest {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new ChinaPlaceResolverInputError("Place resolver body must be an object");
  }
  const body = raw as Record<string, unknown>;
  const query = boundedString(body.query, 80);
  if (!query) throw new ChinaPlaceResolverInputError("query is required");
  if (body.provider !== undefined && body.provider !== "china") {
    throw new ChinaPlaceResolverInputError("provider must equal china");
  }
  const near = normalizeNearCoordinate(body.near);
  return near ? { query, provider: "china", near } : { query, provider: "china" };
}

function normalizeNearCoordinate(raw: unknown): ChinaPlaceNearCoordinate | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw !== "object" || Array.isArray(raw)) {
    throw new ChinaPlaceResolverInputError("near must be an object with latitude and longitude");
  }
  const record = raw as Record<string, unknown>;
  const latitude = typeof record.latitude === "number" ? record.latitude : Number.NaN;
  const longitude = typeof record.longitude === "number" ? record.longitude : Number.NaN;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) {
    throw new ChinaPlaceResolverInputError("near coordinates must be finite numbers");
  }
  if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
    throw new ChinaPlaceResolverInputError("near coordinates are out of range");
  }
  if (latitude === 0 && longitude === 0) {
    throw new ChinaPlaceResolverInputError("near coordinates cannot be 0,0");
  }
  return { latitude, longitude };
}

export interface ChinaPlaceResolveResult {
  matches: ChinaPlaceMatch[];
  hadUpstreamError?: boolean;
}

export async function resolveChinaPlace(
  request: ChinaPlaceResolveRequest,
  config: ChinaPlaceResolverConfig,
): Promise<ChinaPlaceResolveResult> {
  if (config.usageAuthorized !== true) {
    throw new ChinaPlaceResolverConfigurationError("Amap place resolver is not authorized");
  }
  const internationalApiKey = config.internationalApiKey?.trim();
  const domesticApiKey = config.domesticApiKey?.trim();
  if (!internationalApiKey && !domesticApiKey) {
    throw new ChinaPlaceResolverConfigurationError("Amap place resolver is not configured");
  }

  let internationalFailed = false;
  if (internationalApiKey) {
    const intl = await requestAmapMatches(
      request,
      internationalApiKey,
      internationalEndpoint,
      "WGS84",
      config,
    );
    if (intl.matches.length > 0) return { matches: intl.matches };
    internationalFailed = intl.hadUpstreamError;
  }

  if (domesticApiKey) {
    const domestic = await requestAmapMatches(
      request,
      domesticApiKey,
      domesticEndpoint,
      "GCJ-02",
      config,
    );
    if (domestic.matches.length > 0) return { matches: domestic.matches };

    let hadUpstreamError = domestic.hadUpstreamError;
    if (!domestic.hadUpstreamError && request.near && config.allowAroundFallback !== false) {
      const around = await requestAmapMatches(
        request,
        domesticApiKey,
        domesticAroundEndpoint,
        "GCJ-02",
        config,
      );
      if (around.matches.length > 0) return { matches: around.matches };
      if (around.hadUpstreamError) hadUpstreamError = true;
    }

    return hadUpstreamError ? { matches: [], hadUpstreamError: true } : { matches: [] };
  }

  return internationalFailed ? { matches: [], hadUpstreamError: true } : { matches: [] };
}

function sanitizeSafeLogCode(value: unknown): string {
  if (typeof value !== "string") return "unknown";
  const cleaned = value.trim().replace(/[^A-Za-z0-9_-]/g, "").slice(0, 40);
  return cleaned || "unknown";
}

function alignNearCoordinate(
  near: ChinaPlaceNearCoordinate,
  sourceDatum: ChinaPlaceCoordinateSystem,
  targetDatum: ChinaPlaceCoordinateSystem,
): { near: ChinaPlaceNearCoordinate; converted: boolean } {
  if (sourceDatum === targetDatum) {
    return { near, converted: false };
  }
  const shifted = targetDatum === "GCJ-02"
    ? wgs84ToGcj02(near.latitude, near.longitude)
    : gcj02ToWgs84(near.latitude, near.longitude);
  return {
    near: {
      latitude: Number(shifted.latitude.toFixed(6)),
      longitude: Number(shifted.longitude.toFixed(6)),
    },
    converted: true,
  };
}

async function requestAmapMatches(
  request: ChinaPlaceResolveRequest,
  apiKey: string,
  endpoint: string,
  coordinateSystem: ChinaPlaceCoordinateSystem,
  config: ChinaPlaceResolverConfig,
): Promise<{ matches: ChinaPlaceMatch[]; hadUpstreamError: boolean }> {
  const isAround = endpoint === domesticAroundEndpoint;
  const endpointTag = isAround ? "domestic_around" : (coordinateSystem === "WGS84" ? "intl_text" : "domestic_text");
  const sourceDatum: ChinaPlaceCoordinateSystem = config.nearCoordinateSystem ?? "WGS84";
  const alignedNear = request.near
    ? alignNearCoordinate(request.near, sourceDatum, coordinateSystem).near
    : undefined;
  const url = new URL(endpoint);
  url.searchParams.set("key", apiKey);
  url.searchParams.set("keywords", request.query);
  url.searchParams.set("types", defaultChinaPlaceTypes);
  if (alignedNear) {
    url.searchParams.set("location", `${alignedNear.longitude},${alignedNear.latitude}`);
    if (isAround) {
      url.searchParams.set("radius", String(domesticAroundRadiusMeters));
    } else {
      const regionHint = inferMainlandCityHint(alignedNear);
      if (regionHint) {
        if (coordinateSystem === "WGS84") {
          url.searchParams.set("city", regionHint);
          url.searchParams.set("citylimit", "false");
        } else {
          url.searchParams.set("region", regionHint);
          url.searchParams.set("city_limit", "false");
        }
      }
    }
  }
  if (coordinateSystem === "WGS84") {
    url.searchParams.set("offset", "10");
    url.searchParams.set("page", "1");
    url.searchParams.set("extensions", "all");
  } else {
    url.searchParams.set("page_size", "10");
    url.searchParams.set("page_num", "1");
    url.searchParams.set("show_fields", "photos");
  }

  const timeoutMs = boundedInteger(config.timeoutMs, defaultTimeoutMs, maximumTimeoutMs);
  const maxResponseBytes = boundedInteger(
    config.maxResponseBytes,
    defaultMaxResponseBytes,
    maximumResponseBytes,
  );
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await trackAnalysisOperation({ operation: "china_places" }, async () => {
      const response = await (config.fetcher ?? fetch)(url, {
        method: "GET",
        headers: { accept: "application/json" },
        redirect: "manual",
        signal: controller.signal,
      });
      if (response.status >= 300 && response.status < 400) {
        await response.body?.cancel().catch(() => {});
        console.warn(`[china-places] amap_upstream_error endpoint=${endpointTag} reason=redirect status=${response.status}`);
        return { matches: [], hadUpstreamError: true };
      }
      if (!response.ok) {
        await response.body?.cancel().catch(() => {});
        console.warn(`[china-places] amap_upstream_error endpoint=${endpointTag} reason=http_status status=${response.status}`);
        return { matches: [], hadUpstreamError: true };
      }
      const declaredLength = Number(response.headers.get("content-length") ?? 0);
      if (Number.isFinite(declaredLength) && declaredLength > maxResponseBytes) {
        await response.body?.cancel().catch(() => {});
        console.warn(`[china-places] amap_upstream_error endpoint=${endpointTag} reason=oversize`);
        return { matches: [], hadUpstreamError: true };
      }
      const text = await readBoundedResponseText(response, maxResponseBytes);
      const body = JSON.parse(text) as AmapResponse;
      if (body.status !== "1" || !Array.isArray(body.pois)) {
        const infocode = sanitizeSafeLogCode(body.infocode ?? body.info);
        console.warn(`[china-places] amap_upstream_error endpoint=${endpointTag} reason=amap_status infocode=${infocode}`);
        return { matches: [], hadUpstreamError: true };
      }
      const parsed = body.pois
        .slice(0, 10)
        .map((poi) => parsePOI(poi, coordinateSystem))
        .filter((match): match is ChinaPlaceMatch => match !== undefined);
      return { matches: rankMatchesByNear(parsed, alignedNear), hadUpstreamError: false };
    });
  } catch (error) {
    if (error instanceof AnalysisControlError) throw error;
    const reason = error instanceof Error && error.message === "Place response too large"
      ? "oversize"
      : "network_or_timeout";
    console.warn(`[china-places] amap_upstream_error endpoint=${endpointTag} reason=${reason}`);
    return { matches: [], hadUpstreamError: true };
  } finally {
    clearTimeout(timeout);
  }
}

function inferMainlandCityHint(near: ChinaPlaceNearCoordinate): string | undefined {
  const { latitude, longitude } = near;
  if (latitude >= 30.65 && latitude <= 31.88 && longitude >= 120.85 && longitude <= 122.15) {
    return "上海市";
  }
  if (latitude >= 39.42 && latitude <= 41.06 && longitude >= 115.41 && longitude <= 117.52) {
    return "北京市";
  }
  return undefined;
}

function rankMatchesByNear(
  matches: ChinaPlaceMatch[],
  near: ChinaPlaceNearCoordinate | undefined,
): ChinaPlaceMatch[] {
  if (!near || matches.length <= 1) return matches;
  const withinLocalRadiusKm = 80;
  const anyNearby = matches.some((match) => haversineKm(near, match) <= withinLocalRadiusKm);
  if (!anyNearby) return matches;
  return matches
    .map((match, index) => ({ match, index, distanceKm: haversineKm(near, match) }))
    .sort((left, right) => {
      const leftLocal = left.distanceKm <= withinLocalRadiusKm;
      const rightLocal = right.distanceKm <= withinLocalRadiusKm;
      if (leftLocal !== rightLocal) return leftLocal ? -1 : 1;
      if (Math.abs(left.distanceKm - right.distanceKm) > 0.25) {
        return left.distanceKm - right.distanceKm;
      }
      return left.index - right.index;
    })
    .map((entry) => entry.match);
}

function haversineKm(
  left: ChinaPlaceNearCoordinate,
  right: ChinaPlaceNearCoordinate,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(right.latitude - left.latitude);
  const dLon = toRad(right.longitude - left.longitude);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(left.latitude)) * Math.cos(toRad(right.latitude)) * Math.sin(dLon / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
}

function parsePOI(raw: unknown, coordinateSystem: ChinaPlaceCoordinateSystem): ChinaPlaceMatch | undefined {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return undefined;
  const poi = raw as AmapPOI;
  const id = boundedString(poi.id, 180);
  const name = boundedString(poi.name, 240);
  const pname = administrativeString(poi.pname);
  const cityname = administrativeString(poi.cityname) ?? pname;
  const adname = administrativeString(poi.adname);
  const rawAddress = addressString(poi.address);
  const fallbackRegion = [pname, cityname && cityname !== pname ? cityname : undefined, adname]
    .filter((part): part is string => Boolean(part))
    .join("");
  const address = rawAddress || fallbackRegion;
  const coordinate = parseLocation(poi.location);
  if (!id || !name || !coordinate) return undefined;
  const mapURL = new URL("https://uri.amap.com/marker");
  mapURL.searchParams.set("position", `${coordinate.longitude},${coordinate.latitude}`);
  mapURL.searchParams.set("name", name);
  mapURL.searchParams.set("src", "save");
  mapURL.searchParams.set("callnative", "1");
  return {
    provider: "amap",
    id,
    name,
    address,
    pname: pname ?? null,
    cityname: cityname ?? null,
    latitude: coordinate.latitude,
    longitude: coordinate.longitude,
    rating: null,
    reviewCount: null,
    priceLevel: null,
    types: typeof poi.type === "string" ? poi.type.split(";").filter(Boolean).slice(0, 12) : [],
    coordinateSystem,
    mapURL: mapURL.toString(),
    photoUrls: normalizeAmapPhotoUrls(poi.photos),
  };
}

export function normalizeAmapPhotoUrls(rawPhotos: unknown): string[] {
  if (!Array.isArray(rawPhotos)) return [];
  const urls: string[] = [];
  const seen = new Set<string>();
  for (const item of rawPhotos) {
    const rawUrl =
      typeof item === "string"
        ? item
        : item && typeof item === "object" && !Array.isArray(item)
          ? (item as Record<string, unknown>).url
          : undefined;
    if (typeof rawUrl !== "string") continue;
    const trimmed = rawUrl.trim();
    if (!trimmed || trimmed.length > 1_024) continue;
    let parsed: URL;
    try {
      parsed = new URL(trimmed);
    } catch {
      continue;
    }
    if (parsed.protocol !== "https:" && parsed.protocol !== "http:") continue;
    if (parsed.username || parsed.password || parsed.port) continue;
    const host = parsed.hostname.toLowerCase();
    const isAllowedAmapHost =
      host === "store.is.autonavi.com"
      || host === "aos-comment.amap.com"
      || host === "aos-cdn-image.amap.com"
      || host.endsWith(".autonavi.com")
      || host.endsWith(".amap.com");
    if (!isAllowedAmapHost) continue;
    parsed.protocol = "https:";
    const href = parsed.href;
    if (seen.has(href)) continue;
    seen.add(href);
    urls.push(href);
    if (urls.length >= 6) break;
  }
  return urls;
}

async function readBoundedResponseText(response: Response, maxBytes: number): Promise<string> {
  if (!response.body) {
    const text = await response.text();
    if (Buffer.byteLength(text, "utf8") > maxBytes) throw new Error("Place response too large");
    return text;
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
        throw new Error("Place response too large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  return Buffer.concat(chunks, total).toString("utf8");
}

function parseLocation(value: unknown): { latitude: number; longitude: number } | undefined {
  if (typeof value !== "string") return undefined;
  const [longitudeValue, latitudeValue, ...rest] = value.split(",");
  if (rest.length > 0) return undefined;
  const lonRaw = longitudeValue?.trim() ?? "";
  const latRaw = latitudeValue?.trim() ?? "";
  if (!lonRaw || !latRaw) return undefined;
  const longitude = Number(lonRaw);
  const latitude = Number(latRaw);
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return undefined;
  if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return undefined;
  if (latitude === 0 && longitude === 0) return undefined;
  return { latitude, longitude };
}

function administrativeString(value: unknown): string | undefined {
  return boundedString(value, 80);
}

function addressString(value: unknown): string {
  if (typeof value === "string") return value.trim().slice(0, 500);
  if (Array.isArray(value)) {
    return value.filter((part): part is string => typeof part === "string").join(" ").trim().slice(0, 500);
  }
  return "";
}

function boundedString(value: unknown, maxLength: number): string | undefined {
  if (typeof value !== "string") return undefined;
  const trimmed = value.replace(/\s+/g, " ").trim();
  if (!trimmed || trimmed.length > maxLength) return undefined;
  return trimmed;
}

function boundedInteger(value: number | undefined, fallback: number, maximum: number): number {
  if (!Number.isInteger(value) || (value ?? 0) <= 0) return fallback;
  return Math.min(value as number, maximum);
}
