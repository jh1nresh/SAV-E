import { createHash } from "node:crypto";
import {
  PUBLIC_PACK_POLICY,
  CANONICAL_SCHEMA_VERSION,
  parseCanonicalSocialPlacePack,
  safeSliceUtf16,
  type BookingFriction,
  type CanonicalPlace,
  type CanonicalPlaceCategory,
  type CanonicalSocialPlacePack,
  type Coordinate,
  type InboundChinaKit,
  type OrderingMode,
  type PackCreatorMetadata,
  type PaymentSupportValue,
  type PlaceSocialLink,
  type RegionJurisdiction,
  type SocialLinkPlatform,
} from "./canonicalSocialPlaces.js";
import {
  resolveChinaPlace,
  type ChinaPlaceMatch,
  type ChinaPlaceResolverConfig,
} from "./chinaPlaceResolver.js";
import {
  gcj02ToWgs84 as transformGcj02ToWgs84,
  wgs84ToGcj02 as transformWgs84ToGcj02,
} from "./publicDiscovery.js";
import {
  analyzeSocialCaption,
  detectSearchLanguageCode,
  type SemanticMapPlace,
} from "./socialSemanticExtraction.js";
import {
  detectAntiShillFlags,
  regionalSocialRouting,
  searchMonidCitySocialPosts,
  type MonidClient,
  type MonidResolvedSocialPost,
  type MonidSocialPlatform,
  type MonidStructuredPOI,
} from "./monidSocialSource.js";

export type CityPreset = {
  slug: string;
  displayName: string;
  jurisdiction: RegionJurisdiction;
  defaultQueries: string[];
};

export const CITY_PRESETS: Record<string, CityPreset> = {
  shanghai: {
    slug: "shanghai",
    displayName: "上海",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["上海 必吃美食 避雷 探店"],
  },
  chengdu: {
    slug: "chengdu",
    displayName: "成都",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["成都 必吃美食 避雷 本地人推荐"],
  },
  chongqing: {
    slug: "chongqing",
    displayName: "重庆",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["重庆 必吃美食 火锅 避雷"],
  },
  shenzhen: {
    slug: "shenzhen",
    displayName: "深圳",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["深圳 必吃美食 探店 避雷"],
  },
  beijing: {
    slug: "beijing",
    displayName: "北京",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["北京 必吃美食 避雷 本地人推荐"],
  },
  guangzhou: {
    slug: "guangzhou",
    displayName: "广州",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["广州 必吃美食 老字号 避雷"],
  },
  hangzhou: {
    slug: "hangzhou",
    displayName: "杭州",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["杭州 必吃美食 探店 避雷"],
  },
  xian: {
    slug: "xian",
    displayName: "西安",
    jurisdiction: "CN_MAINLAND",
    defaultQueries: ["西安 必吃美食 避雷 本地人推荐"],
  },
  taipei: {
    slug: "taipei",
    displayName: "台北",
    jurisdiction: "TW",
    defaultQueries: ["台北 美食 推薦 必吃"],
  },
  taichung: {
    slug: "taichung",
    displayName: "台中",
    jurisdiction: "TW",
    defaultQueries: ["台中 美食 推薦 必吃"],
  },
  tainan: {
    slug: "tainan",
    displayName: "台南",
    jurisdiction: "TW",
    defaultQueries: ["台南 美食 小吃 推薦"],
  },
  hong_kong: {
    slug: "hong_kong",
    displayName: "香港",
    jurisdiction: "HK_MO",
    defaultQueries: ["Hong Kong best local food dim sum hidden gems"],
  },
  tokyo: {
    slug: "tokyo",
    displayName: "Tokyo",
    jurisdiction: "GLOBAL",
    defaultQueries: ["Tokyo best local food ramen hidden gems"],
  },
  osaka: {
    slug: "osaka",
    displayName: "Osaka",
    jurisdiction: "GLOBAL",
    defaultQueries: ["Osaka best local food street food restaurants"],
  },
  seoul: {
    slug: "seoul",
    displayName: "Seoul",
    jurisdiction: "GLOBAL",
    defaultQueries: ["Seoul best local food restaurants cafes"],
  },
  bangkok: {
    slug: "bangkok",
    displayName: "Bangkok",
    jurisdiction: "GLOBAL",
    defaultQueries: ["Bangkok best local food street food restaurants"],
  },
};

export type GroundedVenue = {
  canonicalName: string;
  zhHans?: string | null;
  zhHant?: string | null;
  en?: string | null;
  address: string | null;
  district: string | null;
  category: CanonicalPlaceCategory;
  amapTypeCode: string | null;
  wgs84: Coordinate;
  gcj02: Coordinate | null;
  coordPrecision: "rooftop" | "street" | "station_anchor" | "city_centroid";
  amapId: string | null;
  googlePlaceId: string | null;
  amapMapUrl: string | null;
};

export type VenueGrounder = (input: {
  name: string;
  address?: string;
  citySlug: string;
  cityName: string;
  jurisdiction: RegionJurisdiction;
  poi?: MonidStructuredPOI;
}) => Promise<GroundedVenue | undefined>;

export type ExtractedVenueMention = {
  name: string;
  address?: string;
  poi?: MonidStructuredPOI;
  /** Venue-scoped slice of the post caption/evidence so multi-venue posts do not cross-contaminate facts. */
  evidenceText?: string;
};

export type VenueExtractor = (
  post: MonidResolvedSocialPost,
  context: { cityName: string; jurisdiction: RegionJurisdiction },
) => Promise<ExtractedVenueMention[]>;

export type BuildCityPackOptions = {
  citySlug: string;
  cityName: string;
  jurisdiction: RegionJurisdiction;
  packVersion?: string;
  now?: Date;
  posts: MonidResolvedSocialPost[];
  extractVenues?: VenueExtractor;
  groundVenue: VenueGrounder;
  enforceRegionalPlatforms?: boolean;
};

export type CityIngestionSummary = {
  citySlug: string;
  jurisdiction: RegionJurisdiction;
  allowedPlatforms: readonly SocialLinkPlatform[];
  postsReceived: number;
  postsAcceptedByRegion: number;
  placesBuilt: number;
  verifiedLinks: number;
  quarantinedLinks: number;
};

export function resolveCityPreset(
  cityInput: string,
  overrides: { cityName?: string; jurisdiction?: RegionJurisdiction } = {},
): CityPreset {
  const normalizedSlug = cityInput
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, "_")
    .replace(/^_+|_+$/g, "");
  const preset = CITY_PRESETS[normalizedSlug];
  if (preset) {
    return {
      slug: preset.slug,
      displayName: overrides.cityName?.trim() || preset.displayName,
      jurisdiction: overrides.jurisdiction ?? preset.jurisdiction,
      defaultQueries: preset.defaultQueries,
    };
  }
  if (!normalizedSlug || !/^[a-z0-9_-]+$/.test(normalizedSlug)) {
    throw new Error(`Invalid city slug: ${cityInput}`);
  }
  const jurisdiction = overrides.jurisdiction ?? "GLOBAL";
  const displayName = overrides.cityName?.trim() || normalizedSlug;
  return {
    slug: normalizedSlug,
    displayName,
    jurisdiction,
    defaultQueries:
      jurisdiction === "CN_MAINLAND"
        ? [`${displayName} 必吃美食 避雷 探店`]
        : [`${displayName} best local food restaurants`],
  };
}

export async function ingestCityFromMonid(options: {
  citySlug: string;
  cityName: string;
  jurisdiction: RegionJurisdiction;
  queries?: string[];
  platforms?: readonly MonidSocialPlatform[];
  limitPerPlatform?: number;
  packVersion?: string;
  client: MonidClient;
  amapConfig?: ChinaPlaceResolverConfig;
  googleSearch?: (query: string) => Promise<SemanticMapPlace[]>;
  googlePlacesApiKey?: string;
  fetchImpl?: typeof fetch;
  extractVenues?: VenueExtractor;
  groundVenue?: VenueGrounder;
  now?: Date;
}): Promise<{ pack: CanonicalSocialPlacePack; summary: CityIngestionSummary }> {
  const posts = await searchMonidCitySocialPosts({
    cityName: options.cityName,
    cityQueryTerms: options.queries,
    jurisdiction: options.jurisdiction,
    platforms: options.platforms,
    limitPerPlatform: options.limitPerPlatform,
    client: options.client,
  });

  const groundVenue =
    options.groundVenue ??
    createDefaultVenueGrounder({
      amapConfig: options.amapConfig,
      googleSearch: options.googleSearch,
      googlePlacesApiKey: options.googlePlacesApiKey,
      fetchImpl: options.fetchImpl,
    });

  return buildCityCanonicalPack({
    citySlug: options.citySlug,
    cityName: options.cityName,
    jurisdiction: options.jurisdiction,
    packVersion: options.packVersion,
    now: options.now,
    posts,
    extractVenues: options.extractVenues,
    groundVenue,
    enforceRegionalPlatforms: true,
  });
}

export async function buildCityCanonicalPack(
  options: BuildCityPackOptions,
): Promise<{ pack: CanonicalSocialPlacePack; summary: CityIngestionSummary }> {
  const routing = regionalSocialRouting(options.jurisdiction);
  const allowedPlatformSet = new Set<SocialLinkPlatform>(routing.primaryPlatforms);
  const enforceRegion = options.enforceRegionalPlatforms ?? true;
  const nowIso = (options.now ?? new Date()).toISOString();
  const packVersion =
    options.packVersion?.trim() ||
    `monid-${options.citySlug}-${nowIso.slice(0, 10).replace(/-/g, "")}`;

  const acceptedPosts = enforceRegion
    ? options.posts.filter((post) => allowedPlatformSet.has(post.platform))
    : options.posts;

  const extractVenues = options.extractVenues ?? defaultVenueExtractor;

  type PlaceBucket = {
    savvyPlaceId: string;
    grounded: GroundedVenue;
    posts: Array<{
      post: MonidResolvedSocialPost;
      mention: ExtractedVenueMention;
      postMentions: ExtractedVenueMention[];
    }>;
  };

  const bucketsByPlaceKey = new Map<string, PlaceBucket>();

  for (const post of acceptedPosts) {
    const mentions = await extractVenues(post, {
      cityName: options.cityName,
      jurisdiction: options.jurisdiction,
    });
    for (const mention of mentions) {
      const grounded = await options.groundVenue({
        name: mention.name,
        address: mention.address,
        citySlug: options.citySlug,
        cityName: options.cityName,
        jurisdiction: options.jurisdiction,
        poi: mention.poi,
      });
      if (!grounded) continue;

      const placeKey = canonicalPlaceKey(options.citySlug, grounded);
      let bucket = bucketsByPlaceKey.get(placeKey);
      if (!bucket) {
        bucket = {
          savvyPlaceId: buildSavvyPlaceId(options.citySlug, placeKey),
          grounded,
          posts: [],
        };
        bucketsByPlaceKey.set(placeKey, bucket);
      }
      if (!bucket.posts.some((entry) => entry.post.resolvedURL === post.resolvedURL)) {
        bucket.posts.push({ post, mention, postMentions: mentions });
      }
    }
  }

  const places: CanonicalPlace[] = [];
  const socialLinks: PlaceSocialLink[] = [];
  const creatorsById = new Map<string, PackCreatorMetadata>();

  for (const bucket of bucketsByPlaceKey.values()) {
    const { savvyPlaceId, grounded } = bucket;
    const linksForPlace: PlaceSocialLink[] = [];

    for (const { post, mention, postMentions } of bucket.posts) {
      const combinedFlags = uniqueStrings([
        ...post.antiShillFlags,
        ...detectAntiShillFlags(post.caption),
      ]) as PlaceSocialLink["anti_shill_flags"];
      const isQuarantined = combinedFlags.length > 0;
      const viral = isPostViral(post);
      const creatorMeta = normalizeCreatorIdentity(post);

      const linkId = buildLinkId(savvyPlaceId, post.resolvedURL);
      const quote = buildCopyrightSafeQuote(post, grounded.canonicalName);
      const scopedEvidence = scopePostEvidenceToVenue(post, mention, postMentions, grounded.canonicalName);
      const caveats = extractCaveatNotes(scopedEvidence);
      const signatures = extractSignatureItems(scopedEvidence);

      const link: PlaceSocialLink = {
        link_id: linkId,
        savvy_place_id: savvyPlaceId,
        canonical_url: post.resolvedURL,
        platform: post.platform,
        creator_id: creatorMeta.creatorId,
        creator_handle: creatorMeta.creatorHandle,
        creator_display_name: creatorMeta.displayName,
        ownership: viral ? "external_viral" : "external_public",
        trust_tier: isQuarantined ? "quarantine" : viral ? "verified_viral" : "verified_creator",
        relation: bucket.posts.length === 1 || post.poi?.name ? "same_place" : "mentions_place",
        anti_shill_flags: combinedFlags,
        virality_signals: {
          likes: post.engagement.likes,
          replies: post.engagement.replies,
          reposts: post.engagement.reposts,
          views: post.engagement.views,
          saves: post.engagement.saves,
          engagement_score: computeEngagementScore(post),
          is_viral_threshold_met: viral,
        },
        evidence_quote: quote,
        extracted_facts: {
          signature_items: signatures,
          price_note: extractPriceNote(scopedEvidence.caption),
          hours_note: null,
          transit_note: extractTransitHint(scopedEvidence.caption),
          caveat_notes: caveats,
        },
        source_title: post.title ? safeSliceUtf16(post.title, 180) : null,
        published_at: post.publishedAt ?? nowIso,
        freshness_weight: 0.9,
        attribution_required: true,
        media_rehosted: false,
      };
      linksForPlace.push(link);
    }

    const verifiedLinks = linksForPlace.filter(
      (link) => link.trust_tier !== "quarantine" && link.anti_shill_flags.length === 0,
    );
    const quarantinedLinks = linksForPlace.filter(
      (link) => link.trust_tier === "quarantine" || link.anti_shill_flags.length > 0,
    );
    // Invariant: paid/shill-only venues with zero organic evidence never enter Savvy's public map.
    if (verifiedLinks.length === 0) {
      continue;
    }

    for (const link of linksForPlace) {
      const existingCreator = creatorsById.get(link.creator_id);
      if (!existingCreator) {
        creatorsById.set(link.creator_id, {
          creator_id: link.creator_id,
          creator_handle: link.creator_handle,
          display_name: link.creator_display_name,
          ownership: link.ownership,
          default_trust_tier: link.trust_tier,
          platforms: [link.platform],
          profile_urls: {},
          cities: [options.citySlug],
        });
      } else {
        if (!existingCreator.platforms.includes(link.platform)) {
          existingCreator.platforms.push(link.platform);
        }
        if (!existingCreator.cities.includes(options.citySlug)) {
          existingCreator.cities.push(options.citySlug);
        }
      }
    }

    const platformBreakdown: Record<string, number> = {};
    const verifiedCreators = new Set<string>();
    const highlights: string[] = [];
    const caveats: string[] = [];

    for (const link of verifiedLinks) {
      platformBreakdown[link.platform] = (platformBreakdown[link.platform] ?? 0) + 1;
      verifiedCreators.add(link.creator_id);
      for (const item of link.extracted_facts.signature_items) {
        if (highlights.length < 5 && !highlights.includes(item)) {
          highlights.push(item);
        }
      }
      for (const caveat of link.extracted_facts.caveat_notes) {
        if (caveats.length < 5 && !caveats.includes(caveat)) {
          caveats.push(caveat);
        }
      }
    }
    if (highlights.length === 0 && verifiedLinks.length > 0) {
      highlights.push(
        options.jurisdiction === "CN_MAINLAND"
          ? `來自小紅書／抖音共 ${verifiedLinks.length} 則去業配實測來源`
          : `Grounded across ${verifiedLinks.length} verified social source(s)`,
      );
    }

    const combinedVerifiedText = bucket.posts
      .filter((_, idx) => linksForPlace[idx]?.trust_tier !== "quarantine")
      .map((entry) => entry.post.caption)
      .join("\n");

    const isMainland = options.jurisdiction === "CN_MAINLAND";
    const gcj02 = isMainland
      ? (grounded.gcj02 ?? wgs84ToGcj02(grounded.wgs84))
      : null;
    const inboundChinaKit: InboundChinaKit | null = isMainland
      ? buildInboundChinaKit(grounded, combinedVerifiedText)
      : null;

    const place: CanonicalPlace = {
      savvy_place_id: savvyPlaceId,
      canonical_name: grounded.canonicalName,
      localized_names: {
        zh_hant: grounded.zhHant ?? null,
        zh_hans: grounded.zhHans ?? (isMainland ? grounded.canonicalName : null),
        en: grounded.en ?? null,
      },
      aliases: uniqueStrings(
        bucket.posts.map((entry) => entry.mention.name).filter((n) => n !== grounded.canonicalName),
      ),
      category: grounded.category,
      amap_type_code: grounded.amapTypeCode,
      city: options.citySlug,
      district: grounded.district,
      address: grounded.address,
      nearest_transit: extractTransitHint(combinedVerifiedText),
      region_jurisdiction: options.jurisdiction,
      canonical_wgs84: grounded.wgs84,
      display_gcj02: gcj02,
      coord_precision: grounded.coordPrecision,
      external_refs: {
        amap_id: grounded.amapId,
        google_place_id: grounded.googlePlaceId,
        apple_muid: null,
        overture_id: null,
        osm_id: null,
      },
      inbound_china_kit: inboundChinaKit,
      unbiased_consensus: {
        summary: buildConsensusSummary(grounded.canonicalName, verifiedLinks, options.jurisdiction),
        highlights,
        caveats,
        anti_ad_badge: {
          zero_paid_ads: true,
          label_zh: "無收費廣告・已過濾業配來源",
          label_en: "Zero Paid Ads · Shill Filtered",
          quarantined_count: quarantinedLinks.length,
          verified_source_count: verifiedLinks.length,
        },
        source_count: verifiedLinks.length,
        creator_count: verifiedCreators.size,
        platform_breakdown: platformBreakdown,
        freshness_updated_at: nowIso,
        freshness_score: 0.9,
      },
      pack_version: packVersion,
      updated_at: nowIso,
    };

    places.push(place);
    socialLinks.push(...linksForPlace);
  }

  const rawPack: CanonicalSocialPlacePack = {
    schema_version: CANONICAL_SCHEMA_VERSION,
    pack_version: packVersion,
    generated_at: nowIso,
    policy: PUBLIC_PACK_POLICY,
    creators: [...creatorsById.values()],
    places,
    social_links: socialLinks,
  };

  // Validate through the authoritative canonical parser to guarantee zero schema drift.
  const validatedPack = parseCanonicalSocialPlacePack(rawPack);
  const totalVerified = validatedPack.social_links.filter(
    (link) => link.trust_tier !== "quarantine" && link.anti_shill_flags.length === 0,
  ).length;

  return {
    pack: validatedPack,
    summary: {
      citySlug: options.citySlug,
      jurisdiction: options.jurisdiction,
      allowedPlatforms: routing.primaryPlatforms,
      postsReceived: options.posts.length,
      postsAcceptedByRegion: acceptedPosts.length,
      placesBuilt: validatedPack.places.length,
      verifiedLinks: totalVerified,
      quarantinedLinks: validatedPack.social_links.length - totalVerified,
    },
  };
}

export async function defaultVenueExtractor(
  post: MonidResolvedSocialPost,
  _context: { cityName: string; jurisdiction: RegionJurisdiction },
): Promise<ExtractedVenueMention[]> {
  if (post.poi?.name) {
    return [
      {
        name: post.poi.name,
        address: post.poi.address,
        poi: post.poi,
      },
    ];
  }

  if (process.env.GEMINI_API_KEY?.trim() || process.env.GOOGLE_GEMINI_API_KEY?.trim()) {
    const analysis = await analyzeSocialCaption({ caption: post.caption });
    if (analysis.status === "ready" && analysis.venues.length > 0) {
      return analysis.venues.map((venue) => ({
        name: [venue.name.value, venue.branch?.value].filter(Boolean).join(" "),
        address: venue.address?.value ?? undefined,
      }));
    }
  }

  // Deterministic pin-line fallback (📍 Venue Name) when no structured POI or LLM key is available.
  const pinMatches = [...post.caption.matchAll(/📍\s*([^\n(（]{2,48})(?:[(（]([^)）]{4,120})[)）])?/g)];
  const mentions: ExtractedVenueMention[] = [];
  for (let i = 0; i < pinMatches.length; i += 1) {
    const match = pinMatches[i]!;
    const name = match[1]?.trim();
    const address = match[2]?.trim();
    if (!name || mentions.some((m) => m.name === name)) continue;
    const startIdx = match.index ?? 0;
    const endIdx = i + 1 < pinMatches.length ? (pinMatches[i + 1]!.index ?? post.caption.length) : post.caption.length;
    const evidenceText = post.caption.slice(startIdx, endIdx).trim();
    mentions.push({
      name,
      ...(address ? { address } : {}),
      ...(evidenceText ? { evidenceText } : {}),
    });
  }
  return mentions.slice(0, 5);
}

export function createDefaultGooglePlacesSearch(options: {
  apiKey?: string;
  fetchImpl?: typeof fetch;
} = {}): ((query: string) => Promise<SemanticMapPlace[]>) | undefined {
  const key = (options.apiKey ?? process.env.GOOGLE_PLACES_API_KEY)?.trim();
  if (!key) return undefined;
  const fetchFn = options.fetchImpl ?? fetch;
  return async (query: string): Promise<SemanticMapPlace[]> => {
    const languageCode = detectSearchLanguageCode(query);
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 10_000);
    try {
      const response = await fetchFn("https://places.googleapis.com/v1/places:searchText", {
        method: "POST",
        redirect: "manual",
        signal: controller.signal,
        headers: {
          "Content-Type": "application/json",
          Accept: "application/json",
          "X-Goog-Api-Key": key,
          "X-Goog-FieldMask": "places.id,places.displayName,places.formattedAddress,places.location,places.types",
        },
        body: JSON.stringify({
          textQuery: query,
          pageSize: 5,
          ...(languageCode ? { languageCode } : {}),
        }),
      });
      if (!response.ok) return [];
      const body = (await response.json()) as { places?: unknown };
      if (!body || !Array.isArray(body.places)) return [];
      const matches: SemanticMapPlace[] = [];
      for (const item of body.places as Array<Record<string, any>>) {
        const id = typeof item?.id === "string" ? item.id.trim() : "";
        const name = typeof item?.displayName?.text === "string" ? item.displayName.text.trim() : "";
        const address = typeof item?.formattedAddress === "string" ? item.formattedAddress.trim() : "";
        const latitude = typeof item?.location?.latitude === "number" ? item.location.latitude : NaN;
        const longitude = typeof item?.location?.longitude === "number" ? item.location.longitude : NaN;
        if (!id || !name || !Number.isFinite(latitude) || !Number.isFinite(longitude)) continue;
        matches.push({
          id,
          name,
          address,
          latitude,
          longitude,
          types: Array.isArray(item?.types) ? item.types.filter((t: unknown): t is string => typeof t === "string") : [],
        });
      }
      return matches;
    } catch {
      return [];
    } finally {
      clearTimeout(timeout);
    }
  };
}

export function createDefaultVenueGrounder(options: {
  amapConfig?: ChinaPlaceResolverConfig;
  googleSearch?: (query: string) => Promise<SemanticMapPlace[]>;
  googlePlacesApiKey?: string;
  fetchImpl?: typeof fetch;
} = {}): VenueGrounder {
  const resolvedGoogleSearch =
    options.googleSearch ??
    createDefaultGooglePlacesSearch({
      apiKey: options.googlePlacesApiKey,
      fetchImpl: options.fetchImpl,
    });
  return async ({ name, address, cityName, jurisdiction, poi }) => {
    const query = [cityName, name, address].filter(Boolean).join(" ").slice(0, 80);

    if (jurisdiction === "CN_MAINLAND") {
      const amapConfig: ChinaPlaceResolverConfig = options.amapConfig ?? {
        usageAuthorized: true,
        internationalApiKey:
          process.env.AMAP_INTERNATIONAL_WEB_SERVICE_KEY?.trim() ||
          process.env.AMAP_INTERNATIONAL_API_KEY?.trim() ||
          undefined,
        domesticApiKey: process.env.AMAP_WEB_SERVICE_KEY?.trim() || process.env.AMAP_API_KEY?.trim() || undefined,
      };
      if (amapConfig.internationalApiKey || amapConfig.domesticApiKey) {
        try {
          const near =
            poi?.latitude !== undefined && poi?.longitude !== undefined
              ? { latitude: poi.latitude, longitude: poi.longitude }
              : undefined;
          const result = await resolveChinaPlace(
            { query, provider: "china", ...(near ? { near } : {}) },
            amapConfig,
          );
          const match = result.matches.find((candidate) => groundedNameMatchesMention(name, candidate.name));
          if (match) return groundedFromAmapMatch(match);
        } catch {
          // Fall back to verified structured Douyin/XHS POI coordinates if present.
        }
      }
      if (
        poi?.latitude !== undefined &&
        poi?.longitude !== undefined &&
        groundedNameMatchesMention(name, poi.name)
      ) {
        const gcj02: Coordinate = { lat: poi.latitude, lng: poi.longitude };
        return {
          canonicalName: poi.name,
          zhHans: poi.name,
          address: poi.address ?? address ?? null,
          district: poi.district ?? null,
          category: "restaurant",
          amapTypeCode: "050000",
          wgs84: gcj02ToWgs84(gcj02),
          gcj02,
          coordPrecision: "street",
          amapId: poi.amapId ?? null,
          googlePlaceId: null,
          amapMapUrl: `https://uri.amap.com/marker?position=${gcj02.lng},${gcj02.lat}&name=${encodeURIComponent(poi.name)}`,
        };
      }
      return undefined;
    }

    if (resolvedGoogleSearch) {
      const results = await resolvedGoogleSearch(query);
      const best = results.find((candidate) => groundedNameMatchesMention(name, candidate.name));
      if (!best) return undefined;
      return {
        canonicalName: best.name,
        address: best.address,
        district: null,
        category: inferCategoryFromAmapTypes(best.types ?? []),
        amapTypeCode: null,
        wgs84: { lat: best.latitude, lng: best.longitude },
        gcj02: null,
        coordPrecision: "rooftop",
        amapId: null,
        googlePlaceId: best.id,
        amapMapUrl: null,
      };
    }

    return undefined;
  };
}

function groundedNameMatchesMention(mentionName: string, candidateName: string): boolean {
  const normalize = (value: string) =>
    value
      .normalize("NFKC")
      .toLowerCase()
      .replace(/[\s·•\-()（）【】[\]「」『』.,，。:：]+/g, "");
  const stripBranch = (value: string) => value.replace(/[（(][^）)]{1,24}[）)]/g, "");
  const a = normalize(mentionName);
  const b = normalize(candidateName);
  if (!a || !b) return false;
  if (a === b) return true;
  if (Math.min(a.length, b.length) >= 2 && (a.includes(b) || b.includes(a))) return true;
  const baseA = normalize(stripBranch(mentionName));
  const baseB = normalize(stripBranch(candidateName));
  return Math.min(baseA.length, baseB.length) >= 2 && (baseA.includes(baseB) || baseB.includes(baseA));
}

function groundedFromAmapMatch(match: ChinaPlaceMatch): GroundedVenue {
  const isWgs = match.coordinateSystem === "WGS84";
  const wgs84: Coordinate = isWgs
    ? { lat: match.latitude, lng: match.longitude }
    : gcj02ToWgs84({ lat: match.latitude, lng: match.longitude });
  const gcj02: Coordinate = isWgs
    ? wgs84ToGcj02(wgs84)
    : { lat: match.latitude, lng: match.longitude };
  return {
    canonicalName: match.name,
    zhHans: match.name,
    address: match.address || null,
    district: null,
    category: inferCategoryFromAmapTypes(match.types),
    amapTypeCode: null,
    wgs84,
    gcj02,
    coordPrecision: "rooftop",
    amapId: match.id,
    googlePlaceId: null,
    amapMapUrl: match.mapURL,
  };
}

function inferCategoryFromAmapTypes(types: string[]): CanonicalPlaceCategory {
  const joined = types.join(" ").toLowerCase();
  if (/咖啡|cafe|coffee/.test(joined)) return "cafe";
  if (/甜品|甜点|烘焙|dessert|bakery/.test(joined)) return "dessert";
  if (/酒吧|清吧|bar|pub/.test(joined)) return "bar";
  if (/夜市|小吃街|night/.test(joined)) return "night_market";
  if (/景点|风景|公园|博物馆|attraction|scenic/.test(joined)) return "attraction";
  if (/酒店|宾馆|民宿|hotel/.test(joined)) return "hotel";
  if (/购物|商场|市集|shopping|mall/.test(joined)) return "shopping";
  return "restaurant";
}

function extractAffirmativePaymentSupport(verifiedText: string): PaymentSupportValue[] {
  const paymentSupport = new Set<PaymentSupportValue>();
  const clauses = verifiedText
    .split(/[，,。！!？?；;\n\r]+/)
    .map((c) => c.trim())
    .filter(Boolean);

  const negativeCue = /(?:不支持|不支援|不能用|不可用|不可刷|不能刷|无法使用|無法使用|不收|拒收|没法用|沒法用|\bno\b|\bnot\s+accept|\bdon'?t\s+accept|\bdoesn'?t\s+accept)/i;
  const cashOnlyCue = /(?:只收|只能用?|仅收|僅收|仅限|僅限)[^，。]*?(?:现金|現金)|\bcash\s+only\b/i;
  const affirmativeCue = /(?:支持|支援|可用|可以用|可刷|能刷|接受|收|付款|支付|结账|結帳|买单|買單|扫码点餐|掃碼點餐|\baccepts?\b|\bpay\s+with\b|\bworks?\s+with\b|\bsupported\b)/i;

  for (const clause of clauses) {
    const isCashOnly = cashOnlyCue.test(clause);
    if (
      /(?:现金|現金|\bcash\b)/i.test(clause) &&
      !/(?:不收|不支持|不支援|不能用|无法使用|無法使用|无|無|\bno\b)\s*(?:现金|現金|\bcash\b)/i.test(clause) &&
      (isCashOnly || affirmativeCue.test(clause))
    ) {
      paymentSupport.add("cash_cny");
    }

    if (isCashOnly || negativeCue.test(clause)) {
      continue;
    }

    if (/(?:支付宝|支付寶|\balipay\b)/i.test(clause) && affirmativeCue.test(clause)) {
      paymentSupport.add("alipay_foreign_card");
    }

    const isQueueOrSocialOnlyWechat =
      /(?:微信取号|微信取號|微信排号|微信排號|微信预[约約]|微信[群號号]|加微信)/i.test(clause) &&
      !/(?:微信支付|微信付款|微信结账|微信結帳|微信买单|微信買單|wechat\s*pay)/i.test(clause);
    if (
      !isQueueOrSocialOnlyWechat &&
      /(?:微信支付|微信付款|微信结账|微信結帳|微信买单|微信買單|wechat\s*pay|(?:支持|支援|可用|可以用|接受|付款|支付|结账|結帳|买单|買單)[^，。]*?(?:微信|\bwechat\b))/i.test(clause)
    ) {
      paymentSupport.add("wechat_pay_foreign_card");
    }

    if (
      /(?:\bvisa\b|\bmastercard\b|外卡|国际信用卡|國際信用卡|信用卡)/i.test(clause) &&
      (affirmativeCue.test(clause) || /(?:\bvisa\b|\bmastercard\b|外卡)\s*(?:可用|可以|\bok\b)/i.test(clause))
    ) {
      paymentSupport.add("visa_mastercard");
    }
  }

  return paymentSupport.size > 0 ? [...paymentSupport] : ["unknown"];
}

function buildInboundChinaKit(grounded: GroundedVenue, verifiedText: string): InboundChinaKit {
  const paymentSupport = extractAffirmativePaymentSupport(verifiedText);

  let orderingMode: OrderingMode = "unknown";
  if (/微信小程序|扫码点餐|掃碼點餐/i.test(verifiedText)) orderingMode = "wechat_mini_program";
  else if (/支付宝小程序|支付寶小程序/i.test(verifiedText)) orderingMode = "alipay_mini_program";
  else if (/扫码|掃碼|qr/i.test(verifiedText)) orderingMode = "qr_table_order";
  else if (/柜台|櫃檯|口头|現場點/i.test(verifiedText)) orderingMode = "counter_verbal";

  let bookingFriction: BookingFriction = "unknown";
  if (/内地手机号|大陆手机号|大陸手機號|中国手机号/i.test(verifiedText)) bookingFriction = "china_phone_required";
  else if (/微信取号|微信排号|微信預約|小程序取号|小程序排号/i.test(verifiedText)) bookingFriction = "wechat_queue_needed";
  else if (/现场取号|現場取號|排队|排隊/i.test(verifiedText)) bookingFriction = "queue_number_on_site";
  else if (/不用排队|免排队|随到随吃|walk.?in/i.test(verifiedText)) bookingFriction = "walk_in_ok";

  const taxiAddress = grounded.address ? `，地址：${grounded.address}` : "";
  const transit = extractTransitHint(verifiedText) ?? "請以高德導航確認最近地鐵出口";

  return {
    zh_taxi_card: safeSliceUtf16(`师傅您好，请带我去「${grounded.canonicalName}」${taxiAddress}`, 200),
    nearest_metro_exit: safeSliceUtf16(transit, 160),
    payment_support: paymentSupport,
    ordering_mode: orderingMode,
    booking_friction: bookingFriction,
    amap_map_url: grounded.amapMapUrl,
  };
}

function buildConsensusSummary(
  placeName: string,
  verifiedLinks: PlaceSocialLink[],
  jurisdiction: RegionJurisdiction,
): string {
  const platforms = uniqueStrings(verifiedLinks.map((l) => l.platform));
  if (jurisdiction === "CN_MAINLAND") {
    const label = platforms
      .map((p) => (p === "xiaohongshu" ? "小紅書" : p === "douyin" ? "抖音" : p))
      .join("、");
    return safeSliceUtf16(
      `${placeName}：聚合 ${label || "本地社群"} 共 ${verifiedLinks.length} 則去業配實測，可直接於 Savvy 查看必點與避雷。`,
      200,
    );
  }
  return safeSliceUtf16(
    `${placeName}: aggregated across ${verifiedLinks.length} verified ${platforms.join("/") || "social"} source(s) with ad filtering.`,
    200,
  );
}

function buildCopyrightSafeQuote(post: MonidResolvedSocialPost, fallbackName: string): string {
  const raw = (post.title || post.caption.split(/\r?\n/)[0] || fallbackName)
    .replace(/\s+/g, " ")
    .trim();
  const sliced = safeSliceUtf16(raw, 155).trim();
  return sliced || safeSliceUtf16(fallbackName, 155);
}

function scopePostEvidenceToVenue(
  post: MonidResolvedSocialPost,
  mention: ExtractedVenueMention,
  postMentions: ExtractedVenueMention[],
  canonicalName: string,
): Pick<MonidResolvedSocialPost, "caption" | "comments"> {
  if (postMentions.length <= 1) {
    return {
      caption: mention.evidenceText?.trim() || post.caption,
      comments: post.comments,
    };
  }

  let scopedCaption = mention.evidenceText?.trim() ?? "";
  if (!scopedCaption) {
    const lowerCaption = post.caption.toLowerCase();
    const positions = postMentions
      .map((item) => {
        const needle = item.name.trim().toLowerCase();
        return { item, index: needle ? lowerCaption.indexOf(needle) : -1 };
      })
      .filter((entry) => entry.index >= 0)
      .sort((a, b) => a.index - b.index);
    const currentPos = positions.findIndex((entry) => entry.item.name === mention.name);
    if (currentPos >= 0) {
      const start = positions[currentPos]!.index;
      const end = currentPos + 1 < positions.length ? positions[currentPos + 1]!.index : post.caption.length;
      scopedCaption = post.caption.slice(start, end).trim();
    }
  }

  const needles = [mention.name, canonicalName]
    .map((s) => s.trim().toLowerCase())
    .filter((s) => s.length >= 2);
  const scopedComments = post.comments.filter((comment) => {
    const lower = comment.toLowerCase();
    return needles.some((needle) => lower.includes(needle));
  });

  return {
    caption: scopedCaption,
    comments: scopedComments,
  };
}

function extractCaveatNotes(post: Pick<MonidResolvedSocialPost, "caption" | "comments">): string[] {
  const lines = [...post.comments, ...post.caption.split(/\r?\n/)];
  const caveats: string[] = [];
  for (const line of lines) {
    const cleaned = line.replace(/^[-•*]\s*/, "").trim();
    if (cleaned.length < 6 || cleaned.length > 140) continue;
    if (/(?:避雷|踩雷|排[队隊]|等位|太咸|太鹹|偏贵|偏貴|态度|態度|不推荐|不推薦|一般|提前|现金|現金|手机号|手機號|cash only|long wait|overrated|skip|queue|booking)/i.test(cleaned)) {
      const safe = safeSliceUtf16(cleaned, 120);
      if (!caveats.includes(safe)) caveats.push(safe);
    }
    if (caveats.length >= 4) break;
  }
  return caveats;
}

function extractSignatureItems(post: Pick<MonidResolvedSocialPost, "caption">): string[] {
  const matches = post.caption.match(/(?:必点|必點|推荐|推薦|招牌|must[- ]?try)[:：]?\s*([^\n。！!]{2,60})/gi) ?? [];
  const items: string[] = [];
  for (const raw of matches) {
    const cleaned = raw.replace(/^(?:必点|必點|推荐|推薦|招牌|must[- ]?try)[:：]?\s*/i, "").trim();
    if (cleaned.length >= 2 && cleaned.length <= 60 && !items.includes(cleaned)) {
      items.push(cleaned);
    }
    if (items.length >= 4) break;
  }
  return items;
}

function extractPriceNote(text: string): string | null {
  const match = text.match(/(?:人均|约|約|約台幣|NT\$|RMB|¥|￥|\$)\s*\d{2,5}(?:\s*[-–~]\s*\d{2,5})?(?:\s*(?:元|块|塊|rmb|cny|usd|twd))?/i);
  return match ? safeSliceUtf16(match[0].trim(), 60) : null;
}

function extractTransitHint(text: string): string | null {
  const match = text.match(/(?:(?:地铁|地鐵|捷運)\s*\d*\s*号线?[^，。\n]{1,24}(?:站|出口)|[A-Za-z0-9\u4e00-\u9fff]{2,14}站\s*[A-Za-z0-9一二三四五六七八九十]{1,3}口)/i);
  return match ? safeSliceUtf16(match[0].trim(), 120) : null;
}

function canonicalPlaceKey(citySlug: string, grounded: GroundedVenue): string {
  if (grounded.amapId) return `amap:${grounded.amapId}`;
  if (grounded.googlePlaceId) return `gpid:${grounded.googlePlaceId}`;
  const normName = grounded.canonicalName.normalize("NFKC").toLowerCase().replace(/\s+/g, "");
  return `${citySlug}:${normName}:${grounded.wgs84.lat.toFixed(3)},${grounded.wgs84.lng.toFixed(3)}`;
}

function buildSavvyPlaceId(citySlug: string, key: string): string {
  const safeCity = citySlug.toLowerCase().replace(/[^a-z0-9]+/g, "") || "city";
  const hash = createHash("sha256").update(key).digest("hex").slice(0, 14);
  return `svp_${safeCity}_${hash}`;
}

function buildLinkId(savvyPlaceId: string, canonicalUrl: string): string {
  const hash = createHash("sha256").update(`${savvyPlaceId}::${canonicalUrl}`).digest("hex").slice(0, 20);
  return `psl_${hash}`;
}

function normalizeCreatorIdentity(post: MonidResolvedSocialPost): {
  creatorId: string;
  creatorHandle: string;
  displayName: string | null;
} {
  const rawHandle = post.authorHandle?.replace(/^@+/, "") ?? "";
  const ascii = rawHandle
    .toLowerCase()
    .replace(/[^a-z0-9._-]/g, "")
    .slice(0, 40);
  const creatorId =
    ascii.length >= 2
      ? ascii
      : `${post.platform}_${createHash("sha256").update(post.authorDisplayName ?? post.resolvedURL).digest("hex").slice(0, 10)}`;
  return {
    creatorId,
    creatorHandle: `@${creatorId}`,
    displayName: post.authorDisplayName ? safeSliceUtf16(post.authorDisplayName, 80) : null,
  };
}

function isPostViral(post: MonidResolvedSocialPost): boolean {
  const { likes, saves, views } = post.engagement;
  return (likes ?? 0) >= 500 || (saves ?? 0) >= 200 || (views ?? 0) >= 50_000;
}

function computeEngagementScore(post: MonidResolvedSocialPost): number | null {
  const { likes, replies, saves } = post.engagement;
  if (likes === null && replies === null && saves === null) return null;
  return (likes ?? 0) + (replies ?? 0) * 3 + (saves ?? 0) * 2;
}

function uniqueStrings(values: string[]): string[] {
  return [...new Set(values.filter(Boolean))];
}

export function wgs84ToGcj02(coord: Coordinate): Coordinate {
  const converted = transformWgs84ToGcj02(coord.lat, coord.lng);
  return {
    lat: Number(converted.latitude.toFixed(6)),
    lng: Number(converted.longitude.toFixed(6)),
  };
}

export function gcj02ToWgs84(coord: Coordinate): Coordinate {
  const converted = transformGcj02ToWgs84(coord.lat, coord.lng);
  return {
    lat: Number(converted.latitude.toFixed(6)),
    lng: Number(converted.longitude.toFixed(6)),
  };
}
