import { AnalysisControlError, trackAnalysisOperation } from "./analysisUsage.js";
export type ChinaPlaceCoordinateSystem = "WGS84" | "GCJ-02";
export type ChinaPlaceCategory = "all" | "general" | "restaurant" | "attraction" | "hotel";

export const CHINA_POI_TYPE_CODES = {
  restaurant: "050000",
  attraction: "110000",
  hotel: "100000",
} as const;

export interface ChinaPlaceNearCoordinate {
  latitude: number;
  longitude: number;
}

export interface ChinaPlaceResolveRequest {
  query: string;
  provider: "china";
  near?: ChinaPlaceNearCoordinate;
  category?: ChinaPlaceCategory;
  types?: string;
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
}

export class ChinaPlaceResolverInputError extends Error {}
export class ChinaPlaceResolverConfigurationError extends Error {}

// Food (050000), Shopping (060000), Hotels (100000), Attractions/Disneyland (110000),
// Landmarks/Compounds (120000), Culture/Museums (140000), Transport/Stations (150000).
export const defaultChinaPlaceTypes = "050000|060000|100000|110000|120000|140000|150000";

const internationalEndpoint = "https://sg-restapi.opnavi.com/v3/place/text";
const domesticEndpoint = "https://restapi.amap.com/v5/place/text";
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
  pois?: unknown;
};

const validCategories = new Set<ChinaPlaceCategory>([
  "all",
  "general",
  "restaurant",
  "attraction",
  "hotel",
]);
const amapTypeCodePattern = /^\d{6}$/;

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

  let category: ChinaPlaceCategory | undefined;
  if (body.category !== undefined) {
    if (typeof body.category !== "string") {
      throw new ChinaPlaceResolverInputError("category must be a string");
    }
    const normalizedCategory = body.category.trim().toLowerCase() as ChinaPlaceCategory;
    if (!validCategories.has(normalizedCategory)) {
      throw new ChinaPlaceResolverInputError(
        "category must be one of all, general, restaurant, attraction, hotel",
      );
    }
    category = normalizedCategory;
  }

  let types: string | undefined;
  if (body.types !== undefined) {
    const rawCodes = Array.isArray(body.types)
      ? body.types
      : typeof body.types === "string"
        ? body.types.split("|")
        : undefined;
    if (!rawCodes || rawCodes.length === 0 || rawCodes.length > 10) {
      throw new ChinaPlaceResolverInputError("types must contain 1-10 six-digit Amap POI codes");
    }
    const codes: string[] = [];
    for (const entry of rawCodes) {
      if (typeof entry !== "string") {
        throw new ChinaPlaceResolverInputError("types must contain six-digit Amap POI codes");
      }
      const trimmed = entry.trim();
      if (!amapTypeCodePattern.test(trimmed)) {
        throw new ChinaPlaceResolverInputError("types must contain six-digit Amap POI codes");
      }
      if (!codes.includes(trimmed)) codes.push(trimmed);
    }
    types = codes.join("|");
  }

  return {
    query,
    provider: "china",
    ...(near !== undefined ? { near } : {}),
    ...(category !== undefined ? { category } : {}),
    ...(types !== undefined ? { types } : {}),
  };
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

function resolvedAmapTypes(request: ChinaPlaceResolveRequest): string {
  if (request.types) return request.types;
  if (request.category === "restaurant") return CHINA_POI_TYPE_CODES.restaurant;
  if (request.category === "attraction") return CHINA_POI_TYPE_CODES.attraction;
  if (request.category === "hotel") return CHINA_POI_TYPE_CODES.hotel;
  return defaultChinaPlaceTypes;
}

export async function resolveChinaPlace(
  request: ChinaPlaceResolveRequest,
  config: ChinaPlaceResolverConfig,
): Promise<{ matches: ChinaPlaceMatch[] }> {
  if (config.usageAuthorized !== true) {
    throw new ChinaPlaceResolverConfigurationError("Amap place resolver is not authorized");
  }
  const internationalApiKey = config.internationalApiKey?.trim();
  const domesticApiKey = config.domesticApiKey?.trim();
  if (!internationalApiKey && !domesticApiKey) {
    throw new ChinaPlaceResolverConfigurationError("Amap place resolver is not configured");
  }

  if (internationalApiKey) {
    const matches = await requestAmapMatches(
      request,
      internationalApiKey,
      internationalEndpoint,
      "WGS84",
      config,
    );
    if (matches.length > 0) return { matches };
  }

  if (domesticApiKey) {
    const matches = await requestAmapMatches(
      request,
      domesticApiKey,
      domesticEndpoint,
      "GCJ-02",
      config,
    );
    return { matches };
  }

  return { matches: [] };
}

async function requestAmapMatches(
  request: ChinaPlaceResolveRequest,
  apiKey: string,
  endpoint: string,
  coordinateSystem: ChinaPlaceCoordinateSystem,
  config: ChinaPlaceResolverConfig,
): Promise<ChinaPlaceMatch[]> {
  const url = new URL(endpoint);
  url.searchParams.set("key", apiKey);
  url.searchParams.set("keywords", request.query);
  url.searchParams.set("types", resolvedAmapTypes(request));
  if (request.near) {
    url.searchParams.set("location", `${request.near.longitude},${request.near.latitude}`);
    const regionHint = inferMainlandCityHint(request.near);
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
        signal: controller.signal,
      });
      if (!response.ok) throw new Error("Place provider unavailable");
      const declaredLength = Number(response.headers.get("content-length") ?? 0);
      if (declaredLength > maxResponseBytes) throw new Error("Place response too large");
      const text = await response.text();
      if (Buffer.byteLength(text, "utf8") > maxResponseBytes) throw new Error("Place response too large");
      const body = JSON.parse(text) as AmapResponse;
      if (body.status !== "1" || !Array.isArray(body.pois)) throw new Error("Place provider unavailable");
      const parsed = body.pois
        .slice(0, 10)
        .map((poi) => parsePOI(poi, coordinateSystem))
        .filter((match): match is ChinaPlaceMatch => match !== undefined);
      return rankMatchesByNear(parsed, request.near);
    });
  } catch (error) {
    if (error instanceof AnalysisControlError) throw error;
    return [];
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

function parseLocation(value: unknown): { latitude: number; longitude: number } | undefined {
  if (typeof value !== "string") return undefined;
  const [longitudeValue, latitudeValue, ...rest] = value.split(",");
  if (rest.length > 0) return undefined;
  const longitude = Number(longitudeValue);
  const latitude = Number(latitudeValue);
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
