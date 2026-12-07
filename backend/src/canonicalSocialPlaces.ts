import { readFile, stat } from "node:fs/promises";
import { resolve } from "node:path";
import type { Pool, PoolClient } from "pg";

export const CANONICAL_SCHEMA_VERSION = "1.0" as const;

export const REGION_JURISDICTIONS = [
  "CN_MAINLAND",
  "TW",
  "HK_MO",
  "GLOBAL",
] as const;
export type RegionJurisdiction = (typeof REGION_JURISDICTIONS)[number];

export const CANONICAL_PLACE_CATEGORIES = [
  "restaurant",
  "cafe",
  "dessert",
  "bar",
  "night_market",
  "attraction",
  "hotel",
  "shopping",
  "street_walk",
  "other",
] as const;
export type CanonicalPlaceCategory = (typeof CANONICAL_PLACE_CATEGORIES)[number];

export const COORD_PRECISIONS = [
  "rooftop",
  "street",
  "station_anchor",
  "city_centroid",
] as const;
export type CoordPrecision = (typeof COORD_PRECISIONS)[number];

export const SOCIAL_LINK_PLATFORMS = [
  "threads",
  "instagram",
  "youtube",
  "xiaohongshu",
  "reddit",
  "blog",
  "other",
] as const;
export type SocialLinkPlatform = (typeof SOCIAL_LINK_PLATFORMS)[number];

export const SOCIAL_LINK_OWNERSHIPS = [
  "owned",
  "external_public",
  "external_viral",
] as const;
export type SocialLinkOwnership = (typeof SOCIAL_LINK_OWNERSHIPS)[number];

export const SOCIAL_LINK_TRUST_TIERS = [
  "verified_creator",
  "verified_viral",
  "quarantine",
] as const;
export type SocialLinkTrustTier = (typeof SOCIAL_LINK_TRUST_TIERS)[number];
export type PublicTrustTier = Exclude<SocialLinkTrustTier, "quarantine">;

export const SOCIAL_LINK_RELATIONS = ["same_place", "mentions_place"] as const;
export type SocialLinkRelation = (typeof SOCIAL_LINK_RELATIONS)[number];

export const ANTI_SHILL_FLAGS = [
  "sponsored_hashtag",
  "promo_code_or_affiliate_shill",
  "opening_promo_burst",
  "excessive_hype_no_caveat",
  "brand_self_promo",
  "unverified_new_account",
] as const;
export type AntiShillFlag = (typeof ANTI_SHILL_FLAGS)[number];

export const PAYMENT_SUPPORT_VALUES = [
  "alipay_foreign_card",
  "wechat_pay_foreign_card",
  "cash_cny",
  "unionpay",
  "visa_mastercard",
  "unknown",
] as const;
export type PaymentSupportValue = (typeof PAYMENT_SUPPORT_VALUES)[number];

export const ORDERING_MODES = [
  "wechat_mini_program",
  "alipay_mini_program",
  "qr_table_order",
  "counter_verbal",
  "paper_menu",
  "unknown",
] as const;
export type OrderingMode = (typeof ORDERING_MODES)[number];

export const BOOKING_FRICTIONS = [
  "walk_in_ok",
  "queue_number_on_site",
  "wechat_queue_needed",
  "china_phone_required",
  "passport_online_booking",
  "unknown",
] as const;
export type BookingFriction = (typeof BOOKING_FRICTIONS)[number];

export type Coordinate = {
  lat: number;
  lng: number;
};

export type LocalizedNames = {
  zh_hant: string | null;
  zh_hans: string | null;
  en: string | null;
};

export type ExternalRefs = {
  amap_id: string | null;
  google_place_id: string | null;
  apple_muid: string | null;
  overture_id: string | null;
  osm_id: string | null;
};

export type InboundChinaKit = {
  zh_taxi_card: string;
  nearest_metro_exit: string;
  payment_support: PaymentSupportValue[];
  ordering_mode: OrderingMode;
  booking_friction: BookingFriction;
  amap_map_url: string | null;
};

export type AntiAdBadge = {
  zero_paid_ads: boolean;
  label_zh: string;
  label_en: string;
  quarantined_count: number;
  verified_source_count: number;
};

export type MustOrderItem = {
  en: string;
  local: string;
};

export type UnbiasedConsensus = {
  summary: string;
  summary_en?: string | null;
  highlights: string[];
  highlights_en?: string[];
  caveats: string[];
  caveats_en?: string[];
  must_order?: MustOrderItem[];
  anti_ad_badge: AntiAdBadge;
  source_count: number;
  creator_count: number;
  platform_breakdown: Record<string, number>;
  freshness_updated_at: string;
  freshness_score: number;
};

export type PlaceInfo = {
  opening_hours: string | null;
  phone: string | null;
  website: string | null;
  official_socials: string[];
};

export type CoverImage = {
  url: string;
  source: "savvy_owned" | "wikimedia_commons";
  license: string | null;
  attribution: string | null;
};

export type BoundingBox = {
  minLat: number;
  minLng: number;
  maxLat: number;
  maxLng: number;
};

export type CanonicalPlace = {
  savvy_place_id: string;
  canonical_name: string;
  localized_names: LocalizedNames;
  aliases: string[];
  category: CanonicalPlaceCategory;
  amap_type_code: string | null;
  city: string;
  district: string | null;
  address: string | null;
  nearest_transit: string | null;
  region_jurisdiction: RegionJurisdiction;
  canonical_wgs84: Coordinate;
  display_gcj02: Coordinate | null;
  coord_precision: CoordPrecision;
  external_refs: ExternalRefs;
  inbound_china_kit: InboundChinaKit | null;
  unbiased_consensus: UnbiasedConsensus;
  place_info?: PlaceInfo | null;
  cover_image?: CoverImage | null;
  pack_version: string;
  updated_at: string;
};

export type ViralitySignals = {
  likes: number | null;
  replies: number | null;
  reposts: number | null;
  views: number | null;
  saves: number | null;
  engagement_score: number | null;
  is_viral_threshold_met: boolean;
};

export type ExtractedFacts = {
  signature_items: string[];
  price_note: string | null;
  hours_note: string | null;
  transit_note: string | null;
  caveat_notes: string[];
};

export type PlaceSocialLink = {
  link_id: string;
  savvy_place_id: string;
  canonical_url: string;
  platform: SocialLinkPlatform;
  creator_id: string;
  creator_handle: string;
  creator_display_name: string | null;
  ownership: SocialLinkOwnership;
  trust_tier: SocialLinkTrustTier;
  relation: SocialLinkRelation;
  anti_shill_flags: AntiShillFlag[];
  virality_signals: ViralitySignals;
  evidence_quote: string;
  extracted_facts: ExtractedFacts;
  source_title: string | null;
  published_at: string;
  freshness_weight: number;
  attribution_required: boolean;
  media_rehosted: boolean;
};

export type PublicPlaceSocialLink = Omit<PlaceSocialLink, "trust_tier"> & {
  trust_tier: PublicTrustTier;
};

export type PackCreatorMetadata = {
  creator_id: string;
  creator_handle: string;
  display_name: string | null;
  ownership: SocialLinkOwnership;
  default_trust_tier: SocialLinkTrustTier;
  platforms: SocialLinkPlatform[];
  profile_urls: Record<string, string>;
  cities: string[];
};

export type CanonicalPackPolicy = {
  zero_paid_ads: true;
  quarantine_excluded_from_public: true;
  external_copyright_mode: "facts_and_attribution_only";
  non_mainland_gcj02_strictly_null: true;
};

export type CanonicalSocialPlacePack = {
  schema_version: string;
  pack_version: string;
  generated_at: string;
  policy: CanonicalPackPolicy;
  creators: PackCreatorMetadata[];
  places: CanonicalPlace[];
  social_links: PlaceSocialLink[];
};

export type CanonicalPlaceWithSocialLinks = CanonicalPlace & {
  social_links: PublicPlaceSocialLink[];
};

export type CreatorCatalogItem = {
  creator_id: string;
  creator_handle: string;
  display_name: string | null;
  ownership: SocialLinkOwnership;
  default_trust_tier: PublicTrustTier;
  platforms: SocialLinkPlatform[];
  profile_urls: Record<string, string>;
  cities: string[];
  verified_place_count: number;
  verified_link_count: number;
};

export type CanonicalPlaceListQuery = {
  creator?: string;
  city?: string;
  jurisdiction?: RegionJurisdiction;
  category?: CanonicalPlaceCategory;
  q?: string;
  bbox?: BoundingBox;
  socialOnly?: boolean;
  googlePlaceId?: string;
  amapId?: string;
  appleMuid?: string;
  limit?: number;
  offset?: number;
};

export type CanonicalPlaceMatchQuery = {
  savvyPlaceId?: string;
  googlePlaceId?: string;
  amapId?: string;
  appleMuid?: string;
  name?: string;
  city?: string;
  address?: string;
  creator?: string;
};

export type CanonicalPlacesSourceKind = "postgres" | "pack_file";

export type CanonicalPlacesListResponse = {
  schema_version: typeof CANONICAL_SCHEMA_VERSION;
  pack_version: string;
  source: CanonicalPlacesSourceKind;
  policy: CanonicalPackPolicy;
  filters: {
    creator: string | null;
    city: string | null;
    jurisdiction: RegionJurisdiction | null;
    category: CanonicalPlaceCategory | null;
    q: string | null;
    bbox?: string | null;
    social_only?: boolean;
  };
  creators: CreatorCatalogItem[];
  total: number;
  offset?: number;
  has_more?: boolean;
  next_offset?: number | null;
  places: CanonicalPlaceWithSocialLinks[];
};

export type CanonicalPlaceDetailResponse = {
  schema_version: typeof CANONICAL_SCHEMA_VERSION;
  pack_version: string;
  source: CanonicalPlacesSourceKind;
  policy: CanonicalPackPolicy;
  place: CanonicalPlaceWithSocialLinks;
};

export type CanonicalPlaceConsensusResponse = {
  schema_version: typeof CANONICAL_SCHEMA_VERSION;
  pack_version: string;
  source: CanonicalPlacesSourceKind;
  policy: CanonicalPackPolicy;
  savvy_place_id: string;
  canonical_name: string;
  region_jurisdiction: RegionJurisdiction;
  canonical_wgs84: Coordinate;
  display_gcj02: Coordinate | null;
  coord_precision: CoordPrecision;
  external_refs: ExternalRefs;
  inbound_china_kit: InboundChinaKit | null;
  unbiased_consensus: UnbiasedConsensus;
  social_links: PublicPlaceSocialLink[];
};

export type CanonicalCreatorsResponse = {
  schema_version: typeof CANONICAL_SCHEMA_VERSION;
  pack_version: string;
  source: CanonicalPlacesSourceKind;
  policy: CanonicalPackPolicy;
  creators: CreatorCatalogItem[];
};

export type CanonicalImportReport = {
  pack_version: string;
  places_upserted: number;
  aliases_upserted: number;
  verified_links_upserted: number;
  quarantined_links_upserted: number;
};

export interface CanonicalSocialPlacesStore {
  listPlaces(query: CanonicalPlaceListQuery): Promise<CanonicalPlacesListResponse>;
  getPlace(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceDetailResponse | undefined>;
  getConsensus(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceConsensusResponse | undefined>;
  matchPlace(
    query: CanonicalPlaceMatchQuery,
  ): Promise<CanonicalPlaceDetailResponse | undefined>;
  listCreators(): Promise<CanonicalCreatorsResponse>;
}

export class CanonicalSocialPlacesInputError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "CanonicalSocialPlacesInputError";
  }
}

export class CanonicalSocialPlacesUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "CanonicalSocialPlacesUnavailableError";
  }
}

export const PUBLIC_PACK_POLICY: CanonicalPackPolicy = {
  zero_paid_ads: true,
  quarantine_excluded_from_public: true,
  external_copyright_mode: "facts_and_attribution_only",
  non_mainland_gcj02_strictly_null: true,
};

const savvyPlaceIdPattern = /^svp_[a-z0-9]+(?:_[a-z0-9]+)+$/;
const linkIdPattern = /^psl_[a-z0-9]{12,32}$/;
const citySlugPattern = /^[a-z0-9_-]+$/;
const creatorIdPattern = /^[a-z0-9._-]+$/;
const creatorHandlePattern = /^@[A-Za-z0-9._-]+$/;
const httpUrlPattern = /^https?:\/\//i;

const jurisdictionSet = new Set<string>(REGION_JURISDICTIONS);
const categorySet = new Set<string>(CANONICAL_PLACE_CATEGORIES);
const precisionSet = new Set<string>(COORD_PRECISIONS);
const platformSet = new Set<string>(SOCIAL_LINK_PLATFORMS);
const ownershipSet = new Set<string>(SOCIAL_LINK_OWNERSHIPS);
const trustTierSet = new Set<string>(SOCIAL_LINK_TRUST_TIERS);
const relationSet = new Set<string>(SOCIAL_LINK_RELATIONS);
const antiShillFlagSet = new Set<string>(ANTI_SHILL_FLAGS);
const paymentSupportSet = new Set<string>(PAYMENT_SUPPORT_VALUES);
const orderingModeSet = new Set<string>(ORDERING_MODES);
const bookingFrictionSet = new Set<string>(BOOKING_FRICTIONS);

export function isValidSavvyPlaceId(value: string): boolean {
  return savvyPlaceIdPattern.test(value);
}

export function normalizeCreatorFilter(raw: string | undefined | null): string | undefined {
  if (!raw) return undefined;
  const cleaned = raw.trim().replace(/^@+/, "").toLowerCase();
  if (!cleaned) return undefined;
  if (!creatorIdPattern.test(cleaned) || cleaned.length > 64) {
    throw new CanonicalSocialPlacesInputError("Invalid creator filter");
  }
  return cleaned;
}

export function creatorMatchesFilter(
  creatorId: string,
  creatorHandle: string,
  normalizedFilter: string,
): boolean {
  const id = creatorId.trim().toLowerCase();
  const handle = creatorHandle.trim().replace(/^@+/, "").toLowerCase();
  const filterBare = normalizedFilter.replace(/_+$/, "");
  const idBare = id.replace(/_+$/, "");
  const handleBare = handle.replace(/_+$/, "");
  return (
    id === normalizedFilter ||
    handle === normalizedFilter ||
    (filterBare.length > 0 && (idBare === filterBare || handleBare === filterBare))
  );
}

export function normalizePlaceMatchText(value: string): string {
  return value
    .toLowerCase()
    .normalize("NFKC")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .replace(/\s+/g, " ")
    .trim();
}

export function isPublicVerifiedLink(link: PlaceSocialLink): link is PublicPlaceSocialLink {
  if (link.trust_tier === "quarantine") return false;
  if (link.trust_tier !== "verified_creator" && link.trust_tier !== "verified_viral") return false;
  if (link.anti_shill_flags.length > 0) return false;
  if (link.ownership !== "owned") {
    if (!link.attribution_required || link.media_rehosted) return false;
    if (link.evidence_quote.length > 160) return false;
  }
  return true;
}

export function filterPublicSocialLinks(
  links: readonly PlaceSocialLink[],
  creatorFilter?: string,
): PublicPlaceSocialLink[] {
  const filtered: PublicPlaceSocialLink[] = [];
  for (const link of links) {
    if (!isPublicVerifiedLink(link)) continue;
    if (
      creatorFilter &&
      !creatorMatchesFilter(link.creator_id, link.creator_handle, creatorFilter)
    ) {
      continue;
    }
    filtered.push(link);
  }
  return filtered.sort(compareSocialLinks);
}

export function compareSocialLinks(
  left: PlaceSocialLink,
  right: PlaceSocialLink,
): number {
  const tierRank = (tier: SocialLinkTrustTier) =>
    tier === "verified_creator" ? 0 : tier === "verified_viral" ? 1 : 2;
  const ownershipRank = (ownership: SocialLinkOwnership) =>
    ownership === "owned" ? 0 : ownership === "external_public" ? 1 : 2;
  return (
    tierRank(left.trust_tier) - tierRank(right.trust_tier) ||
    ownershipRank(left.ownership) - ownershipRank(right.ownership) ||
    right.freshness_weight - left.freshness_weight ||
    right.published_at.localeCompare(left.published_at) ||
    left.link_id.localeCompare(right.link_id)
  );
}

export function parseCanonicalSocialPlacePack(raw: unknown): CanonicalSocialPlacePack {
  const root = expectRecord(raw, "pack");
  const schemaVersion = expectNonEmptyString(root.schema_version, "schema_version", 32);
  const packVersion = expectNonEmptyString(root.pack_version, "pack_version", 64);
  const generatedAt = expectIsoTimestamp(root.generated_at, "generated_at");

  const placesRaw = Array.isArray(root.places) ? root.places : null;
  const linksRaw = Array.isArray(root.social_links) ? root.social_links : null;
  if (!placesRaw || !linksRaw) {
    throw new CanonicalSocialPlacesInputError("Pack must contain places and social_links arrays");
  }

  const seenPlaceIds = new Set<string>();
  const places: CanonicalPlace[] = [];
  for (const entry of placesRaw) {
    const place = parseCanonicalPlace(entry);
    if (seenPlaceIds.has(place.savvy_place_id)) {
      throw new CanonicalSocialPlacesInputError(
        `Duplicate savvy_place_id in pack: ${place.savvy_place_id}`,
      );
    }
    seenPlaceIds.add(place.savvy_place_id);
    places.push(place);
  }

  const seenLinkIds = new Set<string>();
  const socialLinks: PlaceSocialLink[] = [];
  for (const entry of linksRaw) {
    const link = parsePlaceSocialLink(entry);
    if (seenLinkIds.has(link.link_id)) {
      throw new CanonicalSocialPlacesInputError(`Duplicate link_id in pack: ${link.link_id}`);
    }
    seenLinkIds.add(link.link_id);
    socialLinks.push(link);
  }

  const creators: PackCreatorMetadata[] = Array.isArray(root.creators)
    ? root.creators.map(parsePackCreatorMetadata)
    : [];

  return {
    schema_version: schemaVersion,
    pack_version: packVersion,
    generated_at: generatedAt,
    policy: PUBLIC_PACK_POLICY,
    creators,
    places,
    social_links: socialLinks,
  };
}

export function parseCanonicalPlace(raw: unknown): CanonicalPlace {
  const obj = expectRecord(raw, "canonical_place");
  const savvyPlaceId = expectNonEmptyString(obj.savvy_place_id, "savvy_place_id", 160);
  if (!savvyPlaceIdPattern.test(savvyPlaceId)) {
    throw new CanonicalSocialPlacesInputError(`Invalid savvy_place_id: ${savvyPlaceId}`);
  }
  const canonicalName = expectNonEmptyString(obj.canonical_name, "canonical_name", 240);
  const category = expectEnum(
    obj.category,
    categorySet,
    "category",
  ) as CanonicalPlaceCategory;
  const city = expectNonEmptyString(obj.city, "city", 80).toLowerCase();
  if (!citySlugPattern.test(city)) {
    throw new CanonicalSocialPlacesInputError(`Invalid city slug: ${city}`);
  }
  const regionJurisdiction = expectEnum(
    obj.region_jurisdiction,
    jurisdictionSet,
    "region_jurisdiction",
  ) as RegionJurisdiction;
  const canonicalWgs84 = parseCoordinate(obj.canonical_wgs84, "canonical_wgs84");
  const rawDisplayGcj02 =
    obj.display_gcj02 === null || obj.display_gcj02 === undefined
      ? null
      : parseCoordinate(obj.display_gcj02, "display_gcj02");

  if (regionJurisdiction === "CN_MAINLAND" && rawDisplayGcj02 === null) {
    throw new CanonicalSocialPlacesInputError(
      `CN_MAINLAND place ${savvyPlaceId} requires display_gcj02`,
    );
  }
  if (regionJurisdiction !== "CN_MAINLAND" && rawDisplayGcj02 !== null) {
    throw new CanonicalSocialPlacesInputError(
      `Non-mainland place ${savvyPlaceId} (${regionJurisdiction}) must have display_gcj02 = null`,
    );
  }

  const coordPrecision = expectEnum(
    obj.coord_precision,
    precisionSet,
    "coord_precision",
  ) as CoordPrecision;

  const externalRefs = parseExternalRefs(obj.external_refs);

  const inboundChinaKit =
    obj.inbound_china_kit === null || obj.inbound_china_kit === undefined
      ? null
      : parseInboundChinaKit(obj.inbound_china_kit);

  if (regionJurisdiction === "CN_MAINLAND" && inboundChinaKit === null) {
    throw new CanonicalSocialPlacesInputError(
      `CN_MAINLAND place ${savvyPlaceId} requires inbound_china_kit`,
    );
  }
  if (regionJurisdiction !== "CN_MAINLAND" && inboundChinaKit !== null) {
    throw new CanonicalSocialPlacesInputError(
      `Non-mainland place ${savvyPlaceId} (${regionJurisdiction}) must have inbound_china_kit = null`,
    );
  }

  const localizedObj =
    obj.localized_names && typeof obj.localized_names === "object" && !Array.isArray(obj.localized_names)
      ? (obj.localized_names as Record<string, unknown>)
      : {};
  const localizedNames: LocalizedNames = {
    zh_hant: optionalNullableString(localizedObj.zh_hant, 240),
    zh_hans: optionalNullableString(localizedObj.zh_hans, 240),
    en: optionalNullableString(localizedObj.en, 240),
  };

  const aliases = uniqueNonEmptyStrings(
    Array.isArray(obj.aliases) ? obj.aliases : [],
    240,
  );

  const unbiasedConsensus = parseUnbiasedConsensus(obj.unbiased_consensus);
  const placeInfo = parseOptionalPlaceInfo(obj.place_info);
  const coverImage = parseOptionalCoverImage(obj.cover_image);
  const packVersion = expectNonEmptyString(obj.pack_version, "pack_version", 64);
  const updatedAt = expectIsoTimestamp(obj.updated_at, "updated_at");

  return {
    savvy_place_id: savvyPlaceId,
    canonical_name: canonicalName,
    localized_names: localizedNames,
    aliases,
    category,
    amap_type_code: optionalNullableString(obj.amap_type_code, 32),
    city,
    district: optionalNullableString(obj.district, 120),
    address: optionalNullableString(obj.address, 400),
    nearest_transit: optionalNullableString(obj.nearest_transit, 240),
    region_jurisdiction: regionJurisdiction,
    canonical_wgs84: canonicalWgs84,
    display_gcj02: regionJurisdiction === "CN_MAINLAND" ? rawDisplayGcj02 : null,
    coord_precision: coordPrecision,
    external_refs: externalRefs,
    inbound_china_kit: regionJurisdiction === "CN_MAINLAND" ? inboundChinaKit : null,
    unbiased_consensus: unbiasedConsensus,
    ...(placeInfo ? { place_info: placeInfo } : {}),
    ...(coverImage ? { cover_image: coverImage } : {}),
    pack_version: packVersion,
    updated_at: updatedAt,
  };
}

export function parsePlaceSocialLink(raw: unknown): PlaceSocialLink {
  const obj = expectRecord(raw, "place_social_link");
  const linkId = expectNonEmptyString(obj.link_id, "link_id", 64);
  if (!linkIdPattern.test(linkId)) {
    throw new CanonicalSocialPlacesInputError(`Invalid link_id: ${linkId}`);
  }
  const savvyPlaceId = expectNonEmptyString(obj.savvy_place_id, "savvy_place_id", 160);
  if (!savvyPlaceIdPattern.test(savvyPlaceId)) {
    throw new CanonicalSocialPlacesInputError(`Invalid savvy_place_id: ${savvyPlaceId}`);
  }
  const canonicalUrl = expectNonEmptyString(obj.canonical_url, "canonical_url", 2048);
  if (!httpUrlPattern.test(canonicalUrl)) {
    throw new CanonicalSocialPlacesInputError(`Invalid canonical_url: ${canonicalUrl}`);
  }
  const platform = expectEnum(
    obj.platform,
    platformSet,
    "platform",
  ) as SocialLinkPlatform;
  const creatorHandle = expectNonEmptyString(obj.creator_handle, "creator_handle", 80);
  if (!creatorHandlePattern.test(creatorHandle)) {
    throw new CanonicalSocialPlacesInputError(`Invalid creator_handle: ${creatorHandle}`);
  }
  const derivedCreatorId = creatorHandle.slice(1).toLowerCase();
  const creatorId =
    obj.creator_id !== undefined && obj.creator_id !== null
      ? expectNonEmptyString(obj.creator_id, "creator_id", 80).toLowerCase()
      : derivedCreatorId;
  if (!creatorIdPattern.test(creatorId)) {
    throw new CanonicalSocialPlacesInputError(`Invalid creator_id: ${creatorId}`);
  }
  const ownership = expectEnum(
    obj.ownership,
    ownershipSet,
    "ownership",
  ) as SocialLinkOwnership;
  const antiShillFlags = parseAntiShillFlags(obj.anti_shill_flags);
  const rawTrustTier = expectEnum(
    obj.trust_tier,
    trustTierSet,
    "trust_tier",
  ) as SocialLinkTrustTier;
  // Defense in depth: any non-empty anti_shill_flags forces quarantine.
  const trustTier: SocialLinkTrustTier =
    antiShillFlags.length > 0 ? "quarantine" : rawTrustTier;
  const relation = expectEnum(
    obj.relation,
    relationSet,
    "relation",
  ) as SocialLinkRelation;
  const viralitySignals = parseViralitySignals(obj.virality_signals);
  const evidenceQuote = expectNonEmptyString(obj.evidence_quote, "evidence_quote", 220);
  const attributionRequired =
    obj.attribution_required !== undefined
      ? Boolean(obj.attribution_required)
      : ownership !== "owned";
  const mediaRehosted =
    obj.media_rehosted !== undefined ? Boolean(obj.media_rehosted) : false;

  if (ownership !== "owned") {
    if (!attributionRequired) {
      throw new CanonicalSocialPlacesInputError(
        `External social link ${linkId} must set attribution_required=true`,
      );
    }
    if (mediaRehosted) {
      throw new CanonicalSocialPlacesInputError(
        `External social link ${linkId} must set media_rehosted=false`,
      );
    }
    if (evidenceQuote.length > 160) {
      throw new CanonicalSocialPlacesInputError(
        `External social link ${linkId} evidence_quote exceeds 160 chars`,
      );
    }
  }

  const extractedFacts = parseExtractedFacts(obj.extracted_facts);
  const publishedAt = expectIsoTimestamp(obj.published_at, "published_at");
  const freshnessWeight =
    typeof obj.freshness_weight === "number" &&
    Number.isFinite(obj.freshness_weight) &&
    obj.freshness_weight >= 0 &&
    obj.freshness_weight <= 1
      ? obj.freshness_weight
      : 1;

  return {
    link_id: linkId,
    savvy_place_id: savvyPlaceId,
    canonical_url: canonicalUrl,
    platform,
    creator_id: creatorId,
    creator_handle: creatorHandle,
    creator_display_name: optionalNullableString(obj.creator_display_name, 120),
    ownership,
    trust_tier: trustTier,
    relation,
    anti_shill_flags: antiShillFlags,
    virality_signals: viralitySignals,
    evidence_quote: evidenceQuote,
    extracted_facts: extractedFacts,
    source_title: optionalNullableString(obj.source_title, 240),
    published_at: publishedAt,
    freshness_weight: freshnessWeight,
    attribution_required: attributionRequired,
    media_rehosted: mediaRehosted,
  };
}

function buildPublicPlacePayload(
  place: CanonicalPlace,
  allLinksForPlace: readonly PlaceSocialLink[],
  creatorFilter?: string,
): CanonicalPlaceWithSocialLinks {
  const allPublicLinks = filterPublicSocialLinks(allLinksForPlace);
  const visibleLinks = creatorFilter
    ? filterPublicSocialLinks(allPublicLinks, creatorFilter)
    : allPublicLinks;
  const quarantinedFromLinks = allLinksForPlace.filter(
    (link) => !isPublicVerifiedLink(link),
  ).length;
  const quarantinedCount = Math.max(
    place.unbiased_consensus.anti_ad_badge.quarantined_count,
    quarantinedFromLinks,
  );

  // Preserve full place consensus while guaranteeing anti-ad counts and zero_paid_ads stay honest.
  const consensus: UnbiasedConsensus = {
    ...place.unbiased_consensus,
    source_count:
      allPublicLinks.length > 0
        ? allPublicLinks.length
        : place.unbiased_consensus.source_count,
    creator_count:
      allPublicLinks.length > 0
        ? new Set(allPublicLinks.map((link) => link.creator_id)).size
        : place.unbiased_consensus.creator_count,
    platform_breakdown:
      allPublicLinks.length > 0
        ? buildPlatformBreakdown(allPublicLinks)
        : place.unbiased_consensus.platform_breakdown,
    anti_ad_badge: {
      ...place.unbiased_consensus.anti_ad_badge,
      zero_paid_ads: true,
      quarantined_count: quarantinedCount,
      verified_source_count:
        allPublicLinks.length > 0
          ? allPublicLinks.length
          : place.unbiased_consensus.anti_ad_badge.verified_source_count,
    },
  };

  return {
    ...place,
    display_gcj02:
      place.region_jurisdiction === "CN_MAINLAND" ? place.display_gcj02 : null,
    inbound_china_kit:
      place.region_jurisdiction === "CN_MAINLAND" ? place.inbound_china_kit : null,
    unbiased_consensus: consensus,
    social_links: visibleLinks,
  };
}

function buildCreatorsCatalog(
  places: readonly CanonicalPlace[],
  links: readonly PlaceSocialLink[],
  packCreators: readonly PackCreatorMetadata[],
): CreatorCatalogItem[] {
  const placeCityById = new Map<string, string>();
  for (const place of places) {
    placeCityById.set(place.savvy_place_id, place.city);
  }

  const publicLinks = filterPublicSocialLinks(links);
  const byCreatorId = new Map<
    string,
    {
      meta?: PackCreatorMetadata;
      handle: string;
      displayName: string | null;
      ownership: SocialLinkOwnership;
      trustTier: PublicTrustTier;
      platforms: Set<SocialLinkPlatform>;
      cities: Set<string>;
      placeIds: Set<string>;
      linkCount: number;
    }
  >();

  for (const meta of packCreators) {
    if (meta.default_trust_tier === "quarantine") continue;
    byCreatorId.set(meta.creator_id, {
      meta,
      handle: meta.creator_handle,
      displayName: meta.display_name,
      ownership: meta.ownership,
      trustTier: meta.default_trust_tier,
      platforms: new Set(meta.platforms),
      cities: new Set(meta.cities),
      placeIds: new Set(),
      linkCount: 0,
    });
  }

  for (const link of publicLinks) {
    let entry = byCreatorId.get(link.creator_id);
    if (!entry) {
      entry = {
        handle: link.creator_handle,
        displayName: link.creator_display_name,
        ownership: link.ownership,
        trustTier: link.trust_tier,
        platforms: new Set<SocialLinkPlatform>(),
        cities: new Set<string>(),
        placeIds: new Set<string>(),
        linkCount: 0,
      };
      byCreatorId.set(link.creator_id, entry);
    }
    entry.platforms.add(link.platform);
    const city = placeCityById.get(link.savvy_place_id);
    if (city) entry.cities.add(city);
    entry.placeIds.add(link.savvy_place_id);
    entry.linkCount += 1;
    if (!entry.displayName && link.creator_display_name) {
      entry.displayName = link.creator_display_name;
    }
  }

  return [...byCreatorId.entries()]
    .map(([creatorId, entry]): CreatorCatalogItem => ({
      creator_id: creatorId,
      creator_handle: entry.handle,
      display_name: entry.displayName,
      ownership: entry.ownership,
      default_trust_tier: entry.trustTier,
      platforms: [...entry.platforms].sort(),
      profile_urls: entry.meta?.profile_urls ?? {},
      cities: [...entry.cities].sort(),
      verified_place_count: entry.placeIds.size,
      verified_link_count: entry.linkCount,
    }))
    .sort((left, right) => {
      const rank = (item: CreatorCatalogItem) =>
        item.ownership === "owned" ? 0 : item.ownership === "external_public" ? 1 : 2;
      return (
        rank(left) - rank(right) ||
        right.verified_place_count - left.verified_place_count ||
        left.creator_id.localeCompare(right.creator_id)
      );
    });
}

function buildConsensusResponse(
  detail: CanonicalPlaceDetailResponse,
): CanonicalPlaceConsensusResponse {
  const { place } = detail;
  return {
    schema_version: detail.schema_version,
    pack_version: detail.pack_version,
    source: detail.source,
    policy: detail.policy,
    savvy_place_id: place.savvy_place_id,
    canonical_name: place.canonical_name,
    region_jurisdiction: place.region_jurisdiction,
    canonical_wgs84: place.canonical_wgs84,
    display_gcj02: place.display_gcj02,
    coord_precision: place.coord_precision,
    external_refs: place.external_refs,
    inbound_china_kit: place.inbound_china_kit,
    unbiased_consensus: place.unbiased_consensus,
    social_links: place.social_links,
  };
}

function matchesSearchText(place: CanonicalPlace, normalizedQuery: string): boolean {
  const haystacks = [
    place.canonical_name,
    place.localized_names.zh_hant ?? "",
    place.localized_names.zh_hans ?? "",
    place.localized_names.en ?? "",
    ...place.aliases,
    place.city,
    place.district ?? "",
    place.address ?? "",
    place.nearest_transit ?? "",
  ].map(normalizePlaceMatchText);
  return haystacks.some((value) => value.includes(normalizedQuery));
}

function matchPlaceFromList(
  places: readonly CanonicalPlace[],
  query: CanonicalPlaceMatchQuery,
): CanonicalPlace | undefined {
  if (query.savvyPlaceId) {
    const exact = places.find((place) => place.savvy_place_id === query.savvyPlaceId);
    if (exact) return exact;
  }
  if (query.googlePlaceId) {
    const exact = places.find(
      (place) => place.external_refs.google_place_id === query.googlePlaceId,
    );
    if (exact) return exact;
  }
  if (query.amapId) {
    const exact = places.find((place) => place.external_refs.amap_id === query.amapId);
    if (exact) return exact;
  }
  if (query.appleMuid) {
    const exact = places.find((place) => place.external_refs.apple_muid === query.appleMuid);
    if (exact) return exact;
  }

  const normalizedName = query.name ? normalizePlaceMatchText(query.name) : "";
  if (normalizedName.length < 2) return undefined;
  const normalizedCity = query.city?.trim().toLowerCase();

  const candidates = normalizedCity
    ? places.filter((place) => place.city === normalizedCity)
    : places;

  const exactNameMatch = candidates.find((place) => {
    const names = [
      place.canonical_name,
      place.localized_names.zh_hant ?? "",
      place.localized_names.zh_hans ?? "",
      place.localized_names.en ?? "",
      ...place.aliases,
    ].map(normalizePlaceMatchText);
    return names.includes(normalizedName);
  });
  if (exactNameMatch) return exactNameMatch;

  return candidates.find((place) => {
    const names = [
      place.canonical_name,
      place.localized_names.zh_hant ?? "",
      place.localized_names.zh_hans ?? "",
      place.localized_names.en ?? "",
      ...place.aliases,
    ]
      .map(normalizePlaceMatchText)
      .filter((value) => value.length >= 2);
    return names.some(
      (name) => name.includes(normalizedName) || normalizedName.includes(name),
    );
  });
}

export class FileCanonicalSocialPlacesStore implements CanonicalSocialPlacesStore {
  private cachedMtimeMs: number | undefined;
  private cachedPack: CanonicalSocialPlacePack | undefined;

  constructor(private readonly filePath: string) {}

  private async loadPack(): Promise<CanonicalSocialPlacePack> {
    let fileStat;
    try {
      fileStat = await stat(this.filePath);
    } catch {
      throw new CanonicalSocialPlacesUnavailableError(
        `Canonical social place pack file not found: ${this.filePath}`,
      );
    }
    if (this.cachedPack && this.cachedMtimeMs === fileStat.mtimeMs) {
      return this.cachedPack;
    }
    const text = await readFile(this.filePath, "utf8");
    const parsed = parseCanonicalSocialPlacePack(JSON.parse(text));
    this.cachedPack = parsed;
    this.cachedMtimeMs = fileStat.mtimeMs;
    return parsed;
  }

  async listPlaces(query: CanonicalPlaceListQuery): Promise<CanonicalPlacesListResponse> {
    const pack = await this.loadPack();
    const creator = normalizeCreatorFilter(query.creator);
    const city = normalizeOptionalSlug(query.city, "city");
    const jurisdiction = normalizeOptionalJurisdiction(query.jurisdiction);
    const category = normalizeOptionalCategory(query.category);
    const q = normalizeOptionalSearch(query.q);
    const bbox = normalizeOptionalBbox(query.bbox);
    const socialOnly = Boolean(query.socialOnly);
    const limit = normalizeLimit(query.limit);
    const offset = normalizeOffset(query.offset);

    const linksByPlace = groupLinksByPlace(pack.social_links);
    const matched: CanonicalPlaceWithSocialLinks[] = [];

    for (const place of pack.places) {
      if (city && place.city !== city) continue;
      if (jurisdiction && place.region_jurisdiction !== jurisdiction) continue;
      if (category && place.category !== category) continue;
      if (
        bbox &&
        (place.canonical_wgs84.lat < bbox.minLat ||
          place.canonical_wgs84.lat > bbox.maxLat ||
          place.canonical_wgs84.lng < bbox.minLng ||
          place.canonical_wgs84.lng > bbox.maxLng)
      ) {
        continue;
      }
      if (
        query.googlePlaceId &&
        place.external_refs.google_place_id !== query.googlePlaceId.trim()
      ) {
        continue;
      }
      if (query.amapId && place.external_refs.amap_id !== query.amapId.trim()) {
        continue;
      }
      if (query.appleMuid && place.external_refs.apple_muid !== query.appleMuid.trim()) {
        continue;
      }
      if (q && !matchesSearchText(place, normalizePlaceMatchText(q))) continue;

      const placeLinks = linksByPlace.get(place.savvy_place_id) ?? [];
      const payload = buildPublicPlacePayload(place, placeLinks, creator);
      if (socialOnly && payload.social_links.length === 0) continue;
      if (creator && payload.social_links.length === 0) continue;
      matched.push(payload);
    }

    matched.sort(compareCanonicalPlaces);
    const page = matched.slice(offset, offset + limit);
    const hasMore = offset + page.length < matched.length;

    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: pack.pack_version,
      source: "pack_file",
      policy: PUBLIC_PACK_POLICY,
      filters: {
        creator: creator ?? null,
        city: city ?? null,
        jurisdiction: jurisdiction ?? null,
        category: category ?? null,
        q: q ?? null,
        ...(bbox ? { bbox: formatBbox(bbox) } : {}),
        ...(socialOnly ? { social_only: true } : {}),
      },
      creators: buildCreatorsCatalog(pack.places, pack.social_links, pack.creators),
      total: matched.length,
      offset,
      has_more: hasMore,
      next_offset: hasMore ? offset + page.length : null,
      places: page,
    };
  }

  async getPlace(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    if (!savvyPlaceIdPattern.test(savvyPlaceId)) {
      throw new CanonicalSocialPlacesInputError("Invalid savvy_place_id");
    }
    const creator = normalizeCreatorFilter(creatorFilter);
    const pack = await this.loadPack();
    const place = pack.places.find((entry) => entry.savvy_place_id === savvyPlaceId);
    if (!place) return undefined;
    const linksForPlace = pack.social_links.filter(
      (link) => link.savvy_place_id === savvyPlaceId,
    );
    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: pack.pack_version,
      source: "pack_file",
      policy: PUBLIC_PACK_POLICY,
      place: buildPublicPlacePayload(place, linksForPlace, creator),
    };
  }

  async getConsensus(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceConsensusResponse | undefined> {
    const detail = await this.getPlace(savvyPlaceId, creatorFilter);
    return detail ? buildConsensusResponse(detail) : undefined;
  }

  async matchPlace(
    query: CanonicalPlaceMatchQuery,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    const creator = normalizeCreatorFilter(query.creator);
    const pack = await this.loadPack();
    const matched = matchPlaceFromList(pack.places, query);
    if (!matched) return undefined;
    const linksForPlace = pack.social_links.filter(
      (link) => link.savvy_place_id === matched.savvy_place_id,
    );
    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: pack.pack_version,
      source: "pack_file",
      policy: PUBLIC_PACK_POLICY,
      place: buildPublicPlacePayload(matched, linksForPlace, creator),
    };
  }

  async listCreators(): Promise<CanonicalCreatorsResponse> {
    const pack = await this.loadPack();
    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: pack.pack_version,
      source: "pack_file",
      policy: PUBLIC_PACK_POLICY,
      creators: buildCreatorsCatalog(pack.places, pack.social_links, pack.creators),
    };
  }
}

type Queryable = Pick<Pool, "query">;
type TransactionalPool = Pick<Pool, "query" | "connect">;

export class PgCanonicalSocialPlacesStore implements CanonicalSocialPlacesStore {
  constructor(private readonly db: Queryable) {}

  async importPack(
    pool: TransactionalPool,
    pack: CanonicalSocialPlacePack,
  ): Promise<CanonicalImportReport> {
    const client: PoolClient = await pool.connect();
    let aliasesUpserted = 0;
    let verifiedLinksUpserted = 0;
    let quarantinedLinksUpserted = 0;

    const PLACE_BATCH_SIZE = 250;
    const LINK_BATCH_SIZE = 250;
    const ALIAS_BATCH_SIZE = 500;

    try {
      await client.query("begin");

      // 1. Batched upsert of canonical_places (250 rows per query -> ~100x faster for 50K rows)
      for (let i = 0; i < pack.places.length; i += PLACE_BATCH_SIZE) {
        const chunk = pack.places.slice(i, i + PLACE_BATCH_SIZE);
        const values: unknown[] = [];
        const tuples: string[] = [];
        const colsPerRow = 22;

        for (let rowIdx = 0; rowIdx < chunk.length; rowIdx += 1) {
          const place = chunk[rowIdx]!;
          const base = rowIdx * colsPerRow;
          tuples.push(
            `($${base + 1}, $${base + 2}, $${base + 3}::jsonb, $${base + 4}, $${base + 5}, ` +
              `$${base + 6}, $${base + 7}, $${base + 8}, $${base + 9}, $${base + 10}, ` +
              `$${base + 11}, $${base + 12}, $${base + 13}, $${base + 14}, $${base + 15}, ` +
              `$${base + 16}::jsonb, $${base + 17}::jsonb, $${base + 18}::jsonb, ` +
              `$${base + 19}::jsonb, $${base + 20}::jsonb, $${base + 21}, $${base + 22})`,
          );
          values.push(
            place.savvy_place_id,
            place.canonical_name,
            JSON.stringify(place.localized_names),
            place.category,
            place.amap_type_code,
            place.city,
            place.district,
            place.address,
            place.nearest_transit,
            place.region_jurisdiction,
            place.canonical_wgs84.lat,
            place.canonical_wgs84.lng,
            place.region_jurisdiction === "CN_MAINLAND" ? place.display_gcj02?.lat ?? null : null,
            place.region_jurisdiction === "CN_MAINLAND" ? place.display_gcj02?.lng ?? null : null,
            place.coord_precision,
            JSON.stringify(place.external_refs),
            place.region_jurisdiction === "CN_MAINLAND" && place.inbound_china_kit
              ? JSON.stringify(place.inbound_china_kit)
              : null,
            JSON.stringify(place.unbiased_consensus),
            place.place_info ? JSON.stringify(place.place_info) : null,
            place.cover_image ? JSON.stringify(place.cover_image) : null,
            place.pack_version,
            place.updated_at,
          );
        }

        await client.query(
          `insert into canonical_places (
             savvy_place_id,
             canonical_name,
             localized_names,
             category,
             amap_type_code,
             city,
             district,
             address,
             nearest_transit,
             region_jurisdiction,
             wgs84_lat,
             wgs84_lng,
             gcj02_lat,
             gcj02_lng,
             coord_precision,
             external_refs,
             inbound_china_kit,
             unbiased_consensus,
             place_info,
             cover_image,
             pack_version,
             updated_at
           ) values ${tuples.join(", ")}
           on conflict (savvy_place_id) do update set
             canonical_name = excluded.canonical_name,
             localized_names = excluded.localized_names,
             category = excluded.category,
             amap_type_code = excluded.amap_type_code,
             city = excluded.city,
             district = excluded.district,
             address = excluded.address,
             nearest_transit = excluded.nearest_transit,
             region_jurisdiction = excluded.region_jurisdiction,
             wgs84_lat = excluded.wgs84_lat,
             wgs84_lng = excluded.wgs84_lng,
             gcj02_lat = excluded.gcj02_lat,
             gcj02_lng = excluded.gcj02_lng,
             coord_precision = excluded.coord_precision,
             external_refs = excluded.external_refs,
             inbound_china_kit = excluded.inbound_china_kit,
             unbiased_consensus = excluded.unbiased_consensus,
             place_info = excluded.place_info,
             cover_image = excluded.cover_image,
             pack_version = excluded.pack_version,
             updated_at = excluded.updated_at`,
          values,
        );
      }

      // 2. Batched replace of canonical_place_aliases only for places that carry aliases (or had existing ones)
      const aliasRows: Array<[string, string, string]> = [];
      const placesWithAliases: string[] = [];
      for (const place of pack.places) {
        if (place.aliases.length === 0) continue;
        placesWithAliases.push(place.savvy_place_id);
        const normalizedAliases = new Map<string, string>();
        for (const alias of place.aliases) {
          const normalized = normalizePlaceMatchText(alias);
          if (normalized) normalizedAliases.set(normalized, alias);
        }
        for (const [normalizedAlias, alias] of normalizedAliases) {
          aliasRows.push([place.savvy_place_id, alias, normalizedAlias]);
        }
      }
      for (let i = 0; i < placesWithAliases.length; i += ALIAS_BATCH_SIZE) {
        const ids = placesWithAliases.slice(i, i + ALIAS_BATCH_SIZE);
        await client.query(
          "delete from canonical_place_aliases where savvy_place_id = any($1::text[])",
          [ids],
        );
      }
      for (let i = 0; i < aliasRows.length; i += ALIAS_BATCH_SIZE) {
        const chunk = aliasRows.slice(i, i + ALIAS_BATCH_SIZE);
        const values: unknown[] = [];
        const tuples: string[] = [];
        for (let rowIdx = 0; rowIdx < chunk.length; rowIdx += 1) {
          const [pid, alias, norm] = chunk[rowIdx]!;
          const base = rowIdx * 3;
          tuples.push(`($${base + 1}, $${base + 2}, $${base + 3})`);
          values.push(pid, alias, norm);
        }
        await client.query(
          `insert into canonical_place_aliases (
             savvy_place_id,
             alias,
             normalized_alias
           ) values ${tuples.join(", ")}
           on conflict (savvy_place_id, normalized_alias) do update set
             alias = excluded.alias`,
          values,
        );
        aliasesUpserted += chunk.length;
      }

      // 3. Batched upsert of place_social_links
      for (let i = 0; i < pack.social_links.length; i += LINK_BATCH_SIZE) {
        const chunk = pack.social_links.slice(i, i + LINK_BATCH_SIZE);
        const values: unknown[] = [];
        const tuples: string[] = [];
        const colsPerRow = 20;

        for (let rowIdx = 0; rowIdx < chunk.length; rowIdx += 1) {
          const link = chunk[rowIdx]!;
          const effectiveTrustTier: SocialLinkTrustTier =
            link.anti_shill_flags.length > 0 ? "quarantine" : link.trust_tier;
          const base = rowIdx * colsPerRow;
          tuples.push(
            `($${base + 1}, $${base + 2}, $${base + 3}, $${base + 4}, $${base + 5}, ` +
              `$${base + 6}, $${base + 7}, $${base + 8}, $${base + 9}, $${base + 10}, ` +
              `$${base + 11}, $${base + 12}::jsonb, $${base + 13}, $${base + 14}::jsonb, ` +
              `$${base + 15}, $${base + 16}, $${base + 17}, $${base + 18}, $${base + 19}, $${base + 20}, now())`,
          );
          values.push(
            link.link_id,
            link.savvy_place_id,
            link.canonical_url,
            link.platform,
            link.creator_id,
            link.creator_handle,
            link.creator_display_name,
            link.ownership,
            effectiveTrustTier,
            link.relation,
            link.anti_shill_flags,
            JSON.stringify(link.virality_signals),
            link.evidence_quote,
            JSON.stringify(link.extracted_facts),
            link.source_title,
            link.published_at,
            link.freshness_weight,
            link.attribution_required,
            link.media_rehosted,
            pack.pack_version,
          );
          if (effectiveTrustTier === "quarantine") {
            quarantinedLinksUpserted += 1;
          } else {
            verifiedLinksUpserted += 1;
          }
        }

        await client.query(
          `insert into place_social_links (
             link_id,
             savvy_place_id,
             canonical_url,
             platform,
             creator_id,
             creator_handle,
             creator_display_name,
             ownership,
             trust_tier,
             relation,
             anti_shill_flags,
             virality_signals,
             evidence_quote,
             extracted_facts,
             source_title,
             published_at,
             freshness_weight,
             attribution_required,
             media_rehosted,
             pack_version,
             updated_at
           ) values ${tuples.join(", ")}
           on conflict (savvy_place_id, canonical_url) do update set
             link_id = excluded.link_id,
             platform = excluded.platform,
             creator_id = excluded.creator_id,
             creator_handle = excluded.creator_handle,
             creator_display_name = excluded.creator_display_name,
             ownership = excluded.ownership,
             trust_tier = excluded.trust_tier,
             relation = excluded.relation,
             anti_shill_flags = excluded.anti_shill_flags,
             virality_signals = excluded.virality_signals,
             evidence_quote = excluded.evidence_quote,
             extracted_facts = excluded.extracted_facts,
             source_title = excluded.source_title,
             published_at = excluded.published_at,
             freshness_weight = excluded.freshness_weight,
             attribution_required = excluded.attribution_required,
             media_rehosted = excluded.media_rehosted,
             pack_version = excluded.pack_version,
             updated_at = now()`,
          values,
        );
      }

      await client.query("commit");
      return {
        pack_version: pack.pack_version,
        places_upserted: pack.places.length,
        aliases_upserted: aliasesUpserted,
        verified_links_upserted: verifiedLinksUpserted,
        quarantined_links_upserted: quarantinedLinksUpserted,
      };
    } catch (error) {
      await client.query("rollback");
      throw error;
    } finally {
      client.release();
    }
  }

  async hasCanonicalData(): Promise<boolean> {
    const { rows } = await this.db.query("select 1 from canonical_places limit 1");
    return rows.length > 0;
  }

  private async hydratePlacesWithAliasesAndLinks(
    placeRows: Array<Record<string, unknown>>,
    creator?: string,
  ): Promise<CanonicalPlaceWithSocialLinks[]> {
    if (placeRows.length === 0) return [];
    const placeIds = placeRows.map((row) => String(row.savvy_place_id));
    const [aliasesResult, linksResult] = await Promise.all([
      this.db.query(
        `select savvy_place_id, alias
         from canonical_place_aliases
         where savvy_place_id = any($1::text[])
         order by savvy_place_id, normalized_alias`,
        [placeIds],
      ),
      this.db.query(
        `select
           link_id,
           savvy_place_id,
           canonical_url,
           platform,
           creator_id,
           creator_handle,
           creator_display_name,
           ownership,
           trust_tier,
           relation,
           anti_shill_flags,
           virality_signals,
           evidence_quote,
           extracted_facts,
           source_title,
           published_at,
           freshness_weight,
           attribution_required,
           media_rehosted
         from place_social_links
         where savvy_place_id = any($1::text[])
           and trust_tier in ('verified_creator', 'verified_viral')
           and cardinality(anti_shill_flags) = 0
         order by published_at desc, link_id asc`,
        [placeIds],
      ),
    ]);

    const aliasesByPlace = new Map<string, string[]>();
    for (const row of aliasesResult.rows as Array<Record<string, unknown>>) {
      const pid = String(row.savvy_place_id ?? "");
      const alias = String(row.alias ?? "");
      if (!pid || !alias) continue;
      const list = aliasesByPlace.get(pid) ?? [];
      list.push(alias);
      aliasesByPlace.set(pid, list);
    }

    const linksByPlace = groupLinksByPlace(
      (linksResult.rows as Array<Record<string, unknown>>).map(rowToPlaceSocialLink),
    );

    return placeRows.map((row) => {
      const pid = String(row.savvy_place_id);
      const place = rowToCanonicalPlace(row, aliasesByPlace.get(pid) ?? []);
      return buildPublicPlacePayload(place, linksByPlace.get(pid) ?? [], creator);
    });
  }

  async listPlaces(query: CanonicalPlaceListQuery): Promise<CanonicalPlacesListResponse> {
    const creator = normalizeCreatorFilter(query.creator);
    const city = normalizeOptionalSlug(query.city, "city");
    const jurisdiction = normalizeOptionalJurisdiction(query.jurisdiction);
    const category = normalizeOptionalCategory(query.category);
    const q = normalizeOptionalSearch(query.q);
    const bbox = normalizeOptionalBbox(query.bbox);
    const socialOnly = Boolean(query.socialOnly);
    const limit = normalizeLimit(query.limit);
    const offset = normalizeOffset(query.offset);

    const conditions: string[] = [];
    const params: unknown[] = [];
    const addParam = (val: unknown): string => {
      params.push(val);
      return `$${params.length}`;
    };

    if (city) conditions.push(`cp.city = ${addParam(city)}`);
    if (jurisdiction) conditions.push(`cp.region_jurisdiction = ${addParam(jurisdiction)}`);
    if (category) conditions.push(`cp.category = ${addParam(category)}`);
    if (bbox) {
      const pMinLat = addParam(bbox.minLat);
      const pMaxLat = addParam(bbox.maxLat);
      const pMinLng = addParam(bbox.minLng);
      const pMaxLng = addParam(bbox.maxLng);
      conditions.push(
        `cp.wgs84_lat between ${pMinLat} and ${pMaxLat} and cp.wgs84_lng between ${pMinLng} and ${pMaxLng}`,
      );
    }
    if (query.googlePlaceId) {
      conditions.push(`cp.external_refs ->> 'google_place_id' = ${addParam(query.googlePlaceId.trim())}`);
    }
    if (query.amapId) {
      conditions.push(`cp.external_refs ->> 'amap_id' = ${addParam(query.amapId.trim())}`);
    }
    if (query.appleMuid) {
      conditions.push(`cp.external_refs ->> 'apple_muid' = ${addParam(query.appleMuid.trim())}`);
    }
    if (socialOnly) {
      conditions.push(`coalesce((cp.unbiased_consensus ->> 'source_count')::int, 0) > 0`);
    }
    if (creator) {
      const pId = addParam(creator.replace(/^@+/, "").toLowerCase());
      const pHandle = addParam(creator.toLowerCase());
      conditions.push(
        `exists (
           select 1 from place_social_links l
           where l.savvy_place_id = cp.savvy_place_id
             and l.trust_tier in ('verified_creator', 'verified_viral')
             and cardinality(l.anti_shill_flags) = 0
             and (l.creator_id = ${pId} or lower(l.creator_handle) = ${pHandle})
         )`,
      );
    }
    if (q) {
      const pLike = addParam(`%${q}%`);
      conditions.push(
        `(cp.canonical_name ilike ${pLike}
          or coalesce(cp.district, '') ilike ${pLike}
          or coalesce(cp.address, '') ilike ${pLike}
          or coalesce(cp.localized_names ->> 'en', '') ilike ${pLike}
          or coalesce(cp.localized_names ->> 'zh_hans', '') ilike ${pLike}
          or exists (
            select 1 from canonical_place_aliases a
            where a.savvy_place_id = cp.savvy_place_id
              and a.alias ilike ${pLike}
          ))`,
      );
    }

    const whereSql = conditions.length > 0 ? `where ${conditions.join(" and ")}` : "";
    const countParams = [...params];
    const pLimit = addParam(limit);
    const pOffset = addParam(offset);

    const [countRes, pageRes] = await Promise.all([
      this.db.query(
        `select count(*)::int as total from canonical_places cp ${whereSql}`,
        countParams,
      ),
      this.db.query(
        `select
           cp.savvy_place_id,
           cp.canonical_name,
           cp.localized_names,
           cp.category,
           cp.amap_type_code,
           cp.city,
           cp.district,
           cp.address,
           cp.nearest_transit,
           cp.region_jurisdiction,
           cp.wgs84_lat,
           cp.wgs84_lng,
           cp.gcj02_lat,
           cp.gcj02_lng,
           cp.coord_precision,
           cp.external_refs,
           cp.inbound_china_kit,
           cp.unbiased_consensus,
           cp.place_info,
           cp.cover_image,
           cp.pack_version,
           cp.updated_at
         from canonical_places cp
         ${whereSql}
         order by
           coalesce((cp.unbiased_consensus ->> 'creator_count')::int, 0) desc,
           coalesce((cp.unbiased_consensus ->> 'source_count')::int, 0) desc,
           cp.updated_at desc,
           cp.savvy_place_id asc
         limit ${pLimit} offset ${pOffset}`,
        params,
      ),
    ]);

    const placeRows = pageRes.rows as Array<Record<string, unknown>>;
    const total = Number((countRes.rows[0] as Record<string, unknown> | undefined)?.total ?? placeRows.length);
    const places = await this.hydratePlacesWithAliasesAndLinks(placeRows, creator);
    const packVersion = places[0]?.pack_version ?? "db-empty";
    const hasMore = offset + places.length < total;

    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: packVersion,
      source: "postgres",
      policy: PUBLIC_PACK_POLICY,
      filters: {
        creator: creator ?? null,
        city: city ?? null,
        jurisdiction: jurisdiction ?? null,
        category: category ?? null,
        q: q ?? null,
        ...(bbox ? { bbox: formatBbox(bbox) } : {}),
        ...(socialOnly ? { social_only: true } : {}),
      },
      creators: [],
      total,
      offset,
      has_more: hasMore,
      next_offset: hasMore ? offset + places.length : null,
      places,
    };
  }

  async getPlace(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    if (!savvyPlaceIdPattern.test(savvyPlaceId)) {
      throw new CanonicalSocialPlacesInputError("Invalid savvy_place_id");
    }
    const creator = normalizeCreatorFilter(creatorFilter);
    const [placeRes, aliasRes, linksRes] = await Promise.all([
      this.db.query(
        `select
           savvy_place_id,
           canonical_name,
           localized_names,
           category,
           amap_type_code,
           city,
           district,
           address,
           nearest_transit,
           region_jurisdiction,
           wgs84_lat,
           wgs84_lng,
           gcj02_lat,
           gcj02_lng,
           coord_precision,
           external_refs,
           inbound_china_kit,
           unbiased_consensus,
           place_info,
           cover_image,
           pack_version,
           updated_at
         from canonical_places
         where savvy_place_id = $1
         limit 1`,
        [savvyPlaceId],
      ),
      this.db.query(
        `select alias from canonical_place_aliases where savvy_place_id = $1 order by normalized_alias`,
        [savvyPlaceId],
      ),
      this.db.query(
        `select
           link_id,
           savvy_place_id,
           canonical_url,
           platform,
           creator_id,
           creator_handle,
           creator_display_name,
           ownership,
           trust_tier,
           relation,
           anti_shill_flags,
           virality_signals,
           evidence_quote,
           extracted_facts,
           source_title,
           published_at,
           freshness_weight,
           attribution_required,
           media_rehosted
         from place_social_links
         where savvy_place_id = $1
           and trust_tier in ('verified_creator', 'verified_viral')
           and cardinality(anti_shill_flags) = 0
         order by published_at desc, link_id asc`,
        [savvyPlaceId],
      ),
    ]);

    const row = placeRes.rows[0] as Record<string, unknown> | undefined;
    if (!row) return undefined;
    const aliases = (aliasRes.rows as Array<Record<string, unknown>>)
      .map((entry) => String(entry.alias ?? ""))
      .filter(Boolean);
    const place = rowToCanonicalPlace(row, aliases);
    const links = (linksRes.rows as Array<Record<string, unknown>>).map(rowToPlaceSocialLink);

    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: place.pack_version,
      source: "postgres",
      policy: PUBLIC_PACK_POLICY,
      place: buildPublicPlacePayload(place, links, creator),
    };
  }

  async getConsensus(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceConsensusResponse | undefined> {
    const detail = await this.getPlace(savvyPlaceId, creatorFilter);
    return detail ? buildConsensusResponse(detail) : undefined;
  }

  async matchPlace(
    query: CanonicalPlaceMatchQuery,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    if (query.savvyPlaceId?.trim()) {
      return await this.getPlace(query.savvyPlaceId.trim(), query.creator);
    }
    const creator = normalizeCreatorFilter(query.creator);
    const conditions: string[] = [];
    const params: unknown[] = [];
    const addParam = (val: unknown): string => {
      params.push(val);
      return `$${params.length}`;
    };

    if (query.googlePlaceId?.trim()) {
      conditions.push(`cp.external_refs ->> 'google_place_id' = ${addParam(query.googlePlaceId.trim())}`);
    } else if (query.amapId?.trim()) {
      conditions.push(`cp.external_refs ->> 'amap_id' = ${addParam(query.amapId.trim())}`);
    } else if (query.appleMuid?.trim()) {
      conditions.push(`cp.external_refs ->> 'apple_muid' = ${addParam(query.appleMuid.trim())}`);
    } else if (query.name?.trim()) {
      const city = normalizeOptionalSlug(query.city, "city");
      if (city) conditions.push(`cp.city = ${addParam(city)}`);
      const pLike = addParam(`%${query.name.trim()}%`);
      conditions.push(
        `(cp.canonical_name ilike ${pLike}
          or coalesce(cp.localized_names ->> 'en', '') ilike ${pLike}
          or coalesce(cp.localized_names ->> 'zh_hans', '') ilike ${pLike}
          or exists (
            select 1 from canonical_place_aliases a
            where a.savvy_place_id = cp.savvy_place_id and a.alias ilike ${pLike}
          ))`,
      );
    } else {
      return undefined;
    }

    const res = await this.db.query(
      `select
         cp.savvy_place_id,
         cp.canonical_name,
         cp.localized_names,
         cp.category,
         cp.amap_type_code,
         cp.city,
         cp.district,
         cp.address,
         cp.nearest_transit,
         cp.region_jurisdiction,
         cp.wgs84_lat,
         cp.wgs84_lng,
         cp.gcj02_lat,
         cp.gcj02_lng,
         cp.coord_precision,
         cp.external_refs,
         cp.inbound_china_kit,
         cp.unbiased_consensus,
         cp.place_info,
         cp.cover_image,
         cp.pack_version,
         cp.updated_at
       from canonical_places cp
       where ${conditions.join(" and ")}
       order by coalesce((cp.unbiased_consensus ->> 'source_count')::int, 0) desc, cp.savvy_place_id asc
       limit 25`,
      params,
    );
    const hydrated = await this.hydratePlacesWithAliasesAndLinks(
      res.rows as Array<Record<string, unknown>>,
      creator,
    );
    if (hydrated.length === 0) return undefined;
    const best = matchPlaceFromList(hydrated, query) ?? hydrated[0]!;
    const detail = hydrated.find((p) => p.savvy_place_id === best.savvy_place_id) ?? hydrated[0]!;
    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: detail.pack_version,
      source: "postgres",
      policy: PUBLIC_PACK_POLICY,
      place: detail,
    };
  }

  async listCreators(): Promise<CanonicalCreatorsResponse> {
    const [linksRes, versionRes] = await Promise.all([
      this.db.query(
        `select
           l.creator_id,
           max(l.creator_handle) as creator_handle,
           max(l.creator_display_name) as display_name,
           max(l.ownership) as ownership,
           min(l.trust_tier) as default_trust_tier,
           array_agg(distinct l.platform) as platforms,
           array_agg(distinct cp.city) as cities,
           count(distinct l.savvy_place_id)::int as verified_place_count,
           count(*)::int as verified_link_count
         from place_social_links l
         join canonical_places cp on cp.savvy_place_id = l.savvy_place_id
         where l.trust_tier in ('verified_creator', 'verified_viral')
           and cardinality(l.anti_shill_flags) = 0
         group by l.creator_id
         order by count(distinct l.savvy_place_id) desc, l.creator_id asc
         limit 100`,
      ),
      this.db.query(`select pack_version from canonical_places order by updated_at desc limit 1`),
    ]);

    const packVersion = String(
      (versionRes.rows[0] as Record<string, unknown> | undefined)?.pack_version ?? "db-empty",
    );
    const creators: CreatorCatalogItem[] = (linksRes.rows as Array<Record<string, unknown>>).map(
      (row) => ({
        creator_id: String(row.creator_id),
        creator_handle: String(row.creator_handle),
        display_name: row.display_name ? String(row.display_name) : null,
        ownership: String(row.ownership) as SocialLinkOwnership,
        default_trust_tier: (String(row.default_trust_tier) === "verified_creator"
          ? "verified_creator"
          : "verified_viral") as PublicTrustTier,
        platforms: (Array.isArray(row.platforms) ? row.platforms : []).map(String) as SocialLinkPlatform[],
        profile_urls: {},
        cities: (Array.isArray(row.cities) ? row.cities : []).map(String).sort(),
        verified_place_count: Number(row.verified_place_count ?? 0),
        verified_link_count: Number(row.verified_link_count ?? 0),
      }),
    );

    return {
      schema_version: CANONICAL_SCHEMA_VERSION,
      pack_version: packVersion,
      source: "postgres",
      policy: PUBLIC_PACK_POLICY,
      creators,
    };
  }
}

export class HybridCanonicalSocialPlacesStore implements CanonicalSocialPlacesStore {
  constructor(
    private readonly pgStore: PgCanonicalSocialPlacesStore | undefined,
    private readonly fileStore: FileCanonicalSocialPlacesStore | undefined,
  ) {}

  private async runWithFallback<T>(
    pgOp: (store: PgCanonicalSocialPlacesStore) => Promise<T>,
    fileOp: (store: FileCanonicalSocialPlacesStore) => Promise<T>,
  ): Promise<T> {
    if (this.pgStore) {
      try {
        if (await this.pgStore.hasCanonicalData()) {
          return await pgOp(this.pgStore);
        }
      } catch (error) {
        if (!isRecoverablePgFallbackError(error)) {
          throw error;
        }
      }
    }
    if (this.fileStore) {
      return await fileOp(this.fileStore);
    }
    throw new CanonicalSocialPlacesUnavailableError(
      "Canonical social places store is not configured",
    );
  }

  async listPlaces(query: CanonicalPlaceListQuery): Promise<CanonicalPlacesListResponse> {
    return await this.runWithFallback(
      (store) => store.listPlaces(query),
      (store) => store.listPlaces(query),
    );
  }

  async getPlace(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    return await this.runWithFallback(
      (store) => store.getPlace(savvyPlaceId, creatorFilter),
      (store) => store.getPlace(savvyPlaceId, creatorFilter),
    );
  }

  async getConsensus(
    savvyPlaceId: string,
    creatorFilter?: string,
  ): Promise<CanonicalPlaceConsensusResponse | undefined> {
    return await this.runWithFallback(
      (store) => store.getConsensus(savvyPlaceId, creatorFilter),
      (store) => store.getConsensus(savvyPlaceId, creatorFilter),
    );
  }

  async matchPlace(
    query: CanonicalPlaceMatchQuery,
  ): Promise<CanonicalPlaceDetailResponse | undefined> {
    return await this.runWithFallback(
      (store) => store.matchPlace(query),
      (store) => store.matchPlace(query),
    );
  }

  async listCreators(): Promise<CanonicalCreatorsResponse> {
    return await this.runWithFallback(
      (store) => store.listCreators(),
      (store) => store.listCreators(),
    );
  }
}

export function resolveDefaultCanonicalPackPath(
  env: NodeJS.ProcessEnv = process.env,
): string | undefined {
  const configured = env.SAVE_CANONICAL_PACK_FILE?.trim();
  if (configured) return resolve(configured);
  return resolve(process.cwd(), "../../studio/colab/sample_social_place_pack.json");
}

export function createCanonicalSocialPlacesStore(options: {
  pool?: Queryable;
  packFilePath?: string;
}): HybridCanonicalSocialPlacesStore {
  const pgStore = options.pool ? new PgCanonicalSocialPlacesStore(options.pool) : undefined;
  const fileStore = options.packFilePath
    ? new FileCanonicalSocialPlacesStore(options.packFilePath)
    : undefined;
  return new HybridCanonicalSocialPlacesStore(pgStore, fileStore);
}

export async function evaluatePublicCanonicalPlacesRequest(input: {
  method: string | undefined;
  segments: string[];
  url: URL;
  store: CanonicalSocialPlacesStore;
}): Promise<{ statusCode: number; body: Record<string, unknown> }> {
  if (input.method !== "GET") {
    return { statusCode: 405, body: { error: "Method not allowed" } };
  }

  const [resource, second, third] = input.segments;

  try {
    if (resource === "creators" && input.segments.length === 1) {
      const result = await input.store.listCreators();
      return { statusCode: 200, body: result as unknown as Record<string, unknown> };
    }

    if (resource === "places") {
      if (input.segments.length === 1) {
        const limitRaw = input.url.searchParams.get("limit");
        let limit: number | undefined;
        if (limitRaw !== null && limitRaw !== "") {
          const parsed = Number(limitRaw);
          if (!Number.isInteger(parsed) || parsed < 1 || parsed > 500) {
            throw new CanonicalSocialPlacesInputError("limit must be an integer from 1-500");
          }
          limit = parsed;
        }
        const offsetRaw = input.url.searchParams.get("offset");
        let offset: number | undefined;
        if (offsetRaw !== null && offsetRaw !== "") {
          const parsed = Number(offsetRaw);
          if (!Number.isInteger(parsed) || parsed < 0 || parsed > 1_000_000) {
            throw new CanonicalSocialPlacesInputError("offset must be a non-negative integer");
          }
          offset = parsed;
        }
        const bboxRaw = input.url.searchParams.get("bbox");
        const bbox = bboxRaw ? parseBboxString(bboxRaw) : undefined;
        const socialOnlyRaw = input.url.searchParams.get("social_only");
        const socialOnly = socialOnlyRaw === "1" || socialOnlyRaw === "true";

        const result = await input.store.listPlaces({
          creator: input.url.searchParams.get("creator") ?? undefined,
          city: input.url.searchParams.get("city") ?? undefined,
          jurisdiction: (input.url.searchParams.get("jurisdiction") ??
            undefined) as RegionJurisdiction | undefined,
          category: (input.url.searchParams.get("category") ??
            undefined) as CanonicalPlaceCategory | undefined,
          q: input.url.searchParams.get("q") ?? undefined,
          bbox,
          socialOnly,
          googlePlaceId: input.url.searchParams.get("google_place_id") ?? undefined,
          amapId: input.url.searchParams.get("amap_id") ?? undefined,
          appleMuid: input.url.searchParams.get("apple_muid") ?? undefined,
          limit,
          offset,
        });
        return { statusCode: 200, body: result as unknown as Record<string, unknown> };
      }

      if (input.segments.length === 2 && second === "match") {
        const matched = await input.store.matchPlace({
          savvyPlaceId: input.url.searchParams.get("savvy_place_id") ?? undefined,
          googlePlaceId: input.url.searchParams.get("google_place_id") ?? undefined,
          amapId: input.url.searchParams.get("amap_id") ?? undefined,
          appleMuid: input.url.searchParams.get("apple_muid") ?? undefined,
          name: input.url.searchParams.get("name") ?? undefined,
          city: input.url.searchParams.get("city") ?? undefined,
          address: input.url.searchParams.get("address") ?? undefined,
          creator: input.url.searchParams.get("creator") ?? undefined,
        });
        if (!matched) {
          return { statusCode: 404, body: { error: "Canonical place not found" } };
        }
        return { statusCode: 200, body: matched as unknown as Record<string, unknown> };
      }

      if (input.segments.length === 2 && second) {
        const detail = await input.store.getPlace(
          decodeURIComponent(second),
          input.url.searchParams.get("creator") ?? undefined,
        );
        if (!detail) {
          return { statusCode: 404, body: { error: "Canonical place not found" } };
        }
        return { statusCode: 200, body: detail as unknown as Record<string, unknown> };
      }

      if (input.segments.length === 3 && second && third === "consensus") {
        const consensus = await input.store.getConsensus(
          decodeURIComponent(second),
          input.url.searchParams.get("creator") ?? undefined,
        );
        if (!consensus) {
          return { statusCode: 404, body: { error: "Canonical place not found" } };
        }
        return { statusCode: 200, body: consensus as unknown as Record<string, unknown> };
      }
    }

    return { statusCode: 404, body: { error: "Unsupported canonical places route" } };
  } catch (error) {
    if (error instanceof CanonicalSocialPlacesInputError) {
      return { statusCode: 400, body: { error: error.message } };
    }
    if (error instanceof CanonicalSocialPlacesUnavailableError) {
      return { statusCode: 503, body: { error: "canonical_places_unavailable" } };
    }
    throw error;
  }
}

function isRecoverablePgFallbackError(error: unknown): boolean {
  if (!error || typeof error !== "object") return false;
  const code = (error as { code?: unknown }).code;
  return (
    code === "42P01" || // undefined_table
    code === "42703" || // undefined_column
    code === "ECONNREFUSED" ||
    code === "ENOTFOUND" ||
    code === "57P01"
  );
}

function groupLinksByPlace(
  links: readonly PlaceSocialLink[],
): Map<string, PlaceSocialLink[]> {
  const grouped = new Map<string, PlaceSocialLink[]>();
  for (const link of links) {
    const list = grouped.get(link.savvy_place_id) ?? [];
    list.push(link);
    grouped.set(link.savvy_place_id, list);
  }
  return grouped;
}

function buildPlatformBreakdown(
  links: readonly PublicPlaceSocialLink[],
): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const link of links) {
    counts[link.platform] = (counts[link.platform] ?? 0) + 1;
  }
  return counts;
}

function compareCanonicalPlaces(
  left: CanonicalPlaceWithSocialLinks,
  right: CanonicalPlaceWithSocialLinks,
): number {
  return (
    right.unbiased_consensus.source_count - left.unbiased_consensus.source_count ||
    right.unbiased_consensus.freshness_score - left.unbiased_consensus.freshness_score ||
    right.updated_at.localeCompare(left.updated_at) ||
    left.savvy_place_id.localeCompare(right.savvy_place_id)
  );
}

function rowToCanonicalPlace(
  row: Record<string, unknown>,
  aliases: string[],
): CanonicalPlace {
  const regionJurisdiction = String(row.region_jurisdiction) as RegionJurisdiction;
  const gcjLat = finiteNullableNumber(row.gcj02_lat);
  const gcjLng = finiteNullableNumber(row.gcj02_lng);
  return parseCanonicalPlace({
    savvy_place_id: row.savvy_place_id,
    canonical_name: row.canonical_name,
    localized_names: row.localized_names,
    aliases,
    category: row.category,
    amap_type_code: row.amap_type_code ?? null,
    city: row.city,
    district: row.district ?? null,
    address: row.address ?? null,
    nearest_transit: row.nearest_transit ?? null,
    region_jurisdiction: regionJurisdiction,
    canonical_wgs84: {
      lat: Number(row.wgs84_lat),
      lng: Number(row.wgs84_lng),
    },
    display_gcj02:
      regionJurisdiction === "CN_MAINLAND" && gcjLat !== null && gcjLng !== null
        ? { lat: gcjLat, lng: gcjLng }
        : null,
    coord_precision: row.coord_precision,
    external_refs: row.external_refs,
    inbound_china_kit:
      regionJurisdiction === "CN_MAINLAND" ? row.inbound_china_kit ?? null : null,
    unbiased_consensus: row.unbiased_consensus,
    place_info: row.place_info ?? null,
    cover_image: row.cover_image ?? null,
    pack_version: row.pack_version,
    updated_at:
      row.updated_at instanceof Date
        ? row.updated_at.toISOString()
        : String(row.updated_at),
  });
}

function rowToPlaceSocialLink(row: Record<string, unknown>): PlaceSocialLink {
  return parsePlaceSocialLink({
    link_id: row.link_id,
    savvy_place_id: row.savvy_place_id,
    canonical_url: row.canonical_url,
    platform: row.platform,
    creator_id: row.creator_id,
    creator_handle: row.creator_handle,
    creator_display_name: row.creator_display_name ?? null,
    ownership: row.ownership,
    trust_tier: row.trust_tier,
    relation: row.relation,
    anti_shill_flags: Array.isArray(row.anti_shill_flags) ? row.anti_shill_flags : [],
    virality_signals: row.virality_signals,
    evidence_quote: row.evidence_quote,
    extracted_facts: row.extracted_facts,
    source_title: row.source_title ?? null,
    published_at:
      row.published_at instanceof Date
        ? row.published_at.toISOString()
        : String(row.published_at),
    freshness_weight: Number(row.freshness_weight ?? 1),
    attribution_required: Boolean(row.attribution_required),
    media_rehosted: Boolean(row.media_rehosted),
  });
}

function parseCoordinate(raw: unknown, field: string): Coordinate {
  const obj = expectRecord(raw, field);
  const lat = Number(obj.lat);
  const lng = Number(obj.lng);
  if (
    typeof obj.lat !== "number" ||
    typeof obj.lng !== "number" ||
    !Number.isFinite(lat) ||
    !Number.isFinite(lng) ||
    lat < -90 ||
    lat > 90 ||
    lng < -180 ||
    lng > 180
  ) {
    throw new CanonicalSocialPlacesInputError(`Invalid coordinate for ${field}`);
  }
  return { lat, lng };
}

function parseExternalRefs(raw: unknown): ExternalRefs {
  const obj = expectRecord(raw, "external_refs");
  return {
    amap_id: optionalNullableString(obj.amap_id, 180),
    google_place_id: optionalNullableString(obj.google_place_id, 180),
    apple_muid: optionalNullableString(obj.apple_muid, 180),
    overture_id: optionalNullableString(obj.overture_id, 180),
    osm_id: optionalNullableString(obj.osm_id, 180),
  };
}

function parseInboundChinaKit(raw: unknown): InboundChinaKit {
  const obj = expectRecord(raw, "inbound_china_kit");
  const zhTaxiCard = expectNonEmptyString(obj.zh_taxi_card, "zh_taxi_card", 400);
  const nearestMetroExit = expectNonEmptyString(
    obj.nearest_metro_exit,
    "nearest_metro_exit",
    240,
  );
  if (!Array.isArray(obj.payment_support) || obj.payment_support.length === 0) {
    throw new CanonicalSocialPlacesInputError("inbound_china_kit.payment_support is required");
  }
  const paymentSupport = [
    ...new Set(
      obj.payment_support.map(
        (entry) =>
          expectEnum(entry, paymentSupportSet, "payment_support") as PaymentSupportValue,
      ),
    ),
  ];
  const orderingMode = expectEnum(
    obj.ordering_mode,
    orderingModeSet,
    "ordering_mode",
  ) as OrderingMode;
  const bookingFriction = expectEnum(
    obj.booking_friction,
    bookingFrictionSet,
    "booking_friction",
  ) as BookingFriction;
  return {
    zh_taxi_card: zhTaxiCard,
    nearest_metro_exit: nearestMetroExit,
    payment_support: paymentSupport,
    ordering_mode: orderingMode,
    booking_friction: bookingFriction,
    amap_map_url: optionalNullableString(obj.amap_map_url, 1024),
  };
}

function parseUnbiasedConsensus(raw: unknown): UnbiasedConsensus {
  const obj = expectRecord(raw, "unbiased_consensus");
  const summary = expectNonEmptyString(obj.summary, "unbiased_consensus.summary", 500);
  const highlights = uniqueNonEmptyStrings(
    Array.isArray(obj.highlights) ? obj.highlights : [],
    300,
  );
  const caveats = uniqueNonEmptyStrings(
    Array.isArray(obj.caveats) ? obj.caveats : [],
    300,
  );
  const badgeObj = expectRecord(obj.anti_ad_badge, "unbiased_consensus.anti_ad_badge");
  const antiAdBadge: AntiAdBadge = {
    zero_paid_ads: Boolean(badgeObj.zero_paid_ads),
    label_zh: expectNonEmptyString(badgeObj.label_zh, "anti_ad_badge.label_zh", 120),
    label_en: expectNonEmptyString(badgeObj.label_en, "anti_ad_badge.label_en", 120),
    quarantined_count: expectNonNegativeInt(
      badgeObj.quarantined_count,
      "anti_ad_badge.quarantined_count",
    ),
    verified_source_count: expectNonNegativeInt(
      badgeObj.verified_source_count,
      "anti_ad_badge.verified_source_count",
    ),
  };
  const sourceCount = expectNonNegativeInt(obj.source_count, "unbiased_consensus.source_count");
  const creatorCount = expectNonNegativeInt(
    obj.creator_count,
    "unbiased_consensus.creator_count",
  );
  const platformBreakdown: Record<string, number> = {};
  if (
    obj.platform_breakdown &&
    typeof obj.platform_breakdown === "object" &&
    !Array.isArray(obj.platform_breakdown)
  ) {
    for (const [key, value] of Object.entries(
      obj.platform_breakdown as Record<string, unknown>,
    )) {
      if (Number.isInteger(value) && Number(value) >= 0) {
        platformBreakdown[key] = Number(value);
      }
    }
  }
  const freshnessUpdatedAt = expectIsoTimestamp(
    obj.freshness_updated_at,
    "unbiased_consensus.freshness_updated_at",
  );
  const freshnessScore =
    typeof obj.freshness_score === "number" &&
    Number.isFinite(obj.freshness_score) &&
    obj.freshness_score >= 0 &&
    obj.freshness_score <= 1
      ? obj.freshness_score
      : 1;

  const readTrimmed = (v: unknown, maxLen: number): string | null => {
    if (typeof v !== "string") return null;
    const t = v.trim();
    return t ? t.slice(0, maxLen) : null;
  };
  const summaryEn = readTrimmed(obj.summary_en, 500);
  const highlightsEn = uniqueNonEmptyStrings(
    Array.isArray(obj.highlights_en) ? obj.highlights_en : [],
    200,
  );
  const caveatsEn = uniqueNonEmptyStrings(
    Array.isArray(obj.caveats_en) ? obj.caveats_en : [],
    200,
  );
  const mustOrder: MustOrderItem[] = [];
  if (Array.isArray(obj.must_order)) {
    const seenLocal = new Set<string>();
    for (const item of obj.must_order) {
      if (!item || typeof item !== "object") continue;
      const rec = item as Record<string, unknown>;
      const en = readTrimmed(rec.en, 80);
      const local = readTrimmed(rec.local, 60);
      if (en && local && !seenLocal.has(local)) {
        seenLocal.add(local);
        mustOrder.push({ en, local });
      }
      if (mustOrder.length >= 6) break;
    }
  }

  return {
    summary,
    ...(summaryEn ? { summary_en: summaryEn } : {}),
    highlights,
    ...(highlightsEn.length > 0 ? { highlights_en: highlightsEn } : {}),
    caveats,
    ...(caveatsEn.length > 0 ? { caveats_en: caveatsEn } : {}),
    ...(mustOrder.length > 0 ? { must_order: mustOrder } : {}),
    anti_ad_badge: antiAdBadge,
    source_count: sourceCount,
    creator_count: creatorCount,
    platform_breakdown: platformBreakdown,
    freshness_updated_at: freshnessUpdatedAt,
    freshness_score: freshnessScore,
  };
}

function parseAntiShillFlags(raw: unknown): AntiShillFlag[] {
  if (!Array.isArray(raw)) {
    throw new CanonicalSocialPlacesInputError("anti_shill_flags must be an array");
  }
  return [
    ...new Set(
      raw.map((entry) => expectEnum(entry, antiShillFlagSet, "anti_shill_flags") as AntiShillFlag),
    ),
  ];
}

function parseViralitySignals(raw: unknown): ViralitySignals {
  const obj = expectRecord(raw, "virality_signals");
  if (typeof obj.is_viral_threshold_met !== "boolean") {
    throw new CanonicalSocialPlacesInputError(
      "virality_signals.is_viral_threshold_met must be boolean",
    );
  }
  return {
    likes: optionalNonNegativeInt(obj.likes),
    replies: optionalNonNegativeInt(obj.replies),
    reposts: optionalNonNegativeInt(obj.reposts),
    views: optionalNonNegativeInt(obj.views),
    saves: optionalNonNegativeInt(obj.saves),
    engagement_score: optionalBoundedNumber(obj.engagement_score, 0, 100),
    is_viral_threshold_met: obj.is_viral_threshold_met,
  };
}

function parseExtractedFacts(raw: unknown): ExtractedFacts {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return {
      signature_items: [],
      price_note: null,
      hours_note: null,
      transit_note: null,
      caveat_notes: [],
    };
  }
  const obj = raw as Record<string, unknown>;
  return {
    signature_items: uniqueNonEmptyStrings(
      Array.isArray(obj.signature_items) ? obj.signature_items : [],
      160,
    ),
    price_note: optionalNullableString(obj.price_note, 160),
    hours_note: optionalNullableString(obj.hours_note, 160),
    transit_note: optionalNullableString(obj.transit_note, 200),
    caveat_notes: uniqueNonEmptyStrings(
      Array.isArray(obj.caveat_notes) ? obj.caveat_notes : [],
      200,
    ),
  };
}

function parsePackCreatorMetadata(raw: unknown): PackCreatorMetadata {
  const obj = expectRecord(raw, "creator");
  const creatorHandle = expectNonEmptyString(obj.creator_handle, "creator_handle", 80);
  const creatorId =
    obj.creator_id !== undefined
      ? expectNonEmptyString(obj.creator_id, "creator_id", 80).toLowerCase()
      : creatorHandle.replace(/^@+/, "").toLowerCase();
  const ownership = expectEnum(
    obj.ownership,
    ownershipSet,
    "creator.ownership",
  ) as SocialLinkOwnership;
  const defaultTrustTier = expectEnum(
    obj.default_trust_tier,
    trustTierSet,
    "creator.default_trust_tier",
  ) as SocialLinkTrustTier;
  const platforms = Array.isArray(obj.platforms)
    ? [
        ...new Set(
          obj.platforms.map(
            (entry) => expectEnum(entry, platformSet, "creator.platforms") as SocialLinkPlatform,
          ),
        ),
      ]
    : [];
  const profileUrls: Record<string, string> = {};
  if (
    obj.profile_urls &&
    typeof obj.profile_urls === "object" &&
    !Array.isArray(obj.profile_urls)
  ) {
    for (const [k, v] of Object.entries(obj.profile_urls as Record<string, unknown>)) {
      if (typeof v === "string" && httpUrlPattern.test(v)) {
        profileUrls[k] = v;
      }
    }
  }
  const cities = uniqueNonEmptyStrings(
    Array.isArray(obj.cities) ? obj.cities : [],
    80,
  ).map((city) => city.toLowerCase());

  return {
    creator_id: creatorId,
    creator_handle: creatorHandle,
    display_name: optionalNullableString(obj.display_name, 120),
    ownership,
    default_trust_tier: defaultTrustTier,
    platforms,
    profile_urls: profileUrls,
    cities,
  };
}

function expectRecord(raw: unknown, field: string): Record<string, unknown> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    throw new CanonicalSocialPlacesInputError(`${field} must be an object`);
  }
  return raw as Record<string, unknown>;
}

function expectNonEmptyString(raw: unknown, field: string, maxLen: number): string {
  if (typeof raw !== "string") {
    throw new CanonicalSocialPlacesInputError(`${field} must be a string`);
  }
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > maxLen) {
    throw new CanonicalSocialPlacesInputError(`${field} must be 1-${maxLen} characters`);
  }
  return trimmed;
}

function expectEnum(raw: unknown, allowed: ReadonlySet<string>, field: string): string {
  if (typeof raw !== "string" || !allowed.has(raw)) {
    throw new CanonicalSocialPlacesInputError(`Invalid ${field}: ${String(raw)}`);
  }
  return raw;
}

function expectIsoTimestamp(raw: unknown, field: string): string {
  if (typeof raw !== "string") {
    throw new CanonicalSocialPlacesInputError(`${field} must be an ISO timestamp`);
  }
  const parsed = new Date(raw);
  if (Number.isNaN(parsed.getTime())) {
    throw new CanonicalSocialPlacesInputError(`${field} must be a valid ISO timestamp`);
  }
  return parsed.toISOString();
}

function expectNonNegativeInt(raw: unknown, field: string): number {
  if (!Number.isInteger(raw) || Number(raw) < 0) {
    throw new CanonicalSocialPlacesInputError(`${field} must be a non-negative integer`);
  }
  return Number(raw);
}

function optionalNullableString(raw: unknown, maxLen: number): string | null {
  if (raw === null || raw === undefined) return null;
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  return trimmed.slice(0, maxLen);
}

function optionalNonNegativeInt(raw: unknown): number | null {
  if (raw === null || raw === undefined) return null;
  if (!Number.isInteger(raw) || Number(raw) < 0) return null;
  return Number(raw);
}

function optionalBoundedNumber(raw: unknown, min: number, max: number): number | null {
  if (raw === null || raw === undefined) return null;
  if (typeof raw !== "number" || !Number.isFinite(raw) || raw < min || raw > max) {
    return null;
  }
  return raw;
}

function finiteNullableNumber(raw: unknown): number | null {
  if (raw === null || raw === undefined) return null;
  const num = Number(raw);
  return Number.isFinite(num) ? num : null;
}

function uniqueNonEmptyStrings(values: unknown[], maxLen: number): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const value of values) {
    if (typeof value !== "string") continue;
    const trimmed = value.trim().slice(0, maxLen);
    if (!trimmed || seen.has(trimmed)) continue;
    seen.add(trimmed);
    out.push(trimmed);
  }
  return out;
}

function normalizeOptionalSlug(
  raw: string | undefined,
  field: string,
): string | undefined {
  if (!raw || !raw.trim()) return undefined;
  const cleaned = raw.trim().toLowerCase();
  if (!citySlugPattern.test(cleaned) || cleaned.length > 64) {
    throw new CanonicalSocialPlacesInputError(`Invalid ${field}`);
  }
  return cleaned;
}

function normalizeOptionalJurisdiction(
  raw: string | undefined,
): RegionJurisdiction | undefined {
  if (!raw || !raw.trim()) return undefined;
  const upper = raw.trim().toUpperCase();
  if (!jurisdictionSet.has(upper)) {
    throw new CanonicalSocialPlacesInputError("Invalid jurisdiction");
  }
  return upper as RegionJurisdiction;
}

function normalizeOptionalCategory(
  raw: string | undefined,
): CanonicalPlaceCategory | undefined {
  if (!raw || !raw.trim()) return undefined;
  const lower = raw.trim().toLowerCase();
  if (!categorySet.has(lower)) {
    throw new CanonicalSocialPlacesInputError("Invalid category");
  }
  return lower as CanonicalPlaceCategory;
}

function normalizeOptionalSearch(raw: string | undefined): string | undefined {
  if (!raw) return undefined;
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  if (trimmed.length > 120) {
    throw new CanonicalSocialPlacesInputError("q must be at most 120 characters");
  }
  return trimmed;
}

function normalizeLimit(raw: number | undefined): number {
  if (raw === undefined) return 50;
  if (!Number.isInteger(raw) || raw < 1 || raw > 500) {
    throw new CanonicalSocialPlacesInputError("limit must be an integer from 1-500");
  }
  return raw;
}

function normalizeOffset(raw: number | undefined): number {
  if (raw === undefined) return 0;
  if (!Number.isInteger(raw) || raw < 0 || raw > 1_000_000) {
    throw new CanonicalSocialPlacesInputError("offset must be a non-negative integer");
  }
  return raw;
}

export function parseBboxString(raw: string): BoundingBox {
  const parts = raw.split(",").map((s) => Number(s.trim()));
  if (parts.length !== 4 || parts.some((n) => !Number.isFinite(n))) {
    throw new CanonicalSocialPlacesInputError("bbox must be minLat,minLng,maxLat,maxLng");
  }
  const [minLat, minLng, maxLat, maxLng] = parts as [number, number, number, number];
  return normalizeOptionalBbox({ minLat, minLng, maxLat, maxLng })!;
}

function normalizeOptionalBbox(raw: BoundingBox | undefined): BoundingBox | undefined {
  if (!raw) return undefined;
  const { minLat, minLng, maxLat, maxLng } = raw;
  if (
    !Number.isFinite(minLat) ||
    !Number.isFinite(minLng) ||
    !Number.isFinite(maxLat) ||
    !Number.isFinite(maxLng) ||
    minLat < -90 ||
    maxLat > 90 ||
    minLng < -180 ||
    maxLng > 180 ||
    minLat > maxLat ||
    minLng > maxLng
  ) {
    throw new CanonicalSocialPlacesInputError("Invalid bbox coordinates");
  }
  return { minLat, minLng, maxLat, maxLng };
}

function formatBbox(bbox: BoundingBox): string {
  return `${bbox.minLat},${bbox.minLng},${bbox.maxLat},${bbox.maxLng}`;
}

const forbiddenPlaceUrlTokens = ["googleapis", "gstatic", "maps.google", "javascript:"];

function isSafeExternalPlaceUrl(url: string): boolean {
  if (!httpUrlPattern.test(url)) return false;
  const low = url.toLowerCase();
  return !forbiddenPlaceUrlTokens.some((tok) => low.includes(tok));
}

function parseOptionalPlaceInfo(raw: unknown): PlaceInfo | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const obj = raw as Record<string, unknown>;
  const openingHours = optionalNullableString(obj.opening_hours, 240);
  const phone = optionalNullableString(obj.phone, 80);
  const rawWebsite = optionalNullableString(obj.website, 400);
  const website = rawWebsite && isSafeExternalPlaceUrl(rawWebsite) ? rawWebsite : null;
  const officialSocials = uniqueNonEmptyStrings(
    Array.isArray(obj.official_socials) ? obj.official_socials : [],
    400,
  )
    .filter(isSafeExternalPlaceUrl)
    .slice(0, 4);
  if (!openingHours && !phone && !website && officialSocials.length === 0) return null;
  return {
    opening_hours: openingHours,
    phone,
    website,
    official_socials: officialSocials,
  };
}

function parseOptionalCoverImage(raw: unknown): CoverImage | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const obj = raw as Record<string, unknown>;
  const url = optionalNullableString(obj.url, 600);
  if (!url) return null;
  const allowedUrl =
    url.startsWith("/metro/") ||
    url.startsWith("/assets/") ||
    url.startsWith("https://upload.wikimedia.org/");
  if (!allowedUrl || forbiddenPlaceUrlTokens.some((tok) => url.toLowerCase().includes(tok))) {
    return null;
  }
  const source =
    obj.source === "savvy_owned" || obj.source === "wikimedia_commons"
      ? obj.source
      : url.startsWith("/")
        ? "savvy_owned"
        : "wikimedia_commons";
  return {
    url,
    source,
    license: optionalNullableString(obj.license, 80),
    attribution: optionalNullableString(obj.attribution, 200),
  };
}
