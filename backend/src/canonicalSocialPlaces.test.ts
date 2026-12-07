import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import {
  CANONICAL_PLACE_CATEGORIES,
  CanonicalSocialPlacesInputError,
  FileCanonicalSocialPlacesStore,
  HybridCanonicalSocialPlacesStore,
  PgCanonicalSocialPlacesStore,
  REGION_JURISDICTIONS,
  SOCIAL_LINK_PLATFORMS,
  creatorMatchesFilter,
  evaluatePublicCanonicalPlacesRequest,
  filterPublicSocialLinks,
  isValidSavvyPlaceId,
  normalizeCreatorFilter,
  normalizePlaceMatchText,
  parseBboxString,
  parseCanonicalPlace,
  parseCanonicalSocialPlacePack,
  parsePlaceSocialLink,
  safeSliceUtf16,
  type CanonicalPlace,
  type CanonicalSocialPlacePack,
  type PlaceSocialLink,
} from "./canonicalSocialPlaces.js";

function makeSamplePack(overrides?: Partial<CanonicalSocialPlacePack>): CanonicalSocialPlacePack {
  const base: CanonicalSocialPlacePack = {
    schema_version: "1.0",
    pack_version: "2026-12-03.1",
    generated_at: "2026-12-03T10:00:00.000Z",
    policy: {
      zero_paid_ads: true,
      quarantine_excluded_from_public: true,
      external_copyright_mode: "facts_and_attribution_only",
      non_mainland_gcj02_strictly_null: true,
    },
    creators: [
      {
        creator_id: "savvysave_",
        creator_handle: "@savvysave_",
        display_name: "Savvy",
        ownership: "owned",
        default_trust_tier: "verified_creator",
        platforms: ["threads"],
        profile_urls: { threads: "https://www.threads.com/@savvysave_" },
        cities: ["taipei", "shanghai"],
      },
      {
        creator_id: "zeke_6973",
        creator_handle: "@zeke_6973",
        display_name: "拉拉熊 zeke",
        ownership: "external_public",
        default_trust_tier: "verified_creator",
        platforms: ["threads", "instagram"],
        profile_urls: { threads: "https://www.threads.com/@zeke_6973" },
        cities: ["taipei", "shanghai"],
      },
    ],
    places: [
      {
        savvy_place_id: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
        canonical_name: "蘭心餐廳",
        localized_names: {
          zh_hant: "蘭心餐廳",
          zh_hans: "兰心餐厅",
          en: "Lanxin Restaurant",
        },
        aliases: ["兰心餐厅(进贤路店)", "Lanxin"],
        category: "restaurant",
        amap_type_code: "050000",
        city: "shanghai",
        district: "黃浦區",
        address: "上海市黃浦區進賢路130號",
        nearest_transit: "陝西南路站 3 號出口步行約 6 分鐘",
        region_jurisdiction: "CN_MAINLAND",
        canonical_wgs84: { lat: 31.21941, lng: 121.45812 },
        display_gcj02: { lat: 31.21753, lng: 121.46261 },
        coord_precision: "rooftop",
        external_refs: {
          amap_id: "B00155LANXIN",
          google_place_id: null,
          apple_muid: null,
          overture_id: null,
          osm_id: null,
        },
        inbound_china_kit: {
          zh_taxi_card: "请带我去：兰心餐厅（上海市黄浦区进贤路130号）",
          nearest_metro_exit: "陕西南路站 3号口步行约6分钟",
          payment_support: ["alipay_foreign_card", "wechat_pay_foreign_card"],
          ordering_mode: "counter_verbal",
          booking_friction: "queue_number_on_site",
          amap_map_url: "https://uri.amap.com/marker?position=121.46261,31.21753",
        },
        unbiased_consensus: {
          summary: "多位創作者點名紅燒肉與油爆蝦道地，尖峰時段排隊時間偏長。",
          highlights: ["本幫紅燒肉與油爆蝦口碑穩定", "進賢路老店份量適合 2-4 人分食"],
          caveats: ["用餐尖峰現場排隊常超過 40 分鐘", "座位偏緊湊且不接受電話訂位"],
          anti_ad_badge: {
            zero_paid_ads: true,
            label_zh: "無業配過濾 · 已排除 1 則疑似業配",
            label_en: "Zero Paid Ads · 1 promotional post filtered",
            quarantined_count: 1,
            verified_source_count: 2,
          },
          source_count: 2,
          creator_count: 2,
          platform_breakdown: { threads: 1, xiaohongshu: 1 },
          freshness_updated_at: "2026-12-01T08:00:00.000Z",
          freshness_score: 0.94,
        },
        pack_version: "2026-12-03.1",
        updated_at: "2026-12-03T10:00:00.000Z",
      },
      {
        savvy_place_id: "svp_taipei_shuanglian_noodle_e5f6a7b8",
        canonical_name: "阿國切仔麵",
        localized_names: {
          zh_hant: "阿國切仔麵",
          zh_hans: "阿国切仔面",
          en: "A-Guo Noodles",
        },
        aliases: ["雙連阿國切仔麵"],
        category: "restaurant",
        amap_type_code: null,
        city: "taipei",
        district: "大同區",
        address: "台北市大同區民生西路81號",
        nearest_transit: "雙連站 2 號出口步行約 2 分鐘",
        region_jurisdiction: "TW",
        canonical_wgs84: { lat: 25.05784, lng: 121.51945 },
        display_gcj02: null,
        coord_precision: "rooftop",
        external_refs: {
          amap_id: null,
          google_place_id: "ChIJ_TAIPEI_AGUO_TEST",
          apple_muid: null,
          overture_id: null,
          osm_id: null,
        },
        inbound_china_kit: null,
        unbiased_consensus: {
          summary: "雙連站旁老字號切仔麵，油蔥湯頭清爽但內用座位不多。",
          highlights: ["油蔥乾麵與紅燒肉評價一致", "出雙連捷運站 2 分鐘即可抵達"],
          caveats: ["中午尖峰翻桌快但需排隊", "現金付款為主"],
          anti_ad_badge: {
            zero_paid_ads: true,
            label_zh: "無業配過濾",
            label_en: "Zero Paid Ads",
            quarantined_count: 0,
            verified_source_count: 1,
          },
          source_count: 1,
          creator_count: 1,
          platform_breakdown: { threads: 1 },
          freshness_updated_at: "2026-11-20T09:00:00.000Z",
          freshness_score: 0.88,
        },
        pack_version: "2026-12-03.1",
        updated_at: "2026-12-03T10:00:00.000Z",
      },
      {
        savvy_place_id: "svp_tokyo_koffee_mameya_99887766",
        canonical_name: "Koffee Mameya",
        localized_names: {
          zh_hant: "Koffee Mameya",
          zh_hans: "Koffee Mameya",
          en: "Koffee Mameya",
        },
        aliases: ["表參道 Koffee Mameya"],
        category: "cafe",
        amap_type_code: null,
        city: "tokyo",
        district: "Shibuya",
        address: "4-15-3 Jingumae, Shibuya-ku, Tokyo",
        nearest_transit: "Omotesando Station Exit A2, 5 min walk",
        region_jurisdiction: "GLOBAL",
        canonical_wgs84: { lat: 35.6673, lng: 139.7114 },
        display_gcj02: null,
        coord_precision: "rooftop",
        external_refs: {
          amap_id: null,
          google_place_id: "ChIJ_TOKYO_MAMEYA_TEST",
          apple_muid: "apple_muid_mameya",
          overture_id: null,
          osm_id: null,
        },
        inbound_china_kit: null,
        unbiased_consensus: {
          summary: "Standing coffee bar praised for bean curation; no seating and queues common.",
          highlights: ["Personalized single-origin consultation"],
          caveats: ["Standing only with 20-30 min weekend queue"],
          anti_ad_badge: {
            zero_paid_ads: true,
            label_zh: "無業配過濾",
            label_en: "Zero Paid Ads",
            quarantined_count: 0,
            verified_source_count: 1,
          },
          source_count: 1,
          creator_count: 1,
          platform_breakdown: { reddit: 1 },
          freshness_updated_at: "2026-11-18T08:00:00.000Z",
          freshness_score: 0.85,
        },
        pack_version: "2026-12-03.1",
        updated_at: "2026-12-03T10:00:00.000Z",
      },
    ],
    social_links: [
      {
        link_id: "psl_shanghai000001",
        savvy_place_id: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
        canonical_url: "https://www.threads.com/@zeke_6973/post/SH001",
        platform: "threads",
        creator_id: "zeke_6973",
        creator_handle: "@zeke_6973",
        creator_display_name: "拉拉熊 zeke",
        ownership: "external_public",
        trust_tier: "verified_creator",
        relation: "same_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: 420,
          replies: 32,
          reposts: 55,
          views: null,
          saves: null,
          engagement_score: 82,
          is_viral_threshold_met: true,
        },
        evidence_quote: "紅燒肉與油爆蝦穩定好吃，但晚餐尖峰需早到現場取號。",
        extracted_facts: {
          signature_items: ["紅燒肉", "油爆蝦"],
          price_note: "人均約 RMB 120",
          hours_note: "11:00-14:00, 17:00-21:30",
          transit_note: "陝西南路站 3 號出口",
          caveat_notes: ["尖峰排隊超過 40 分鐘"],
        },
        source_title: "上海進賢路老店實吃心得",
        published_at: "2026-12-01T08:00:00.000Z",
        freshness_weight: 0.96,
        attribution_required: true,
        media_rehosted: false,
      },
      {
        link_id: "psl_shanghai000002",
        savvy_place_id: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
        canonical_url: "https://www.xiaohongshu.com/explore/65a1b2c3d4e5f6a7b8c9d0e1",
        platform: "xiaohongshu",
        creator_id: "shanghai_eater",
        creator_handle: "@shanghai_eater",
        creator_display_name: "滬上食記",
        ownership: "external_viral",
        trust_tier: "verified_viral",
        relation: "mentions_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: 1500,
          replies: 84,
          reposts: 120,
          views: 42000,
          saves: 980,
          engagement_score: 91,
          is_viral_threshold_met: true,
        },
        evidence_quote: "實測 17:00 開門前到最穩，超過 18:00 就要等一小時。",
        extracted_facts: {
          signature_items: ["油爆蝦"],
          price_note: null,
          hours_note: null,
          transit_note: null,
          caveat_notes: ["18:00 後候位久"],
        },
        source_title: "進賢路三家本幫菜避雷",
        published_at: "2026-11-28T06:00:00.000Z",
        freshness_weight: 0.92,
        attribution_required: true,
        media_rehosted: false,
      },
      {
        link_id: "psl_shanghai999999",
        savvy_place_id: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
        canonical_url: "https://www.instagram.com/p/SHILLAD01/",
        platform: "instagram",
        creator_id: "paid_promo_acct",
        creator_handle: "@paid_promo_acct",
        creator_display_name: "團購開箱王",
        ownership: "external_viral",
        trust_tier: "quarantine",
        relation: "same_place",
        anti_shill_flags: ["sponsored_hashtag", "promo_code_or_affiliate_shill"],
        virality_signals: {
          likes: 2200,
          replies: 10,
          reposts: 5,
          views: null,
          saves: null,
          engagement_score: 50,
          is_viral_threshold_met: true,
        },
        evidence_quote: "#業配 輸入折扣碼享 9 折優惠！",
        extracted_facts: {
          signature_items: [],
          price_note: null,
          hours_note: null,
          transit_note: null,
          caveat_notes: [],
        },
        source_title: "超浮誇業配貼文",
        published_at: "2026-12-02T10:00:00.000Z",
        freshness_weight: 0.98,
        attribution_required: true,
        media_rehosted: false,
      },
      {
        link_id: "psl_taipei00000001",
        savvy_place_id: "svp_taipei_shuanglian_noodle_e5f6a7b8",
        canonical_url: "https://www.threads.com/@savvysave_/post/TW001",
        platform: "threads",
        creator_id: "savvysave_",
        creator_handle: "@savvysave_",
        creator_display_name: "Savvy",
        ownership: "owned",
        trust_tier: "verified_creator",
        relation: "mentions_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: 310,
          replies: 18,
          reposts: 44,
          views: null,
          saves: null,
          engagement_score: 76,
          is_viral_threshold_met: false,
        },
        evidence_quote: "雙連站 2 號出口步行 2 分鐘，切仔麵與紅燒肉都穩定。",
        extracted_facts: {
          signature_items: ["切仔麵", "紅燒肉"],
          price_note: "NT$60-150",
          hours_note: "11:00-20:00",
          transit_note: "雙連站 2 號出口",
          caveat_notes: ["現金為主"],
        },
        source_title: "雙連站 5 家必吃清單",
        published_at: "2026-11-20T09:00:00.000Z",
        freshness_weight: 0.88,
        attribution_required: false,
        media_rehosted: false,
      },
      {
        link_id: "psl_tokyo000000001",
        savvy_place_id: "svp_tokyo_koffee_mameya_99887766",
        canonical_url: "https://www.reddit.com/r/JapanTravel/comments/abc123/mameya",
        platform: "reddit",
        creator_id: "coffee_traveler",
        creator_handle: "@coffee_traveler",
        creator_display_name: "coffee_traveler",
        ownership: "external_viral",
        trust_tier: "verified_viral",
        relation: "same_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: 640,
          replies: 71,
          reposts: null,
          views: null,
          saves: null,
          engagement_score: 84,
          is_viral_threshold_met: true,
        },
        evidence_quote: "Great bean advice, standing only; expect a 25 min line on Saturdays.",
        extracted_facts: {
          signature_items: ["Single-origin pour-over"],
          price_note: null,
          hours_note: null,
          transit_note: null,
          caveat_notes: ["Standing only"],
        },
        source_title: "Best coffee bars in Shibuya/Omotesando",
        published_at: "2026-11-18T08:00:00.000Z",
        freshness_weight: 0.85,
        attribution_required: true,
        media_rehosted: false,
      },
    ],
    ...overrides,
  };
  return base;
}

test("anti-ad quarantine boundary: quarantine and flagged links never leak into public links", () => {
  const pack = makeSamplePack();
  // Even if a malicious/corrupted row claims verified_creator while carrying anti_shill_flags,
  // parsePlaceSocialLink forces it to quarantine and filterPublicSocialLinks drops it.
  const disguisedAd = parsePlaceSocialLink({
    ...pack.social_links[0],
    link_id: "psl_disguisedad01",
    canonical_url: "https://www.threads.com/@shill/post/AD99",
    trust_tier: "verified_creator",
    anti_shill_flags: ["opening_promo_burst"],
  });
  assert.equal(disguisedAd.trust_tier, "quarantine");

  const filtered = filterPublicSocialLinks([...pack.social_links, disguisedAd]);
  assert.equal(filtered.length, 4);
  assert.ok(filtered.every((link) => link.trust_tier === "verified_creator" || link.trust_tier === "verified_viral"));
  assert.ok(filtered.every((link) => link.anti_shill_flags.length === 0));
  assert.ok(!filtered.some((link) => link.link_id === "psl_shanghai999999"));
  assert.ok(!filtered.some((link) => link.link_id === "psl_disguisedad01"));
});

test("multi-region coordinate and inbound China kit contract across CN_MAINLAND, TW, HK_MO, GLOBAL", () => {
  const pack = makeSamplePack();
  const shanghai = pack.places[0];
  const taipei = pack.places[1];
  const tokyo = pack.places[2];

  // Valid across all jurisdictions
  assert.equal(parseCanonicalPlace(shanghai).display_gcj02?.lat, 31.21753);
  assert.equal(parseCanonicalPlace(taipei).display_gcj02, null);
  assert.equal(parseCanonicalPlace(tokyo).display_gcj02, null);

  // CN_MAINLAND missing display_gcj02 or inbound_china_kit must fail
  assert.throws(
    () => parseCanonicalPlace({ ...shanghai, display_gcj02: null }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () => parseCanonicalPlace({ ...shanghai, inbound_china_kit: null }),
    CanonicalSocialPlacesInputError,
  );

  // TW / HK_MO / GLOBAL must reject non-null display_gcj02 and non-null inbound_china_kit
  for (const jurisdiction of ["TW", "HK_MO", "GLOBAL"] as const) {
    assert.throws(
      () =>
        parseCanonicalPlace({
          ...taipei,
          region_jurisdiction: jurisdiction,
          display_gcj02: { lat: 25.05, lng: 121.52 },
        }),
      CanonicalSocialPlacesInputError,
    );
    assert.throws(
      () =>
        parseCanonicalPlace({
          ...taipei,
          region_jurisdiction: jurisdiction,
          inbound_china_kit: shanghai.inbound_china_kit,
        }),
      CanonicalSocialPlacesInputError,
    );
  }
});

test("external copyright safety rejects rehosted media, missing attribution, or >160 char quote", () => {
  const externalLink = makeSamplePack().social_links[0];
  assert.throws(
    () => parsePlaceSocialLink({ ...externalLink, media_rehosted: true }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () => parsePlaceSocialLink({ ...externalLink, attribution_required: false }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () => parsePlaceSocialLink({ ...externalLink, evidence_quote: "a".repeat(161) }),
    CanonicalSocialPlacesInputError,
  );
});

test("creator filter normalization matches @savvysave_, savvysave, and zeke_6973 variants", () => {
  assert.equal(normalizeCreatorFilter("@savvysave_"), "savvysave_");
  assert.equal(normalizeCreatorFilter("savvysave"), "savvysave");
  assert.equal(normalizeCreatorFilter(" @ZEKE_6973 "), "zeke_6973");
  assert.equal(creatorMatchesFilter("savvysave_", "@savvysave_", "savvysave"), true);
  assert.equal(creatorMatchesFilter("savvysave_", "@savvysave_", "savvysave_"), true);
  assert.equal(creatorMatchesFilter("zeke_6973", "@zeke_6973", "zeke_6973"), true);
  assert.equal(creatorMatchesFilter("zeke_6973", "@zeke_6973", "savvysave"), false);
  assert.throws(() => normalizeCreatorFilter("bad creator!"), CanonicalSocialPlacesInputError);
});

test("file-backed store serves creator filtering, multi-region search, and zero quarantine rows", async () => {
  const dir = await mkdtemp(join(tmpdir(), "savvy-canonical-test-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify(makeSamplePack()), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);

    // Full listing excludes quarantine link everywhere
    const all = await store.listPlaces({});
    assert.equal(all.source, "pack_file");
    assert.equal(all.total, 3);
    assert.equal(all.policy.quarantine_excluded_from_public, true);
    for (const place of all.places) {
      assert.ok(place.social_links.every((l) => String(l.trust_tier) !== "quarantine"));
      assert.ok(place.unbiased_consensus.anti_ad_badge.zero_paid_ads);
    }
    const serialized = JSON.stringify(all);
    assert.doesNotMatch(serialized, /"notes"\s*:/);

    // Creator filter: ?creator=savvysave -> matches @savvysave_ Taipei place
    const savvyOnly = await store.listPlaces({ creator: "savvysave" });
    assert.equal(savvyOnly.total, 1);
    assert.equal(savvyOnly.places[0]?.savvy_place_id, "svp_taipei_shuanglian_noodle_e5f6a7b8");
    assert.equal(savvyOnly.places[0]?.display_gcj02, null);

    // Creator filter: ?creator=zeke_6973 -> matches Shanghai place with only zeke's link
    const zekeOnly = await store.listPlaces({ creator: "zeke_6973" });
    assert.equal(zekeOnly.total, 1);
    assert.equal(zekeOnly.places[0]?.savvy_place_id, "svp_shanghai_lanxin_restaurant_a1b2c3d4");
    assert.equal(zekeOnly.places[0]?.social_links.length, 1);
    assert.equal(zekeOnly.places[0]?.social_links[0]?.creator_handle, "@zeke_6973");
    assert.equal(zekeOnly.places[0]?.unbiased_consensus.anti_ad_badge.quarantined_count, 1);

    // Match by amap_id (breaking google_place_id-only coupling!)
    const amapMatch = await store.matchPlace({ amapId: "B00155LANXIN" });
    assert.equal(amapMatch?.place.savvy_place_id, "svp_shanghai_lanxin_restaurant_a1b2c3d4");
    assert.equal(amapMatch?.place.social_links.length, 2);

    // Match by alias + city
    const aliasMatch = await store.matchPlace({ name: "兰心餐厅(进贤路店)", city: "shanghai" });
    assert.equal(aliasMatch?.place.savvy_place_id, "svp_shanghai_lanxin_restaurant_a1b2c3d4");

    // Consensus endpoint payload
    const consensus = await store.getConsensus("svp_shanghai_lanxin_restaurant_a1b2c3d4");
    assert.equal(consensus?.social_links.length, 2);
    assert.equal(consensus?.inbound_china_kit?.ordering_mode, "counter_verbal");

    // Creators catalog excludes quarantined accounts
    const creators = await store.listCreators();
    assert.ok(creators.creators.some((c) => c.creator_id === "savvysave_"));
    assert.ok(creators.creators.some((c) => c.creator_id === "zeke_6973"));
    assert.ok(!creators.creators.some((c) => c.creator_id === "paid_promo_acct"));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("HTTP router serves public canonical endpoints and validates inputs cleanly", async () => {
  const dir = await mkdtemp(join(tmpdir(), "savvy-canonical-http-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify(makeSamplePack()), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);

    const listRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places"],
      url: new URL("https://api.example/public/v0/places?creator=zeke_6973&city=shanghai"),
      store,
    });
    assert.equal(listRes.statusCode, 200);
    assert.equal(listRes.body.total, 1);

    const detailRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places", "svp_shanghai_lanxin_restaurant_a1b2c3d4"],
      url: new URL("https://api.example/public/v0/places/svp_shanghai_lanxin_restaurant_a1b2c3d4"),
      store,
    });
    assert.equal(detailRes.statusCode, 200);

    const consensusRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places", "svp_shanghai_lanxin_restaurant_a1b2c3d4", "consensus"],
      url: new URL("https://api.example/public/v0/places/svp_shanghai_lanxin_restaurant_a1b2c3d4/consensus"),
      store,
    });
    assert.equal(consensusRes.statusCode, 200);
    assert.equal(consensusRes.body.savvy_place_id, "svp_shanghai_lanxin_restaurant_a1b2c3d4");

    const matchRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places", "match"],
      url: new URL("https://api.example/public/v0/places/match?amap_id=B00155LANXIN"),
      store,
    });
    assert.equal(matchRes.statusCode, 200);

    const creatorsRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["creators"],
      url: new URL("https://api.example/public/v0/creators"),
      store,
    });
    assert.equal(creatorsRes.statusCode, 200);

    const badMethod = await evaluatePublicCanonicalPlacesRequest({
      method: "POST",
      segments: ["places"],
      url: new URL("https://api.example/public/v0/places"),
      store,
    });
    assert.equal(badMethod.statusCode, 405);

    const badId = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places", "invalid-id"],
      url: new URL("https://api.example/public/v0/places/invalid-id"),
      store,
    });
    assert.equal(badId.statusCode, 400);

    const missing = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places", "svp_taipei_missing_place_0000"],
      url: new URL("https://api.example/public/v0/places/svp_taipei_missing_place_0000"),
      store,
    });
    assert.equal(missing.statusCode, 404);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("Postgres store enforces SQL-level quarantine exclusion, idempotent import, and hybrid fallback", async () => {
  const executedSql: string[] = [];
  const fakeClient = {
    query: async (sql: string) => {
      executedSql.push(sql);
      return { rows: [] };
    },
    release: () => {},
  };
  const fakePool = {
    query: async (sql: string) => {
      executedSql.push(sql);
      if (sql.includes("from canonical_places limit 1")) {
        const err = new Error("relation canonical_places does not exist") as Error & { code: string };
        err.code = "42P01";
        throw err;
      }
      return { rows: [] };
    },
    connect: async () => fakeClient as never,
  };

  const pack = parseCanonicalSocialPlacePack(makeSamplePack());
  const pgStore = new PgCanonicalSocialPlacesStore(fakePool as never);
  const report = await pgStore.importPack(fakePool as never, pack);
  assert.equal(report.places_upserted, 3);
  assert.equal(report.verified_links_upserted, 4);
  assert.equal(report.quarantined_links_upserted, 1);
  assert.ok(executedSql[0] === "begin");
  assert.ok(executedSql.at(-1) === "commit");
  assert.ok(executedSql.some((s) => s.includes("on conflict (savvy_place_id) do update")));
  assert.ok(executedSql.some((s) => s.includes("on conflict (savvy_place_id, canonical_url) do update")));

  // Verify SQL query for reading links strictly excludes quarantine
  executedSql.length = 0;
  await pgStore.getPlace("svp_shanghai_lanxin_restaurant_a1b2c3d4");
  const linksSelect = executedSql.find((s) => s.includes("from place_social_links"));
  assert.ok(linksSelect);
  assert.match(linksSelect, /trust_tier in \('verified_creator', 'verified_viral'\)/i);
  assert.match(linksSelect, /cardinality\(anti_shill_flags\) = 0/i);

  // Hybrid store falls back gracefully to file store when PG table is not migrated yet (42P01)
  const dir = await mkdtemp(join(tmpdir(), "savvy-canonical-hybrid-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify(makeSamplePack()), "utf8");
    const hybrid = new HybridCanonicalSocialPlacesStore(
      pgStore,
      new FileCanonicalSocialPlacesStore(packPath),
    );
    const res = await hybrid.listPlaces({ city: "shanghai" });
    assert.equal(res.source, "pack_file");
    assert.equal(res.total, 1);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("canonical-social-places.sql follows additive privacy conventions and importer dry-run succeeds", async () => {
  const sql = await readFile(
    new URL("../sql/canonical-social-places.sql", import.meta.url),
    "utf8",
  );
  assert.match(sql, /Never run on boot/i);
  assert.match(sql, /^begin;/m);
  assert.match(sql, /^commit;/m);
  assert.doesNotMatch(sql, /^\s*drop\b/im);
  for (const table of ["canonical_places", "canonical_place_aliases", "place_social_links"]) {
    assert.match(sql, new RegExp(`create table if not exists ${table}\\b`, "i"));
    assert.match(sql, new RegExp(`alter table ${table} enable row level security;`, "i"));
    assert.match(sql, new RegExp(`revoke all privileges on table ${table} from public;`, "i"));
  }
  assert.match(sql, /canonical_places_jurisdiction_coords_kit_check/);
  assert.match(sql, /place_social_links_anti_shill_quarantine_check/);
  assert.match(sql, /place_social_links_external_copyright_check/);

  // Importer CLI --dry-run smoke test
  const dir = await mkdtemp(join(tmpdir(), "savvy-canonical-cli-"));
  const packPath = join(dir, "pack.json");
  const backendRoot = fileURLToPath(new URL("..", import.meta.url));
  try {
    await writeFile(packPath, JSON.stringify(makeSamplePack()), "utf8");
    const { code, stdout, stderr } = await new Promise<{
      code: number;
      stdout: string;
      stderr: string;
    }>((resolvePromise, rejectPromise) => {
      const child = spawn(
        "npx",
        ["tsx", "scripts/importCanonicalPack.ts", packPath, "--dry-run"],
        { cwd: backendRoot, stdio: ["ignore", "pipe", "pipe"] },
      );
      let stdout = "";
      let stderr = "";
      child.stdout.on("data", (chunk) => {
        stdout += chunk;
      });
      child.stderr.on("data", (chunk) => {
        stderr += chunk;
      });
      child.on("error", rejectPromise);
      child.on("close", (exitCode) => resolvePromise({ code: exitCode ?? 1, stdout, stderr }));
    });
    assert.equal(code, 0, stderr);
    const parsed = JSON.parse(stdout) as Record<string, unknown>;
    assert.equal(parsed.mode, "dry_run");
    assert.equal(parsed.places_validated, 3);
    assert.equal(parsed.verified_links, 4);
    assert.equal(parsed.quarantined_links, 1);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("bbox viewport filtering, pagination, social_only, and place_info/cover_image sanitization work across file and PG stores", async () => {
  const dir = await mkdtemp(join(tmpdir(), "savvy-canonical-bbox-"));
  const packPath = join(dir, "pack.json");
  const sample = makeSamplePack();
  (sample.places[0] as Record<string, unknown>).place_info = {
    opening_hours: "11:00-21:00",
    phone: "+86-21-6215-7018",
    website: "https://maps.google.com/should-be-stripped",
    official_socials: [
      "https://www.instagram.com/lanxin_shanghai/",
      "https://places.googleapis.com/forbidden",
    ],
  };
  (sample.places[0] as Record<string, unknown>).cover_image = {
    url: "https://upload.wikimedia.org/wikipedia/commons/thumb/a/a1/Example.jpg/800px-Example.jpg",
    source: "wikimedia_commons",
    license: "CC BY-SA",
    attribution: "Contributor",
  };

  try {
    await writeFile(packPath, JSON.stringify(sample), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);

    // 1. Valid Taipei bbox returns only Taipei place
    const twRes = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places"],
      url: new URL("https://api.example/public/v0/places?bbox=24.9,121.3,25.2,121.7&limit=10&offset=0"),
      store,
    });
    assert.equal(twRes.statusCode, 200);
    assert.equal(twRes.body.total, 1);
    assert.equal(twRes.body.has_more, false);
    assert.equal(twRes.body.next_offset, null);

    // 2. Pagination offset/has_more/next_offset across all 3 places
    const page1 = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places"],
      url: new URL("https://api.example/public/v0/places?limit=2&offset=0"),
      store,
    });
    assert.equal(page1.statusCode, 200);
    assert.equal(page1.body.total, 3);
    assert.equal(page1.body.has_more, true);
    assert.equal(page1.body.next_offset, 2);
    assert.equal((page1.body.places as unknown[]).length, 2);

    const page2 = await evaluatePublicCanonicalPlacesRequest({
      method: "GET",
      segments: ["places"],
      url: new URL("https://api.example/public/v0/places?limit=2&offset=2"),
      store,
    });
    assert.equal(page2.statusCode, 200);
    assert.equal(page2.body.has_more, false);
    assert.equal(page2.body.next_offset, null);
    assert.equal((page2.body.places as unknown[]).length, 1);

    // 3. Invalid bbox / negative offset rejected cleanly with 400
    for (const badQs of [
      "bbox=25.2,121.3,24.9,121.7", // minLat > maxLat
      "bbox=bad,1,2,3",
      "bbox=1,2,3",
      "offset=-1",
    ]) {
      const badRes = await evaluatePublicCanonicalPlacesRequest({
        method: "GET",
        segments: ["places"],
        url: new URL(`https://api.example/public/v0/places?${badQs}`),
        store,
      });
      assert.equal(badRes.statusCode, 400, `Expected 400 for ${badQs}`);
    }

    // 4. place_info strips forbidden Google URLs while keeping safe IG/phone/hours and Wikimedia cover_image
    const detail = await store.getPlace("svp_shanghai_lanxin_restaurant_a1b2c3d4");
    assert.ok(detail);
    assert.equal(detail.place.place_info?.website, null);
    assert.deepEqual(detail.place.place_info?.official_socials, [
      "https://www.instagram.com/lanxin_shanghai/",
    ]);
    assert.equal(detail.place.cover_image?.source, "wikimedia_commons");

    // 5. PgCanonicalSocialPlacesStore pushes bbox + limit + offset down into SQL (no full-table scan)
    const pgQueries: Array<{ sql: string; params: unknown[] | undefined }> = [];
    const fakeDb = {
      query: async (sql: string, params?: unknown[]) => {
        pgQueries.push({ sql, params });
        if (sql.includes("count(*)::int as total")) return { rows: [{ total: 0 }] };
        return { rows: [] };
      },
    };
    const pgStore = new PgCanonicalSocialPlacesStore(fakeDb as never);
    await pgStore.listPlaces({
      bbox: { minLat: 24.9, minLng: 121.3, maxLat: 25.2, maxLng: 121.7 },
      socialOnly: true,
      limit: 50,
      offset: 100,
    });
    const selectPlaceSql = pgQueries.find((q) => q.sql.includes("limit $"))?.sql ?? "";
    assert.match(selectPlaceSql, /cp\.wgs84_lat between \$1 and \$2 and cp\.wgs84_lng between \$3 and \$4/i);
    assert.match(selectPlaceSql, /source_count.*> 0/i);
    assert.match(selectPlaceSql, /limit \$5 offset \$6/i);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

// ============================================================================
// Deep Hardening Pillar 3 & Pillar 4: Seeded Property & Counterexample Suites
// ============================================================================

function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hasLoneSurrogate(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff) {
      const next = i + 1 < value.length ? value.charCodeAt(i + 1) : 0;
      if (next < 0xdc00 || next > 0xdfff) return true;
      i += 1;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      return true;
    }
  }
  return false;
}

test("P3-CSP-01: SQL CHECK constraints (link_id, relation, creator_handle, pack_version, canonical_url) hold across 250 seeded inputs", () => {
  const rng = mulberry32(0x5a770001);
  const sample = makeSamplePack();
  const baseLink = sample.social_links[0]!;
  const basePlace = sample.places[1]!;

  const sqlLinkIdRe = /^psl_[a-z0-9]{12,32}$/;
  const sqlCreatorHandleRe = /^@[A-Za-z0-9._-]+$/;
  const sqlCanonicalUrlRe = /^https?:\/\//;
  const alphaLower = "abcdefghijklmnopqrstuvwxyz0123456789";
  const badChars = ["A", "Z", " ", "!", "%", "台", "-", "_"];

  for (let i = 0; i < 250; i += 1) {
    // 1. link_id regex ^psl_[a-z0-9]{12,32}$
    const len = Math.floor(rng() * 40);
    const injectBad = rng() < 0.35;
    let body = "";
    for (let j = 0; j < len; j += 1) {
      body += injectBad && j === Math.floor(len / 2)
        ? badChars[Math.floor(rng() * badChars.length)]
        : alphaLower[Math.floor(rng() * alphaLower.length)];
    }
    const prefix = rng() < 0.15 ? "lnk_" : "psl_";
    const candidateLinkId = `${prefix}${body}`;
    if (sqlLinkIdRe.test(candidateLinkId)) {
      const parsed = parsePlaceSocialLink({ ...baseLink, link_id: candidateLinkId });
      assert.equal(parsed.link_id, candidateLinkId);
    } else {
      assert.throws(
        () => parsePlaceSocialLink({ ...baseLink, link_id: candidateLinkId }),
        CanonicalSocialPlacesInputError,
      );
    }

    // 2. relation enum
    const rel = rng() < 0.4 ? "same_place" : rng() < 0.8 ? "mentions_place" : `other_${i}`;
    if (rel === "same_place" || rel === "mentions_place") {
      assert.equal(parsePlaceSocialLink({ ...baseLink, relation: rel }).relation, rel);
    } else {
      assert.throws(
        () => parsePlaceSocialLink({ ...baseLink, relation: rel }),
        CanonicalSocialPlacesInputError,
      );
    }

    // 3. creator_handle ASCII regex
    const handleSamples = [
      `@user_${i}`,
      `@User.Name-${i}`,
      `no_at_${i}`,
      `@unicode_台灣_${i}`,
      `@bad%20handle_${i}`,
      `@${"a".repeat(80)}`,
    ];
    const handle = handleSamples[i % handleSamples.length]!;
    if (sqlCreatorHandleRe.test(handle) && handle.length <= 80) {
      const parsed = parsePlaceSocialLink({
        ...baseLink,
        creator_handle: handle,
        creator_id: undefined,
      });
      assert.match(parsed.creator_handle, sqlCreatorHandleRe);
      assert.match(parsed.creator_id, /^[a-z0-9._-]+$/);
    } else {
      assert.throws(
        () => parsePlaceSocialLink({ ...baseLink, creator_handle: handle, creator_id: undefined }),
        CanonicalSocialPlacesInputError,
      );
    }

    // 4. pack_version NOT NULL / non-blank
    const badPackVersions = ["", "   ", "\t\n", null, undefined, "v".repeat(65)];
    if (i % 6 === 0) {
      const badPv = badPackVersions[Math.floor(rng() * badPackVersions.length)];
      assert.throws(
        () => parseCanonicalPlace({ ...basePlace, pack_version: badPv }),
        CanonicalSocialPlacesInputError,
      );
    }

    // 5. Counterexample fix: uppercase HTTPS:// scheme normalized to lowercase for Postgres case-sensitive `~ '^https?://'`
    const mixedUrl = i % 2 === 0
      ? `HTTPS://www.threads.com/@zeke_6973/post/CASE${i}`
      : `HtTp://example.com/review/${i}`;
    const parsedUrlLink = parsePlaceSocialLink({ ...baseLink, canonical_url: mixedUrl });
    assert.match(parsedUrlLink.canonical_url, sqlCanonicalUrlRe);
  }
});

test("P3-CSP-02: safeSliceUtf16 and evidence_quote <= 160 UTF-16 code units never split surrogate pairs across 300 seeded emoji/CJK inputs", () => {
  const rng = mulberry32(0x5a770002);
  const alphabet = ["a", "B", "拉", "麵", " ", "🍜", "🔥", "🥟", "🇹🇼", "🧋", "✨"];
  const baseLink = makeSamplePack().social_links[0]!;

  for (let i = 0; i < 300; i += 1) {
    const tokenCount = 1 + Math.floor(rng() * 140);
    let text = "";
    for (let j = 0; j < tokenCount; j += 1) {
      text += alphabet[Math.floor(rng() * alphabet.length)];
    }
    const maxLen = Math.floor(rng() * 180);
    const sliced = safeSliceUtf16(text, maxLen);
    assert.ok(sliced.length <= maxLen, `UTF-16 length ${sliced.length} > ${maxLen}`);
    assert.ok(Array.from(sliced).length <= maxLen, `code points exceeded ${maxLen}`);
    assert.equal(hasLoneSurrogate(sliced), false, `lone surrogate detected for maxLen=${maxLen}`);
  }

  // Explicit counterexample: 81 astral emoji = 81 Postgres code points, 162 UTF-16 code units -> rejected for external links!
  const emoji81 = "🍜".repeat(81);
  assert.equal(Array.from(emoji81).length, 81);
  assert.equal(emoji81.length, 162);
  assert.throws(
    () => parsePlaceSocialLink({ ...baseLink, evidence_quote: emoji81 }),
    CanonicalSocialPlacesInputError,
  );
  // 80 astral emoji = 160 UTF-16 code units -> accepted!
  const emoji80 = "🍜".repeat(80);
  assert.equal(emoji80.length, 160);
  assert.equal(parsePlaceSocialLink({ ...baseLink, evidence_quote: emoji80 }).evidence_quote.length, 160);
});

test("P3-CSP-03: malformed percent-encoding never throws URIError 500 and oversized savvy_place_id is rejected across 200 seeded inputs", async () => {
  const rng = mulberry32(0x5a770003);
  const dir = await mkdtemp(join(tmpdir(), "savvy-p3-uri-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify(makeSamplePack()), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);
    const malformedSeeds = [
      "%", "%2", "%ZZ", "%E0%A4%A", "%c0%af", "svp_taipei_%GG_1234",
      "svp_a_b%", "%u0020", "svp_taipei_test_%E0%80", `svp_${"a".repeat(160)}_tail`,
    ];

    for (let i = 0; i < 200; i += 1) {
      const seg = i < malformedSeeds.length
        ? malformedSeeds[i]!
        : `svp_${Math.floor(rng() * 1000)}_%${String.fromCharCode(71 + Math.floor(rng() * 20))}${Math.floor(rng() * 9)}`;
      for (const segments of [["places", seg], ["places", seg, "consensus"]]) {
        const res = await evaluatePublicCanonicalPlacesRequest({
          method: "GET",
          segments,
          url: new URL("https://api.example/public/v0/places/placeholder"),
          store,
        });
        assert.equal(res.statusCode, 400, `expected 400 for segment ${seg}`);
      }
    }

    // Direct isValidSavvyPlaceId length bound check
    assert.equal(isValidSavvyPlaceId(`svp_${"a".repeat(150)}_ok`), true);
    assert.equal(isValidSavvyPlaceId(`svp_${"a".repeat(156)}_toolong`), false);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("P3-CSP-04: parseBboxString rejects empty Null-Island segments and out-of-bounds/inverted boxes across 250 seeded cases", () => {
  const rng = mulberry32(0x5a770004);
  // Explicit counterexamples that previously coerced Number("") === 0!
  for (const nullIsland of [",,,", " , , , ", "24.9,,25.2,121.7", ",121.3,25.2,121.7", "24.9,121.3,25.2,"]) {
    assert.throws(() => parseBboxString(nullIsland), CanonicalSocialPlacesInputError, `should reject ${nullIsland}`);
  }

  for (let i = 0; i < 250; i += 1) {
    const minLat = -110 + rng() * 220;
    const maxLat = -110 + rng() * 220;
    const minLng = -200 + rng() * 400;
    const maxLng = -200 + rng() * 400;
    const raw = `${minLat.toFixed(4)},${minLng.toFixed(4)},${maxLat.toFixed(4)},${maxLng.toFixed(4)}`;
    const valid =
      minLat >= -90 && maxLat <= 90 && minLng >= -180 && maxLng <= 180 &&
      minLat <= maxLat && minLng <= maxLng;
    if (valid) {
      const box = parseBboxString(raw);
      assert.ok(box.minLat <= box.maxLat && box.minLng <= box.maxLng);
    } else {
      assert.throws(() => parseBboxString(raw), CanonicalSocialPlacesInputError);
    }
  }
});

test("P3-CSP-05: CN_MAINLAND GCJ-02 + inbound_china_kit non-null & non-mainland strictly-null invariant across 200 seeded places", () => {
  const rng = mulberry32(0x5a770005);
  const sample = makeSamplePack();
  const cnBase = sample.places[0]!;
  const twBase = sample.places[1]!;

  for (let i = 0; i < 200; i += 1) {
    const jurisdiction = REGION_JURISDICTIONS[i % REGION_JURISDICTIONS.length]!;
    const hasGcj = rng() < 0.5;
    const hasKit = rng() < 0.5;
    const candidate = {
      ...(jurisdiction === "CN_MAINLAND" ? cnBase : twBase),
      savvy_place_id: `svp_prop_jur_${i}`,
      region_jurisdiction: jurisdiction,
      display_gcj02: hasGcj ? { lat: 31.2 + rng() * 0.1, lng: 121.4 + rng() * 0.1 } : null,
      inbound_china_kit: hasKit ? cnBase.inbound_china_kit : null,
    };

    const shouldPass = jurisdiction === "CN_MAINLAND" ? hasGcj && hasKit : !hasGcj && !hasKit;
    if (shouldPass) {
      const parsed = parseCanonicalPlace(candidate);
      if (jurisdiction === "CN_MAINLAND") {
        assert.notEqual(parsed.display_gcj02, null);
        assert.notEqual(parsed.inbound_china_kit, null);
      } else {
        assert.equal(parsed.display_gcj02, null);
        assert.equal(parsed.inbound_china_kit, null);
      }
    } else {
      assert.throws(() => parseCanonicalPlace(candidate), CanonicalSocialPlacesInputError);
    }
  }
});

test("P3-CSP-06: PgCanonicalSocialPlacesStore creator SQL matches @handle and trailing-underscore bare ID, and escapes ILIKE wildcards", async () => {
  const captured: Array<{ sql: string; params: unknown[] | undefined }> = [];
  const fakeDb = {
    query: async (sql: string, params?: unknown[]) => {
      captured.push({ sql, params });
      if (sql.includes("count(*)::int")) return { rows: [{ total: 0 }] };
      return { rows: [] };
    },
  };
  const pgStore = new PgCanonicalSocialPlacesStore(fakeDb as never);
  await pgStore.listPlaces({ creator: "@savvysave", q: "100%_ramen\\shop" });

  const selectQuery = captured.find((q) => q.sql.includes("limit $"));
  assert.ok(selectQuery);
  assert.ok(selectQuery.params?.includes("savvysave"));
  assert.ok(selectQuery.params?.includes("@savvysave"));
  assert.match(selectQuery.sql, /rtrim\(l\.creator_id,\s*'_'\)/i);
  assert.ok(selectQuery.params?.includes("%100\\%\\_ramen\\\\shop%"));
  assert.match(selectQuery.sql, /escape '\\'/i);
});

test("P4-CSP-07: Indexed FileCanonicalSocialPlacesStore matches brute-force oracle across 200 seeded multi-filter queries and zero quarantine leaks", async () => {
  const rng = mulberry32(0x5a770007);
  const sample = makeSamplePack();
  const cnTemplate = sample.places[0]!;
  const twTemplate = sample.places[1]!;
  const linkTemplate = sample.social_links[0]!;

  const cities = ["taipei", "shanghai", "tokyo", "tainan"];
  const creatorPool = ["savvysave_", "zeke_6973", "ramen_hunter", "cafe_walker"];
  const places: CanonicalPlace[] = [];
  const links: PlaceSocialLink[] = [];

  for (let i = 0; i < 120; i += 1) {
    const city = cities[i % cities.length]!;
    const jurisdiction = city === "shanghai" ? "CN_MAINLAND" : city === "tokyo" ? "GLOBAL" : "TW";
    const category = CANONICAL_PLACE_CATEGORIES[i % CANONICAL_PLACE_CATEGORIES.length]!;
    const lat = 22 + rng() * 14;
    const lng = 120 + rng() * 20;
    const pid = `svp_${city}_place_${String(i).padStart(4, "0")}`;
    const srcCount = i % 3 === 0 ? 0 : 1 + (i % 3);
    places.push({
      ...(jurisdiction === "CN_MAINLAND" ? cnTemplate : twTemplate),
      savvy_place_id: pid,
      canonical_name: `TestPlace_${i}_${city}`,
      localized_names: { zh_hant: `測試店${i}`, zh_hans: `测试店${i}`, en: `Place ${i}` },
      aliases: i % 4 === 0 ? [`Alias_${i}`] : [],
      category,
      city,
      region_jurisdiction: jurisdiction,
      canonical_wgs84: { lat, lng },
      display_gcj02: jurisdiction === "CN_MAINLAND" ? { lat: lat + 0.002, lng: lng + 0.004 } : null,
      inbound_china_kit: jurisdiction === "CN_MAINLAND" ? cnTemplate.inbound_china_kit : null,
      external_refs: {
        amap_id: i % 5 === 0 ? `AMAP_${i % 15}` : null,
        google_place_id: i % 6 === 0 ? `GPLACE_${i % 12}` : null, // intentional duplicate refs to prove bucket completeness
        apple_muid: null,
        overture_id: null,
        osm_id: null,
      },
      unbiased_consensus: {
        ...twTemplate.unbiased_consensus,
        source_count: srcCount,
        creator_count: srcCount,
        freshness_score: Number((0.5 + rng() * 0.5).toFixed(3)),
      },
    });

    for (let k = 0; k < srcCount; k += 1) {
      const cid = creatorPool[(i + k) % creatorPool.length]!;
      const isQuarantined = rng() < 0.25;
      links.push({
        ...linkTemplate,
        link_id: `psl_${String(i).padStart(6, "0")}${String(k).padStart(6, "0")}`,
        savvy_place_id: pid,
        canonical_url: `https://www.threads.com/@${cid}/post/P${i}_${k}`,
        platform: SOCIAL_LINK_PLATFORMS[(i + k) % SOCIAL_LINK_PLATFORMS.length]!,
        creator_id: cid,
        creator_handle: `@${cid}`,
        trust_tier: isQuarantined ? "quarantine" : "verified_creator",
        anti_shill_flags: isQuarantined ? ["sponsored_hashtag"] : [],
      });
    }
  }

  const pack: CanonicalSocialPlacePack = { ...sample, places, social_links: links };
  const dir = await mkdtemp(join(tmpdir(), "savvy-p4-oracle-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify(pack), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);

    // Build simple unindexed oracle of public links per place
    const publicLinksByPlace = new Map<string, PlaceSocialLink[]>();
    for (const l of links) {
      if (l.trust_tier === "quarantine" || l.anti_shill_flags.length > 0) continue;
      const arr = publicLinksByPlace.get(l.savvy_place_id) ?? [];
      arr.push(l);
      publicLinksByPlace.set(l.savvy_place_id, arr);
    }

    for (let qIdx = 0; qIdx < 200; qIdx += 1) {
      const city = rng() < 0.4 ? cities[Math.floor(rng() * cities.length)] : undefined;
      const category = rng() < 0.25 ? CANONICAL_PLACE_CATEGORIES[Math.floor(rng() * CANONICAL_PLACE_CATEGORIES.length)] : undefined;
      const creator = rng() < 0.25 ? (rng() < 0.5 ? "savvysave" : creatorPool[Math.floor(rng() * creatorPool.length)]) : undefined;
      const socialOnly = rng() < 0.3;
      const useBbox = rng() < 0.4;
      const lat1 = 22 + rng() * 10;
      const lng1 = 120 + rng() * 15;
      const bbox = useBbox
        ? { minLat: lat1, minLng: lng1, maxLat: lat1 + 4, maxLng: lng1 + 5 }
        : undefined;
      const googlePlaceId = !creator && !bbox && rng() < 0.15 ? `GPLACE_${Math.floor(rng() * 12)}` : undefined;
      const q = rng() < 0.25 ? `測試店${Math.floor(rng() * 20)}` : undefined;
      const limit = 1 + Math.floor(rng() * 15);
      const offset = Math.floor(rng() * 10);

      const res = await store.listPlaces({ city, category, creator, socialOnly, bbox, googlePlaceId, q, limit, offset });

      // Zero quarantine leak invariant
      for (const p of res.places) {
        assert.ok(p.social_links.every((l) => String(l.trust_tier) !== "quarantine" && l.anti_shill_flags.length === 0));
        if (bbox) {
          assert.ok(
            p.canonical_wgs84.lat >= bbox.minLat && p.canonical_wgs84.lat <= bbox.maxLat &&
            p.canonical_wgs84.lng >= bbox.minLng && p.canonical_wgs84.lng <= bbox.maxLng,
          );
        }
        if (creator) {
          const normCreator = normalizeCreatorFilter(creator)!;
          assert.ok(p.social_links.length > 0);
          assert.ok(p.social_links.every((l) => creatorMatchesFilter(l.creator_id, l.creator_handle, normCreator)));
        }
      }

      // Oracle count check
      const normCreator = normalizeCreatorFilter(creator);
      const oracleMatches = places.filter((p) => {
        if (city && p.city !== city) return false;
        if (category && p.category !== category) return false;
        if (bbox && (p.canonical_wgs84.lat < bbox.minLat || p.canonical_wgs84.lat > bbox.maxLat || p.canonical_wgs84.lng < bbox.minLng || p.canonical_wgs84.lng > bbox.maxLng)) return false;
        if (googlePlaceId && p.external_refs.google_place_id !== googlePlaceId) return false;
        if (q && !(p.localized_names.zh_hant ?? "").includes(q)) return false;
        const pubLinks = publicLinksByPlace.get(p.savvy_place_id) ?? [];
        const visible = normCreator
          ? pubLinks.filter((l) => creatorMatchesFilter(l.creator_id, l.creator_handle, normCreator))
          : pubLinks;
        if (socialOnly && visible.length === 0) return false;
        if (normCreator && visible.length === 0) return false;
        return true;
      });

      assert.equal(res.total, oracleMatches.length, `total mismatch on query #${qIdx}`);
      assert.equal(res.places.length, Math.max(0, Math.min(limit, oracleMatches.length - offset)));
      assert.equal(res.has_more, offset + res.places.length < oracleMatches.length);
      assert.equal(res.next_offset, res.has_more ? offset + res.places.length : null);
    }
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("P3-CSP-08: normalizePlaceMatchText enforces global multilingual parity (Latin diacritics, Hangul NFC/NFD, Japanese dakuten, shinjitai) across 250 seeded cases", () => {
  const rng = mulberry32(0x5a770008);
  // Explicit counterexamples matching iOS CanonicalSocialConsensusStore.normalizedMatchKey
  assert.equal(normalizePlaceMatchText("Café Kitsuné"), normalizePlaceMatchText("Cafe Kitsune"));
  assert.equal(normalizePlaceMatchText("Phở Hòa"), normalizePlaceMatchText("Pho Hoa"));
  assert.equal(normalizePlaceMatchText("Bánh Mì & Crème Brûlée"), normalizePlaceMatchText("Banh Mi Creme Brulee"));
  assert.equal(normalizePlaceMatchText("臺北101"), normalizePlaceMatchText("台北101"));
  assert.equal(normalizePlaceMatchText("一蘭拉麺"), normalizePlaceMatchText("一蘭拉麵"));
  assert.equal(normalizePlaceMatchText("一蘭拉麺"), normalizePlaceMatchText("一蘭拉面"));
  // Korean Hangul NFC vs NFD Jamo round-trip parity
  assert.equal(normalizePlaceMatchText("광장시장"), normalizePlaceMatchText("광장시장".normalize("NFD")));
  assert.equal(normalizePlaceMatchText("명동교자 (본점)"), normalizePlaceMatchText("명동교자 본점".normalize("NFD")));
  // Japanese dakuten/handakuten MUST be preserved (が != か, パ != ハ)
  assert.notEqual(normalizePlaceMatchText("ぎょうざ"), normalizePlaceMatchText("きょうさ"));
  assert.notEqual(normalizePlaceMatchText("パフェ"), normalizePlaceMatchText("ハフェ"));
  // Half-width Katakana folds to full-width Katakana
  assert.equal(normalizePlaceMatchText("ﾗｰﾒﾝ"), normalizePlaceMatchText("ラーメン"));

  const pairs: ReadonlyArray<[string, string]> = [
    ["Café", "Cafe"],
    ["Kitsuné", "Kitsune"],
    ["Phở", "Pho"],
    ["Bánh Mì", "Banh Mi"],
    ["Đà Nẵng", "Da Nang"],
    ["Søren", "Soren"],
    ["Straße", "Strasse"],
    ["臺中", "台中"],
    ["拉麺", "拉面"],
    ["拉麵", "拉面"],
    ["광장시장", "광장시장".normalize("NFD")],
    ["東京ラーメン", "東京ﾗｰﾒﾝ"],
  ];
  for (let i = 0; i < 250; i += 1) {
    const [a1, b1] = pairs[Math.floor(rng() * pairs.length)]!;
    const [a2, b2] = pairs[Math.floor(rng() * pairs.length)]!;
    const sep = [" ", " - ", "（", "/", " · "][i % 5]!;
    assert.equal(
      normalizePlaceMatchText(`${a1}${sep}${a2}`),
      normalizePlaceMatchText(`${b1} ${b2}`),
      `parity mismatch for ${a1} / ${a2}`,
    );
  }
});

test("P3-CSP-09: PgCanonicalSocialPlacesStore.importPack uses unnest batching, deduplicates intra-batch links with quarantine-wins, and clears stale aliases", async () => {
  const sample = makeSamplePack();
  // Add an intra-batch duplicate (same savvy_place_id + canonical_url, different link_id) where the second copy is quarantined!
  const dupQuarantined: PlaceSocialLink = {
    ...sample.social_links[0]!,
    link_id: "psl_dupquarantine01",
    trust_tier: "quarantine",
    anti_shill_flags: ["sponsored_hashtag"],
  };
  // Clear aliases on places[1] to prove DELETE still runs for places with aliases: []
  const pack = parseCanonicalSocialPlacePack({
    ...sample,
    places: sample.places.map((p, idx) => (idx === 1 ? { ...p, aliases: [] } : p)),
    social_links: [...sample.social_links, dupQuarantined],
  });

  const executed: Array<{ sql: string; params: unknown[] | undefined }> = [];
  const fakeClient = {
    query: async (sql: string, params?: unknown[]) => {
      executed.push({ sql, params });
      return { rows: [] };
    },
    release: () => {},
  };
  const fakePool = { query: fakeClient.query, connect: async () => fakeClient as never };

  const pgStore = new PgCanonicalSocialPlacesStore(fakePool as never);
  const report = await pgStore.importPack(fakePool as never, pack);

  // 1. Places and links use unnest(...) (constant SQL, 22 / 20 array params)
  const placeInsert = executed.find((q) => q.sql.includes("insert into canonical_places"));
  const linkInsert = executed.find((q) => q.sql.includes("insert into place_social_links"));
  const aliasDelete = executed.find((q) => q.sql.includes("delete from canonical_place_aliases"));
  assert.ok(placeInsert && /from unnest\(/i.test(placeInsert.sql));
  assert.ok(linkInsert && /from unnest\(/i.test(linkInsert.sql));
  assert.equal(placeInsert.params?.length, 22);
  assert.equal(linkInsert.params?.length, 20);

  // 2. Stale alias cleanup runs for ALL 3 places (including places[1] with aliases: [])
  assert.ok(aliasDelete);
  const deletedPids = (aliasDelete.params?.[0] as string[]) ?? [];
  assert.equal(deletedPids.length, 3);
  assert.ok(deletedPids.includes(sample.places[1]!.savvy_place_id));

  // 3. Intra-batch duplicate (savvy_place_id, canonical_url) collapsed to 1 row & quarantine won!
  const insertedUrls = (linkInsert.params?.[2] as string[]) ?? [];
  assert.equal(insertedUrls.length, 5, "duplicate (place, url) must be collapsed before unnest upsert");
  assert.equal(report.verified_links_upserted, 3);
  assert.equal(report.quarantined_links_upserted, 2);
});

test("P3-CSP-10: matchPlace disambiguates global duplicate venue names by optional lat/lng and rejects malformed coords with 400 across 200 seeded cases", async () => {
  const rng = mulberry32(0x5a770010);
  const sample = makeSamplePack();
  const baseGlobal = sample.places[2]!;
  const blueBottles: CanonicalPlace[] = [
    {
      ...baseGlobal,
      savvy_place_id: "svp_tokyo_blue_bottle_aoyama_01",
      canonical_name: "Blue Bottle Coffee",
      localized_names: { zh_hant: "藍瓶咖啡 青山店", zh_hans: "蓝瓶咖啡 青山店", en: "Blue Bottle Coffee" },
      city: "tokyo",
      canonical_wgs84: { lat: 35.6656, lng: 139.7125 },
    },
    {
      ...baseGlobal,
      savvy_place_id: "svp_san_francisco_blue_bottle_01",
      canonical_name: "Blue Bottle Coffee",
      localized_names: { zh_hant: "藍瓶咖啡 舊金山", zh_hans: "蓝瓶咖啡 旧金山", en: "Blue Bottle Coffee" },
      city: "san_francisco",
      canonical_wgs84: { lat: 37.7764, lng: -122.4232 },
    },
    {
      ...baseGlobal,
      savvy_place_id: "svp_new_york_blue_bottle_01",
      canonical_name: "Blue Bottle Coffee",
      localized_names: { zh_hant: "藍瓶咖啡 紐約", zh_hans: "蓝瓶咖啡 纽约", en: "Blue Bottle Coffee" },
      city: "new_york",
      canonical_wgs84: { lat: 40.7536, lng: -73.9832 },
    },
  ];
  const dir = await mkdtemp(join(tmpdir(), "savvy-p3-coord-match-"));
  const packPath = join(dir, "pack.json");
  try {
    await writeFile(packPath, JSON.stringify({ ...sample, places: blueBottles, social_links: [] }), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packPath);

    // Coordinate disambiguation picks the exact city's Blue Bottle!
    for (const target of blueBottles) {
      const res = await evaluatePublicCanonicalPlacesRequest({
        method: "GET",
        segments: ["places", "match"],
        url: new URL(
          `https://api.example/public/v0/places/match?name=Blue+Bottle+Coffee&lat=${target.canonical_wgs84.lat + 0.002}&lng=${target.canonical_wgs84.lng - 0.002}`,
        ),
        store,
      });
      assert.equal(res.statusCode, 200);
      assert.equal((res.body.place as CanonicalPlace).savvy_place_id, target.savvy_place_id);
    }

    // Half-specified or invalid lat/lng rejected cleanly with 400 across 200 seeded cases
    const badQueries = [
      "name=Blue+Bottle+Coffee&lat=35.66",
      "name=Blue+Bottle+Coffee&lng=139.71",
      "name=Blue+Bottle+Coffee&lat=NaN&lng=139.71",
      "name=Blue+Bottle+Coffee&lat=91&lng=139.71",
      "name=Blue+Bottle+Coffee&lat=35.66&lng=-181",
      "name=Blue+Bottle+Coffee&lat=Infinity&lng=0",
    ];
    for (let i = 0; i < 200; i += 1) {
      const qs = i < badQueries.length
        ? badQueries[i]!
        : rng() < 0.5
          ? `name=Blue+Bottle+Coffee&lat=${(90.1 + rng() * 50).toFixed(3)}&lng=${(-180 + rng() * 360).toFixed(3)}`
          : `name=Blue+Bottle+Coffee&lat=${(-90 + rng() * 180).toFixed(3)}&lng=${(180.1 + rng() * 50).toFixed(3)}`;
      const res = await evaluatePublicCanonicalPlacesRequest({
        method: "GET",
        segments: ["places", "match"],
        url: new URL(`https://api.example/public/v0/places/match?${qs}`),
        store,
      });
      assert.equal(res.statusCode, 400, `expected 400 for ${qs}`);
    }

    // PgCanonicalSocialPlacesStore.matchPlace uses wgs84 bbox + normalized_alias index + zh_hant
    const pgCalls: Array<{ sql: string; params: unknown[] | undefined }> = [];
    const pgStore = new PgCanonicalSocialPlacesStore({
      query: async (sql: string, params?: unknown[]) => {
        pgCalls.push({ sql, params });
        return { rows: [] };
      },
    } as never);
    await pgStore.matchPlace({ name: "Café Kitsuné", lat: 35.6656, lng: 139.7125 });
    assert.ok(pgCalls[0]);
    assert.match(pgCalls[0]!.sql, /cp\.wgs84_lat between \$1 and \$2 and cp\.wgs84_lng between \$3 and \$4/i);
    assert.match(pgCalls[0]!.sql, /localized_names ->> 'zh_hant'/i);
    assert.match(pgCalls[0]!.sql, /a\.normalized_alias = \$/i);
    assert.ok(pgCalls[0]!.params?.includes("cafe kitsune"));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("P3-CSP-11: all 73 global city slugs, HK_MO/GLOBAL jurisdiction isolation, and polar/antimeridian bbox boundaries hold across 250 cases", () => {
  const rng = mulberry32(0x5a770011);
  const sample = makeSamplePack();
  const cnBase = sample.places[0]!;
  const globalBase = sample.places[2]!;

  const ALL_73_CITIES: ReadonlyArray<[string, "TW" | "CN_MAINLAND" | "HK_MO" | "GLOBAL"]> = [
    // 19 TW
    ["taipei", "TW"], ["new_taipei", "TW"], ["keelung", "TW"], ["taoyuan", "TW"],
    ["hsinchu", "TW"], ["miaoli", "TW"], ["taichung", "TW"], ["changhua", "TW"],
    ["nantou", "TW"], ["yunlin", "TW"], ["chiayi", "TW"], ["tainan", "TW"],
    ["kaohsiung", "TW"], ["pingtung", "TW"], ["yilan", "TW"], ["hualien", "TW"],
    ["taitung", "TW"], ["penghu", "TW"], ["kinmen", "TW"],
    // 11 CN_MAINLAND
    ["shanghai", "CN_MAINLAND"], ["beijing", "CN_MAINLAND"], ["shenzhen", "CN_MAINLAND"],
    ["chengdu", "CN_MAINLAND"], ["guangzhou", "CN_MAINLAND"], ["hangzhou", "CN_MAINLAND"],
    ["chongqing", "CN_MAINLAND"], ["xian", "CN_MAINLAND"], ["suzhou", "CN_MAINLAND"],
    ["xiamen", "CN_MAINLAND"], ["nanjing", "CN_MAINLAND"],
    // 18 Wave 1 APAC + AU
    ["tokyo", "GLOBAL"], ["osaka", "GLOBAL"], ["kyoto", "GLOBAL"], ["fukuoka", "GLOBAL"],
    ["sapporo", "GLOBAL"], ["okinawa", "GLOBAL"], ["nagoya", "GLOBAL"],
    ["seoul", "GLOBAL"], ["busan", "GLOBAL"], ["jeju", "GLOBAL"],
    ["hong_kong", "HK_MO"], ["macau", "HK_MO"],
    ["sydney", "GLOBAL"], ["melbourne", "GLOBAL"], ["brisbane", "GLOBAL"],
    ["gold_coast", "GLOBAL"], ["cairns", "GLOBAL"], ["perth", "GLOBAL"],
    // 25 Wave 2 US
    ["new_york", "GLOBAL"], ["los_angeles", "GLOBAL"], ["san_francisco", "GLOBAL"],
    ["chicago", "GLOBAL"], ["seattle", "GLOBAL"], ["las_vegas", "GLOBAL"],
    ["miami", "GLOBAL"], ["austin", "GLOBAL"], ["boston", "GLOBAL"], ["honolulu", "GLOBAL"],
    ["washington_dc", "GLOBAL"], ["san_diego", "GLOBAL"], ["portland", "GLOBAL"],
    ["denver", "GLOBAL"], ["new_orleans", "GLOBAL"], ["philadelphia", "GLOBAL"],
    ["atlanta", "GLOBAL"], ["dallas", "GLOBAL"], ["houston", "GLOBAL"],
    ["nashville", "GLOBAL"], ["phoenix", "GLOBAL"], ["orlando", "GLOBAL"],
    ["san_jose", "GLOBAL"], ["minneapolis", "GLOBAL"], ["salt_lake_city", "GLOBAL"],
  ];
  assert.equal(ALL_73_CITIES.length, 73);

  for (const [city, jur] of ALL_73_CITIES) {
    const parsed = parseCanonicalPlace({
      ...(jur === "CN_MAINLAND" ? cnBase : globalBase),
      savvy_place_id: `svp_${city}_sample_0001`,
      city,
      region_jurisdiction: jur,
    });
    assert.equal(parsed.city, city);
    assert.equal(parsed.region_jurisdiction, jur);
    if (jur === "CN_MAINLAND") {
      assert.notEqual(parsed.display_gcj02, null);
      assert.notEqual(parsed.inbound_china_kit, null);
    } else {
      assert.equal(parsed.display_gcj02, null);
      assert.equal(parsed.inbound_china_kit, null);
    }
  }

  // Exact polar & antimeridian boundary bboxes accepted; 1e-6 past boundary rejected
  assert.deepEqual(parseBboxString("-90,-180,90,180"), { minLat: -90, minLng: -180, maxLat: 90, maxLng: 180 });
  assert.deepEqual(parseBboxString("21.2,-158.1,21.5,-157.6"), { minLat: 21.2, minLng: -158.1, maxLat: 21.5, maxLng: -157.6 });
  for (const invalid of ["-90.0001,-180,90,180", "-90,-180.0001,90,180", "-90,-180,90.0001,180", "-90,-180,90,180.0001", "21.2,175,21.5,-175"]) {
    assert.throws(() => parseBboxString(invalid), CanonicalSocialPlacesInputError, `expected reject: ${invalid}`);
  }
  for (let i = 0; i < 150; i += 1) {
    const lat = -90 + rng() * 180;
    const lng = -180 + rng() * 360;
    const clamped = parseBboxString(
      `${Math.max(-90, lat - 0.1).toFixed(4)},${Math.max(-180, lng - 0.1).toFixed(4)},${Math.min(90, lat + 0.1).toFixed(4)},${Math.min(180, lng + 0.1).toFixed(4)}`,
    );
    assert.ok(clamped.minLat >= -90 && clamped.maxLat <= 90 && clamped.minLng >= -180 && clamped.maxLng <= 180);
  }
});
