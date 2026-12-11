import { createHash } from "node:crypto";
import {
  canonicalSource,
  isPublicDiscoveryVenueID,
  parsePublicDiscoveryQuery,
  PublicDiscoveryError,
  servePublicDiscoveryIndex,
  validatePublicDiscoveryManifest,
  validatePublicDiscoveryPlace,
  type PublicDiscoveryCapabilities,
  type PublicDiscoveryCoordinateSystem,
  type PublicDiscoveryPlace,
  type PublicDiscoveryPlatform,
  type PublicDiscoveryPost,
  type PublicDiscoveryResponse,
} from "./publicDiscovery.js";

export const EDITORIAL_SOCIAL_PLATFORMS = [
  "threads",
  "instagram",
  "xiaohongshu",
  "youtube",
  "tiktok",
  "douyin",
  "x",
] as const;

export type EditorialSocialPlatform = typeof EDITORIAL_SOCIAL_PLATFORMS[number];

export type CanonicalPlaceProvider = PublicDiscoveryPlace["provider"];

export type CanonicalPlaceUpsert = {
  provider: CanonicalPlaceProvider;
  providerPlaceID: string;
  googlePlaceID?: string | null;
  amapID?: string | null;
  name: string;
  nameEn?: string | null;
  localName?: string | null;
  address: string;
  localAddress?: string | null;
  city: string;
  category: string;
  latitude: number | null;
  longitude: number | null;
  coordinateSystem: PublicDiscoveryCoordinateSystem;
  mapHref?: string | null;
  curation?: string | null;
  curationEn?: string | null;
  metro?: string | null;
  metroEn?: string | null;
  verifiedAt?: string | null;
};

export type PlaceSocialLinkUpsert = {
  placeProvider: CanonicalPlaceProvider;
  placeProviderID: string;
  platform: EditorialSocialPlatform;
  externalPostID: string;
  sourceURL: string;
  authorName?: string | null;
  authorHandle?: string | null;
  title: string;
  publishedAt?: string | null;
  publishedOn?: string | null;
  verifiedAt?: string | null;
  locationEvidence?: "explicit_geotag" | "reviewed_match";
  visibility?: "public" | "hidden";
  highlightRank?: 1 | 2 | 3 | null;
  sourceSlug?: string | null;
};

export type EditorialDiscoveryQueryable = {
  query: (sql: string, values?: unknown[]) => Promise<{ rows: Record<string, unknown>[] }>;
};

export type EditorialDiscoveryClient = EditorialDiscoveryQueryable & {
  release?: () => void;
};

export type EditorialDiscoveryTransactionalDb = EditorialDiscoveryQueryable & {
  connect?: () => Promise<EditorialDiscoveryClient>;
};

const wireDiscoveryPlatforms = new Set<PublicDiscoveryPlatform>([
  "instagram",
  "threads",
  "xiaohongshu",
]);

function isValidCoordinatePair(
  latitude: number | null,
  longitude: number | null,
): boolean {
  if (latitude === null && longitude === null) return true;
  if (typeof latitude !== "number" || typeof longitude !== "number") return false;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return false;
  if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return false;
  if (latitude === 0 && longitude === 0) return false;
  return true;
}

export function validateCanonicalPlaceUpsert(input: CanonicalPlaceUpsert): CanonicalPlaceUpsert {
  if (!isValidCoordinatePair(input.latitude, input.longitude)) {
    throw new Error(`Invalid coordinates for ${input.provider}:${input.providerPlaceID}`);
  }
  if (input.provider !== "amap" && input.coordinateSystem !== "WGS84") {
    throw new Error(`Non-amap place ${input.provider}:${input.providerPlaceID} must use WGS84`);
  }
  if (input.provider === "amap" && input.coordinateSystem !== "GCJ02" && input.coordinateSystem !== "WGS84") {
    throw new Error(`AMap place ${input.providerPlaceID} must use GCJ02 or WGS84`);
  }
  const providerPlaceID = input.providerPlaceID.trim();
  const name = input.name.trim();
  if (!providerPlaceID || providerPlaceID.length > 200 || !name) {
    throw new Error("Canonical place requires non-empty providerPlaceID (<=200) and name");
  }
  return {
    ...input,
    providerPlaceID,
    name,
    address: input.address.trim(),
    city: input.city.trim(),
    category: input.category.trim() || "food",
    googlePlaceID: input.googlePlaceID?.trim() || (input.provider === "google_places" ? providerPlaceID : null),
    amapID: input.amapID?.trim() || (input.provider === "amap" ? providerPlaceID : null),
  };
}

export async function upsertEditorialDiscoveryBatch(
  db: EditorialDiscoveryTransactionalDb,
  batch: {
    places: CanonicalPlaceUpsert[];
    links: PlaceSocialLinkUpsert[];
  },
): Promise<{ placesUpserted: number; linksUpserted: number }> {
  const dedupedPlaces = new Map<string, CanonicalPlaceUpsert>();
  for (const raw of batch.places) {
    const place = validateCanonicalPlaceUpsert(raw);
    const key = `${place.provider}:${place.providerPlaceID}`;
    dedupedPlaces.set(key, place);
  }
  for (const link of batch.links) {
    if (!EDITORIAL_SOCIAL_PLATFORMS.includes(link.platform)) {
      throw new Error(`Unsupported social platform: ${link.platform}`);
    }
  }

  const UPSERT_CHUNK_SIZE = 500;

  const runInTransaction = async (
    client: EditorialDiscoveryQueryable,
  ): Promise<{ placesUpserted: number; linksUpserted: number }> => {
    const canonicalIdByKey = new Map<string, string>();
    const uniquePlaces = [...dedupedPlaces.values()];

    for (let offset = 0; offset < uniquePlaces.length; offset += UPSERT_CHUNK_SIZE) {
      const chunk = uniquePlaces.slice(offset, offset + UPSERT_CHUNK_SIZE);
      const { rows } = await client.query(
        `insert into editorial_canonical_places (
          provider, provider_place_id, google_place_id, amap_id,
          name, name_en, local_name, address, local_address,
          city, category, latitude, longitude, coordinate_system,
          map_href, curation, curation_en, metro, metro_en, verified_at
        )
        select * from unnest(
          $1::text[], $2::text[], $3::text[], $4::text[],
          $5::text[], $6::text[], $7::text[], $8::text[], $9::text[],
          $10::text[], $11::text[], $12::double precision[], $13::double precision[], $14::text[],
          $15::text[], $16::text[], $17::text[], $18::text[], $19::text[], $20::timestamptz[]
        )
        on conflict (provider, provider_place_id) do update set
          google_place_id = coalesce(excluded.google_place_id, editorial_canonical_places.google_place_id),
          amap_id = coalesce(excluded.amap_id, editorial_canonical_places.amap_id),
          name = excluded.name,
          name_en = coalesce(excluded.name_en, editorial_canonical_places.name_en),
          local_name = coalesce(excluded.local_name, editorial_canonical_places.local_name),
          address = case when excluded.address <> '' then excluded.address else editorial_canonical_places.address end,
          local_address = coalesce(excluded.local_address, editorial_canonical_places.local_address),
          city = case when excluded.city <> '' then excluded.city else editorial_canonical_places.city end,
          category = excluded.category,
          latitude = coalesce(excluded.latitude, editorial_canonical_places.latitude),
          longitude = coalesce(excluded.longitude, editorial_canonical_places.longitude),
          coordinate_system = case
            when excluded.latitude is not null then excluded.coordinate_system
            else editorial_canonical_places.coordinate_system
          end,
          map_href = coalesce(excluded.map_href, editorial_canonical_places.map_href),
          curation = coalesce(excluded.curation, editorial_canonical_places.curation),
          curation_en = coalesce(excluded.curation_en, editorial_canonical_places.curation_en),
          metro = coalesce(excluded.metro, editorial_canonical_places.metro),
          metro_en = coalesce(excluded.metro_en, editorial_canonical_places.metro_en),
          verified_at = coalesce(excluded.verified_at, editorial_canonical_places.verified_at),
          updated_at = now()
        returning id, provider, provider_place_id`,
        [
          chunk.map((p) => p.provider),
          chunk.map((p) => p.providerPlaceID),
          chunk.map((p) => p.googlePlaceID ?? null),
          chunk.map((p) => p.amapID ?? null),
          chunk.map((p) => p.name),
          chunk.map((p) => p.nameEn ?? null),
          chunk.map((p) => p.localName ?? null),
          chunk.map((p) => p.address),
          chunk.map((p) => p.localAddress ?? null),
          chunk.map((p) => p.city),
          chunk.map((p) => p.category),
          chunk.map((p) => p.latitude),
          chunk.map((p) => p.longitude),
          chunk.map((p) => p.coordinateSystem),
          chunk.map((p) => p.mapHref ?? null),
          chunk.map((p) => p.curation ?? null),
          chunk.map((p) => p.curationEn ?? null),
          chunk.map((p) => p.metro ?? null),
          chunk.map((p) => p.metroEn ?? null),
          chunk.map((p) => p.verifiedAt ?? null),
        ],
      );
      for (let i = 0; i < rows.length; i += 1) {
        const row = rows[i];
        if (!row || typeof row.id !== "string") continue;
        const provider = typeof row.provider === "string" ? row.provider : chunk[i]?.provider;
        const providerPlaceID =
          typeof row.provider_place_id === "string" ? row.provider_place_id : chunk[i]?.providerPlaceID;
        if (provider && providerPlaceID) {
          canonicalIdByKey.set(`${provider}:${providerPlaceID}`, row.id);
        }
      }
    }

    const dedupedLinks: Array<{
      canonicalPlaceId: string;
      platform: EditorialSocialPlatform;
      externalPostID: string;
      sourceURL: string;
      authorName: string | null;
      authorHandle: string | null;
      title: string;
      publishedAt: string | null;
      publishedOn: string | null;
      verifiedAt: string | null;
      locationEvidence: "explicit_geotag" | "reviewed_match";
      visibility: "public" | "hidden";
      highlightRank: number | null;
      sourceSlug: string | null;
    }> = [];
    const seenLinkKeys = new Set<string>();
    for (const link of batch.links) {
      const placeKey = `${link.placeProvider}:${link.placeProviderID.trim()}`;
      const canonicalPlaceId = canonicalIdByKey.get(placeKey);
      if (!canonicalPlaceId) continue;

      const externalPostID = link.externalPostID.trim();
      const dedupKey = `${canonicalPlaceId}|${link.platform}|${externalPostID}`;
      if (seenLinkKeys.has(dedupKey)) continue;
      seenLinkKeys.add(dedupKey);

      dedupedLinks.push({
        canonicalPlaceId,
        platform: link.platform,
        externalPostID,
        sourceURL: link.sourceURL,
        authorName: link.authorName ?? null,
        authorHandle: link.authorHandle ?? null,
        title: link.title.trim(),
        publishedAt: link.publishedAt ?? null,
        publishedOn: link.publishedOn ?? null,
        verifiedAt: link.verifiedAt ?? null,
        locationEvidence: link.locationEvidence ?? "reviewed_match",
        visibility: link.visibility ?? "public",
        highlightRank: link.highlightRank ?? null,
        sourceSlug: link.sourceSlug ?? null,
      });
    }

    for (let offset = 0; offset < dedupedLinks.length; offset += UPSERT_CHUNK_SIZE) {
      const chunk = dedupedLinks.slice(offset, offset + UPSERT_CHUNK_SIZE);
      await client.query(
        `insert into editorial_place_social_links (
          canonical_place_id, platform, external_post_id, source_url,
          author_name, author_handle, title, published_at, published_on,
          verified_at, location_evidence, visibility, highlight_rank, source_slug
        )
        select * from unnest(
          $1::uuid[], $2::text[], $3::text[], $4::text[],
          $5::text[], $6::text[], $7::text[], $8::timestamptz[], $9::date[],
          $10::timestamptz[], $11::text[], $12::text[], $13::smallint[], $14::text[]
        )
        on conflict (canonical_place_id, platform, external_post_id) do update set
          source_url = excluded.source_url,
          author_name = coalesce(excluded.author_name, editorial_place_social_links.author_name),
          author_handle = coalesce(excluded.author_handle, editorial_place_social_links.author_handle),
          title = excluded.title,
          published_at = coalesce(excluded.published_at, editorial_place_social_links.published_at),
          published_on = coalesce(excluded.published_on, editorial_place_social_links.published_on),
          verified_at = coalesce(excluded.verified_at, editorial_place_social_links.verified_at),
          location_evidence = excluded.location_evidence,
          visibility = excluded.visibility,
          highlight_rank = coalesce(excluded.highlight_rank, editorial_place_social_links.highlight_rank),
          source_slug = coalesce(excluded.source_slug, editorial_place_social_links.source_slug),
          updated_at = now()`,
        [
          chunk.map((l) => l.canonicalPlaceId),
          chunk.map((l) => l.platform),
          chunk.map((l) => l.externalPostID),
          chunk.map((l) => l.sourceURL),
          chunk.map((l) => l.authorName),
          chunk.map((l) => l.authorHandle),
          chunk.map((l) => l.title),
          chunk.map((l) => l.publishedAt),
          chunk.map((l) => l.publishedOn),
          chunk.map((l) => l.verifiedAt),
          chunk.map((l) => l.locationEvidence),
          chunk.map((l) => l.visibility),
          chunk.map((l) => l.highlightRank),
          chunk.map((l) => l.sourceSlug),
        ],
      );
    }

    return { placesUpserted: canonicalIdByKey.size, linksUpserted: dedupedLinks.length };
  };

  if (typeof db.connect === "function") {
    const client = await db.connect();
    let began = false;
    try {
      await client.query("begin");
      began = true;
      const outcome = await runInTransaction(client);
      await client.query("commit");
      return outcome;
    } catch (error) {
      if (began) {
        await client.query("rollback").catch(() => {});
      }
      throw error;
    } finally {
      client.release?.();
    }
  }

  let began = false;
  try {
    await db.query("begin");
    began = true;
    const outcome = await runInTransaction(db);
    await db.query("commit");
    return outcome;
  } catch (error) {
    if (began) {
      await db.query("rollback").catch(() => {});
    }
    throw error;
  }
}

function toIsoTimestamp(value: unknown): string | null {
  if (value instanceof Date) return Number.isFinite(value.getTime()) ? value.toISOString() : null;
  if (typeof value === "string" && value.trim()) {
    const parsed = Date.parse(value);
    if (Number.isFinite(parsed)) return new Date(parsed).toISOString();
  }
  return null;
}

function toCalendarDay(value: unknown): string | undefined {
  if (value instanceof Date && Number.isFinite(value.getTime())) {
    return value.toISOString().slice(0, 10);
  }
  if (typeof value === "string" && /^\d{4}-\d{2}-\d{2}/.test(value.trim())) {
    return value.trim().slice(0, 10);
  }
  return undefined;
}

function clampText(value: unknown, maxChars: number): string {
  if (typeof value !== "string") return "";
  const clean = value.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/gu, "").trim();
  if (clean.length <= maxChars) return clean;
  const chars = Array.from(clean);
  return chars.length <= maxChars ? clean : chars.slice(0, maxChars).join("");
}

const EMPTY_DISCOVERY_INDEX_REVISION = createHash("sha256")
  .update(JSON.stringify({ schemaVersion: 1, empty: true, platforms: ["instagram", "threads", "xiaohongshu"] }))
  .digest("hex");

function isUndefinedTableError(error: unknown): boolean {
  return (
    typeof error === "object"
    && error !== null
    && "code" in error
    && (error as { code?: unknown }).code === "42P01"
  );
}

function buildEmptyPublicDiscoveryResponse(
  now: Date,
  cursor: string | null,
): PublicDiscoveryResponse {
  if (cursor !== null) {
    throw new PublicDiscoveryError(400);
  }
  return {
    schemaVersion: 1,
    indexRevision: EMPTY_DISCOVERY_INDEX_REVISION,
    generatedAt: now.toISOString(),
    expiresAt: new Date(now.getTime() + 4 * 60 * 1_000).toISOString(),
    coverage: [
      { platform: "instagram", status: "not_connected", indexedPostCount: 0 },
      { platform: "threads", status: "not_connected", indexedPostCount: 0 },
      { platform: "xiaohongshu", status: "not_connected", indexedPostCount: 0 },
    ],
    posts: [],
    nextCursor: null,
  };
}

/**
 * Loads curated public venues from Postgres (`editorial_canonical_places` JOIN `editorial_place_social_links`)
 * and serves them through the exact same validated PublicDiscoveryResponse contract
 * consumed by iOS `GET /v0/discovery/posts` (including `amap` GCJ02 and `google_places` WGS84).
 */
export async function listDatabasePublicDiscoveryPosts(
  db: EditorialDiscoveryQueryable,
  url: URL,
  options: PublicDiscoveryCapabilities & { now?: Date } = {},
): Promise<PublicDiscoveryResponse> {
  // Always validate query params first so malformed bbox/cursor returns 400.
  const { bounds, venue, cursor } = parsePublicDiscoveryQuery(url, options.catalogVenues === true);
  const now = options.now ?? new Date();
  const nowMs = now.getTime();
  const dayMs = 24 * 60 * 60 * 1_000;

  // Push viewport bbox (with a 0.02-deg margin for GCJ-02 <-> WGS-84 offset)
  // and optional exact venue filter into SQL BEFORE the 5,000-row cap so older
  // regional or venue-scoped posts are never truncated by newer rows elsewhere.
  const [west, south, east, north] = bounds;
  const margin = 0.02;
  const minLat = Math.max(-90, south - margin);
  const maxLat = Math.min(90, north + margin);
  const params: unknown[] = [now.toISOString(), minLat, maxLat];
  const whereClauses: string[] = [
    "l.visibility = 'public'",
    "l.platform in ('instagram', 'threads', 'xiaohongshu')",
    "p.latitude is not null",
    "p.longitude is not null",
    "l.verified_at is not null",
    "l.verified_at <= $1::timestamptz",
    "l.verified_at > ($1::timestamptz - interval '24 hours')",
    "p.latitude between $2 and $3",
  ];
  if (west <= east) {
    const minLon = Math.max(-180, west - margin);
    const maxLon = Math.min(180, east + margin);
    params.push(minLon, maxLon);
    whereClauses.push(`p.longitude between $${params.length - 1} and $${params.length}`);
  } else {
    // Antimeridian-crossing viewport: longitude >= west - margin OR longitude <= east + margin.
    const minLon = Math.max(-180, west - margin);
    const maxLon = Math.min(180, east + margin);
    params.push(minLon, maxLon);
    whereClauses.push(`(p.longitude >= $${params.length - 1} or p.longitude <= $${params.length})`);
  }
  if (venue) {
    params.push(venue[0], venue[1]);
    whereClauses.push(`p.provider = $${params.length - 1} and p.provider_place_id = $${params.length}`);
  }

  let rows: Record<string, unknown>[];
  try {
    ({ rows } = await db.query(
      `select
         l.platform,
         l.external_post_id,
         l.source_url,
         l.author_name,
         l.author_handle,
         l.title,
         l.published_at,
         l.published_on,
         l.verified_at,
         l.location_evidence,
         l.highlight_rank,
         p.provider,
         p.provider_place_id,
         p.name,
         p.address,
         p.latitude,
         p.longitude,
         p.coordinate_system,
         p.category
       from editorial_place_social_links l
       join editorial_canonical_places p on p.id = l.canonical_place_id
       where ${whereClauses.join("\n       and ")}
       order by l.verified_at desc, l.platform asc, l.external_post_id asc, p.provider asc, p.provider_place_id asc
       limit 5000`,
      params,
    ));
  } catch (error) {
    if (isUndefinedTableError(error)) {
      return buildEmptyPublicDiscoveryResponse(now, cursor);
    }
    throw error;
  }

  if (rows.length === 0) {
    return buildEmptyPublicDiscoveryResponse(now, cursor);
  }

  const rawPosts: PublicDiscoveryPost[] = [];

  for (const row of rows) {
    const platform = row.platform as PublicDiscoveryPlatform;
    if (!wireDiscoveryPlatforms.has(platform)) continue;

    // Never refresh stale or missing verified_at on reads: enforce the exact 24h source boundary.
    const verifiedAt = toIsoTimestamp(row.verified_at);
    const verifiedMs = verifiedAt ? Date.parse(verifiedAt) : NaN;
    if (!verifiedAt || !Number.isFinite(verifiedMs) || verifiedMs > nowMs || nowMs - verifiedMs >= dayMs) {
      continue;
    }

    let source: { url: string; postID: string };
    let place: PublicDiscoveryPlace;
    try {
      source = canonicalSource(row.source_url, platform);
      place = validatePublicDiscoveryPlace({
        provider: row.provider,
        providerPlaceID: row.provider_place_id,
        name: clampText(row.name, 80),
        address: clampText(row.address || row.name, 500),
        latitude: Number(row.latitude),
        longitude: Number(row.longitude),
        coordinateSystem: row.coordinate_system,
        category: clampText(row.category || "food", 80),
      });
    } catch {
      continue;
    }

    const id = `${platform}:${source.postID}`;
    const publishedAtRaw = toIsoTimestamp(row.published_at);
    const publishedAt =
      publishedAtRaw && Date.parse(publishedAtRaw) <= verifiedMs
        ? publishedAtRaw
        : null;
    const publishedOn = publishedAt === null ? toCalendarDay(row.published_on) : undefined;
    const locationEvidence =
      row.location_evidence === "explicit_geotag" ? "explicit_geotag" : "reviewed_match";
    const highlightRank =
      row.highlight_rank === 1 || row.highlight_rank === 2 || row.highlight_rank === 3
        ? (row.highlight_rank as 1 | 2 | 3)
        : undefined;

    rawPosts.push({
      id,
      platform,
      sourceURL: source.url,
      authorName: clampText(row.author_name, 80) || null,
      authorHandle: clampText(row.author_handle, 100) || null,
      title: clampText(row.title, 160),
      publishedAt,
      verifiedAt,
      visibility: "public",
      locationEvidence,
      cover: null,
      place,
      ...(publishedOn ? { publishedOn } : {}),
      ...(highlightRank ? { highlightRank } : {}),
    });
  }

  if (rawPosts.length === 0) {
    return buildEmptyPublicDiscoveryResponse(now, cursor);
  }

  // Group by post.id so a single non-reviewed_match duplicate or mismatched
  // original metadata row cannot cause validatePublicDiscoveryManifest to 503
  // the entire DB discovery feed.
  const postsById = new Map<string, PublicDiscoveryPost[]>();
  for (const post of rawPosts) {
    const group = postsById.get(post.id);
    if (group) group.push(post);
    else postsById.set(post.id, [post]);
  }

  const posts: PublicDiscoveryPost[] = [];
  const seenAssociations = new Set<string>();
  const seenHighlightSlots = new Set<string>();
  const survivingPlatforms = new Set<PublicDiscoveryPlatform>();

  for (const group of postsById.values()) {
    const first = group[0]!;
    let canBeMultiVenue = false;
    if (group.length > 1) {
      canBeMultiVenue = group.every(
        (item) =>
          item.locationEvidence === "reviewed_match"
          && isPublicDiscoveryVenueID(item.place.providerPlaceID)
          && item.sourceURL === first.sourceURL
          && item.authorName === first.authorName
          && item.authorHandle === first.authorHandle
          && item.publishedAt === first.publishedAt
          && item.publishedOn === first.publishedOn,
      );
    }

    const candidates = canBeMultiVenue ? group : [first];
    for (const candidate of candidates) {
      const venueKey = `${candidate.place.provider}:${candidate.place.providerPlaceID}`;
      const assocKey = `${candidate.id}|${venueKey}`;
      if (seenAssociations.has(assocKey)) continue;
      seenAssociations.add(assocKey);

      let highlightRank = candidate.highlightRank;
      if (highlightRank !== undefined) {
        const slotKey = `${venueKey}|${highlightRank}`;
        if (seenHighlightSlots.has(slotKey)) {
          highlightRank = undefined;
        } else {
          seenHighlightSlots.add(slotKey);
        }
      }

      const { highlightRank: _oldRank, ...base } = candidate;
      posts.push({
        ...base,
        ...(canBeMultiVenue ? { multiVenue: true as const } : {}),
        ...(highlightRank !== undefined ? { highlightRank } : {}),
      });
      survivingPlatforms.add(candidate.platform);
    }
  }

  if (posts.length === 0) {
    return buildEmptyPublicDiscoveryResponse(now, cursor);
  }

  // Derive data-driven manifest timestamps from max(verifiedAt) so indexRevision
  // stays invariant across paginated requests while DB rows are unchanged.
  // servePublicDiscoveryIndex still bounds the HTTP response expiresAt to 5 minutes.
  let maxVerifiedMs = 0;
  for (const post of posts) {
    const ms = Date.parse(post.verifiedAt);
    if (ms > maxVerifiedMs) maxVerifiedMs = ms;
  }
  const generatedAt = new Date(maxVerifiedMs).toISOString();
  const expiresAt = new Date(maxVerifiedMs + dayMs).toISOString();

  const coverage = (["instagram", "threads", "xiaohongshu"] as const).map((platform) => ({
    platform,
    status: survivingPlatforms.has(platform) ? ("connected" as const) : ("not_connected" as const),
  }));

  const validatedIndex = validatePublicDiscoveryManifest(
    {
      schemaVersion: 1,
      generatedAt,
      expiresAt,
      coverage,
      posts,
    },
    now,
  );

  return servePublicDiscoveryIndex(validatedIndex, url, now, options, false);
}
