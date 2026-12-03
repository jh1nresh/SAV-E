import { freeSavedPlaceLimit } from "./savedPlaceLimit.js";

export const FREE_LIST_SAVE_LIMIT = freeSavedPlaceLimit;
export const CLIP_LIST_NEARBY_DUPLICATE_METERS = 120;

export type ClipListSavePlan = {
  toInsert: Record<string, unknown>[];
  alreadyExisting: Record<string, unknown>[];
  newlySaved: number;
  alreadySaved: number;
  overCap: number;
  remaining: number | null;
  limit: number | null;
};

function extraPlaceIdsFrom(place: Record<string, unknown> | {
  extra_place_ids?: unknown;
  extraPlaceIds?: unknown;
}): string[] {
  const raw = "extra_place_ids" in place ? place.extra_place_ids : "extraPlaceIds" in place ? place.extraPlaceIds : undefined;
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((value): value is string => typeof value === "string" && value.trim() !== "")
    .map((value) => value.trim());
}

function sourcePlaceIds(place: {
  id?: unknown;
  google_place_id?: unknown;
  provider_place_id?: unknown;
  extra_place_ids?: unknown;
  extraPlaceIds?: unknown;
}): string[] {
  const ids: string[] = [];
  const seen = new Set<string>();
  for (const value of [
    place.provider_place_id,
    place.google_place_id,
    place.id,
    ...extraPlaceIdsFrom(place),
  ]) {
    if (typeof value !== "string" || !value.trim()) continue;
    const trimmed = value.trim();
    const key = trimmed.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    ids.push(trimmed);
  }
  return ids;
}

export function clipListPlaceIdentities(place: {
  id?: unknown;
  name?: unknown;
  latitude?: unknown;
  longitude?: unknown;
  google_place_id?: unknown;
  provider_place_id?: unknown;
  extra_place_ids?: unknown;
  extraPlaceIds?: unknown;
}): string[] {
  const keys: string[] = [];
  if (typeof place.id === "string" && place.id.trim()) {
    keys.push(`id:${place.id.trim().toLowerCase()}`);
  }
  for (const id of sourcePlaceIds(place)) {
    const lower = id.toLowerCase();
    keys.push(`g:${lower}`);
    keys.push(`p:${lower}`);
  }
  const name = String(place.name ?? "").trim().toLowerCase();
  const lat = Number(place.latitude);
  const lng = Number(place.longitude);
  if (name && Number.isFinite(lat) && Number.isFinite(lng)) {
    keys.push(`n:${name}|${lat.toFixed(4)}|${lng.toFixed(4)}`);
  }
  return keys;
}

export function existingPlaceMatchingClipIdentity(
  existingPlaces: Record<string, unknown>[],
  incoming: Record<string, unknown>,
): Record<string, unknown> | undefined {
  const incomingKeys = new Set(clipListPlaceIdentities(incoming));
  if (incomingKeys.size === 0) return undefined;
  for (const row of existingPlaces) {
    if (clipListPlaceIdentities(row).some((key) => incomingKeys.has(key))) return row;
    if (clipListPlacesAreNearbyDuplicate(incoming, row)) return row;
  }
  return undefined;
}

export function clipListPlacesAreNearbyDuplicate(
  left: { name?: unknown; latitude?: unknown; longitude?: unknown },
  right: { name?: unknown; latitude?: unknown; longitude?: unknown },
): boolean {
  const leftName = String(left.name ?? "").trim().toLowerCase();
  const rightName = String(right.name ?? "").trim().toLowerCase();
  if (!leftName || leftName !== rightName) return false;
  const lat1 = Number(left.latitude);
  const lng1 = Number(left.longitude);
  const lat2 = Number(right.latitude);
  const lng2 = Number(right.longitude);
  if (![lat1, lng1, lat2, lng2].every(Number.isFinite)) return false;
  return haversineMeters(lat1, lng1, lat2, lng2) < CLIP_LIST_NEARBY_DUPLICATE_METERS;
}

function haversineMeters(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const toRad = (degrees: number) => (degrees * Math.PI) / 180;
  const earthRadiusMeters = 6_371_000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2
    + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * earthRadiusMeters * Math.asin(Math.min(1, Math.sqrt(a)));
}

function isPlaceObject(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

export function isGooglePlaceId(value: string): boolean {
  const trimmed = value.trim();
  if (!trimmed) return false;
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(trimmed)) {
    return false;
  }
  return /^ChIJ/i.test(trimmed)
    || /^GhIJ/i.test(trimmed)
    || /^Eic/i.test(trimmed)
    || /^Iho/i.test(trimmed);
}

export function mergeClipListPlace(
  kept: Record<string, unknown>,
  incoming: Record<string, unknown>,
): Record<string, unknown> {
  const result = { ...kept };
  const extras = extraPlaceIdsFrom(result);
  const taken = new Set(sourcePlaceIds(result).map((value) => value.toLowerCase()));
  for (const trimmed of sourcePlaceIds(incoming)) {
    const key = trimmed.toLowerCase();
    if (taken.has(key)) continue;
    extras.push(trimmed);
    taken.add(key);
    if (
      isGooglePlaceId(trimmed)
      && (typeof result.google_place_id !== "string" || !String(result.google_place_id).trim())
    ) {
      result.google_place_id = trimmed;
    }
  }
  if (extras.length > 0) result.extra_place_ids = extras;
  for (const key of ["coordinate_system", "location_provider", "provider_map_url"] as const) {
    const current = result[key];
    const next = incoming[key];
    if ((typeof current !== "string" || !current.trim()) && typeof next === "string" && next.trim()) {
      result[key] = next;
    }
  }
  if (!result.google_place_id && typeof incoming.google_place_id === "string") {
    result.google_place_id = incoming.google_place_id;
  }
  return promoteGooglePlaceId(result);
}

export function promoteGooglePlaceId(place: Record<string, unknown>): Record<string, unknown> {
  const current = typeof place.google_place_id === "string" ? place.google_place_id.trim() : "";
  // Explicit provenance is authoritative; Google IDs are opaque and do not
  // have an exhaustive prefix grammar. UUID aliases are never Google IDs.
  if (current && !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(current)) return place;
  const google = sourcePlaceIds(place).find((id) => isGooglePlaceId(id));
  if (google) return { ...place, google_place_id: google };
  if (!current) return place;
  const next = { ...place };
  delete next.google_place_id;
  return next;
}

/// Collapse transitive duplicates (A↔B↔C) into one retained item.
export function uniqueClipListItems(items: unknown[]): Record<string, unknown>[] {
  const indexByKey = new Map<string, number>();
  let unique: Record<string, unknown>[] = [];
  for (const raw of items) {
    if (!isPlaceObject(raw)) continue;
    const keys = clipListPlaceIdentities(raw);
    if (keys.length === 0) continue;
    const matched = [...new Set([
      ...keys.map((key) => indexByKey.get(key)).filter((index): index is number => index !== undefined),
      ...unique.flatMap((item, index) => clipListPlacesAreNearbyDuplicate(item, raw) ? [index] : []),
    ])].sort((left, right) => left - right);
    if (matched.length === 0) {
      const index = unique.length;
      unique.push(promoteGooglePlaceId({ ...raw }));
      for (const key of keys) indexByKey.set(key, index);
      continue;
    }
    const keep = matched[0];
    let merged = mergeClipListPlace(unique[keep], raw);
    for (const other of matched.slice(1)) {
      merged = mergeClipListPlace(merged, unique[other]);
    }
    unique[keep] = merged;
    if (matched.length === 1) {
      for (const key of clipListPlaceIdentities(merged)) indexByKey.set(key, keep);
      continue;
    }
    const remove = new Set(matched.slice(1));
    unique = unique.filter((_, index) => !remove.has(index));
    indexByKey.clear();
    unique.forEach((item, index) => {
      for (const key of clipListPlaceIdentities(item)) indexByKey.set(key, index);
    });
  }
  return unique;
}

/// SL1: walk the list once, skip intra-list and account duplicates first.
/// SL2: fill remaining free slots in list order; overflow is over_cap (#293 B).
export function planClipListSave(input: {
  items: unknown[];
  existingIdentities: Iterable<string>;
  existingPlaces?: Record<string, unknown>[];
  savedPlaceCount: number | undefined;
  limit?: number;
}): ClipListSavePlan {
  // Undefined is the authoritative Pro/unknown-tier snapshot, not a free count.
  const limit = input.savedPlaceCount === undefined ? null : (input.limit ?? FREE_LIST_SAVE_LIMIT);
  const existing = new Set(input.existingIdentities);
  const rowByKey = new Map<string, Record<string, unknown>>();
  for (const row of input.existingPlaces ?? []) {
    for (const key of clipListPlaceIdentities(row)) {
      if (!rowByKey.has(key)) rowByKey.set(key, row);
    }
  }
  const countable = input.items.filter((raw) => isPlaceObject(raw) && clipListPlaceIdentities(raw).length > 0);
  const unique = uniqueClipListItems(input.items);
  let alreadySaved = Math.max(0, countable.length - unique.length);
  const alreadyExisting: Record<string, unknown>[] = [];
  const novel: Record<string, unknown>[] = [];

  for (const raw of unique) {
    const identities = clipListPlaceIdentities(raw);
    const nearbyExisting = (input.existingPlaces ?? []).find((row) => clipListPlacesAreNearbyDuplicate(raw, row));
    if (identities.some((key) => existing.has(key)) || nearbyExisting) {
      alreadySaved += 1;
      const matched = identities.map((key) => rowByKey.get(key)).find(Boolean) ?? nearbyExisting;
      if (matched && !alreadyExisting.includes(matched)) {
        alreadyExisting.push(matched);
      }
      continue;
    }
    novel.push(raw);
  }

  const remainingSlots = limit === null ? novel.length
    : Math.max(0, limit - Math.max(0, input.savedPlaceCount ?? 0));
  const toInsert = novel.slice(0, remainingSlots);
  return {
    toInsert,
    alreadyExisting,
    newlySaved: toInsert.length,
    alreadySaved,
    overCap: novel.length - toInsert.length,
    remaining: limit === null ? null : remainingSlots - toInsert.length,
    limit,
  };
}

/// One confirmed place: insert, already saved, or cap. Fail closed.
export function clipOnePlaceQuotaDecision(
  plan: ClipListSavePlan,
): "insert" | "duplicate" | "cap" {
  if (plan.newlySaved > 0) return "insert";
  if (plan.alreadySaved > 0) return "duplicate";
  return "cap";
}

export type ClipListSavedIdentity = {
  id: string;
  provider_place_id?: string;
  name?: string;
  latitude?: number;
  longitude?: number;
  category?: string;
};

export function clipListSavedIdentity(row: Record<string, unknown>): ClipListSavedIdentity {
  const identity: ClipListSavedIdentity = { id: String(row.id ?? "") };
  if (typeof row.provider_place_id === "string" && row.provider_place_id.trim()) {
    identity.provider_place_id = row.provider_place_id;
  }
  if (typeof row.name === "string" && row.name.trim()) {
    identity.name = row.name;
  }
  const lat = Number(row.latitude);
  const lng = Number(row.longitude);
  if (Number.isFinite(lat)) identity.latitude = lat;
  if (Number.isFinite(lng)) identity.longitude = lng;
  if (typeof row.category === "string" && row.category.trim()) {
    identity.category = row.category;
  }
  return identity;
}

export function clipListSaveResponse(
  plan: ClipListSavePlan,
  inserted: Record<string, unknown>[] = [],
): {
  newly_saved: number;
  already_saved: number;
  over_cap: number;
  remaining: number | null;
  limit: number | null;
  saved: ClipListSavedIdentity[];
  already: ClipListSavedIdentity[];
} {
  return {
    newly_saved: plan.newlySaved,
    already_saved: plan.alreadySaved,
    over_cap: plan.overCap,
    remaining: plan.remaining,
    limit: plan.limit,
    saved: inserted.map(clipListSavedIdentity),
    already: plan.alreadyExisting.map(clipListSavedIdentity),
  };
}
