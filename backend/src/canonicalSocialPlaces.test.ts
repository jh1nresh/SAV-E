import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import {
  CanonicalSocialPlacesInputError,
  FileCanonicalSocialPlacesStore,
  HybridCanonicalSocialPlacesStore,
  HybridPlaceTrustFeedbackStore,
  JsonlPlaceTrustFeedbackStore,
  PgCanonicalSocialPlacesStore,
  PgPlaceTrustFeedbackStore,
  TRUST_FEEDBACK_SIGNAL_TYPES,
  computeReporterHash,
  creatorMatchesFilter,
  evaluatePublicCanonicalPlacesRequest,
  evaluatePublicPlaceFeedbackRequest,
  filterPublicSocialLinks,
  normalizeCreatorFilter,
  parseCanonicalPlace,
  parseCanonicalSocialPlacePack,
  parsePlaceSocialLink,
  parsePlaceTrustFeedbackRequest,
  scrubFeedbackReasonText,
  type CanonicalSocialPlacePack,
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
      if (sql.includes("from canonical_social_places limit 1")) {
        const err = new Error("relation canonical_social_places does not exist") as Error & { code: string };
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
  for (const table of [
    "canonical_social_places",
    "canonical_place_aliases",
    "place_social_links",
    "place_trust_feedback",
  ]) {
    assert.match(sql, new RegExp(`create table if not exists ${table}\\b`, "i"));
    assert.match(sql, new RegExp(`alter table ${table} enable row level security;`, "i"));
    assert.match(sql, new RegExp(`revoke all privileges on table ${table} from public;`, "i"));
  }
  assert.match(sql, /idx_place_trust_feedback_daily_dedup/);
  assert.match(sql, /canonical_social_places_jurisdiction_coords_kit_check/);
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

test("trust feedback validation enforces signal enum, <=160 reason_text, zero notes key, and PII scrubbing", () => {
  for (const signal of TRUST_FEEDBACK_SIGNAL_TYPES) {
    const parsed = parsePlaceTrustFeedbackRequest(
      "svp_shanghai_lanxin_restaurant_a1b2c3d4",
      {
        signal_type: signal,
        social_link_id: "psl_shanghai000001",
        client_surface: "ios_map",
        reason_text: "外卡可刷 Alipay 實測沒問題",
      },
    );
    assert.equal(parsed.signal_type, signal);
    assert.equal(parsed.client_surface, "ios_map");
  }

  // PII scrubbing strips email, phone, IPv4, URL query tokens, and long digit runs
  const scrubbed = scrubFeedbackReasonText(
    "Contact me at user@example.com or +886-912-345-678 from 192.168.1.42 https://example.com/p?token=secret",
  );
  assert.ok(scrubbed);
  assert.doesNotMatch(scrubbed, /user@example\.com|912-345-678|192\.168\.1\.42|token=secret/);
  assert.match(scrubbed, /\[redacted\]/);

  // Boundary rejections
  assert.throws(
    () =>
      parsePlaceTrustFeedbackRequest("svp_shanghai_lanxin_restaurant_a1b2c3d4", {
        signal_type: "invalid_signal",
        client_surface: "web_explore",
      }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () =>
      parsePlaceTrustFeedbackRequest("svp_shanghai_lanxin_restaurant_a1b2c3d4", {
        signal_type: "helpful_consensus",
        client_surface: "unknown_surface",
      }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () =>
      parsePlaceTrustFeedbackRequest("svp_shanghai_lanxin_restaurant_a1b2c3d4", {
        signal_type: "helpful_consensus",
        client_surface: "ios_saved",
        notes: "forbidden key",
      }),
    CanonicalSocialPlacesInputError,
  );
  assert.throws(
    () =>
      parsePlaceTrustFeedbackRequest("svp_shanghai_lanxin_restaurant_a1b2c3d4", {
        signal_type: "helpful_consensus",
        client_surface: "ios_saved",
        reason_text: "x".repeat(161),
      }),
    CanonicalSocialPlacesInputError,
  );

  // Salted reporter hash is deterministic 64-hex and never leaks raw identity
  const hash = computeReporterHash("203.0.113.42|SavvyiOS/1.0", "test-salt");
  assert.match(hash, /^[a-f0-9]{64}$/);
  assert.doesNotMatch(hash, /203\.0\.113\.42/);
});

test("POST /public/v0/places/:id/feedback deduplicates daily, falls back to JSONL, and exports anonymized training JSONL", async () => {
  const dir = await mkdtemp(join(tmpdir(), "savvy-feedback-test-"));
  const logPath = join(dir, "feedback.jsonl");
  const outPath = join(dir, "exported.jsonl");
  const backendRoot = fileURLToPath(new URL("..", import.meta.url));
  try {
    const failingPg = new PgPlaceTrustFeedbackStore({
      query: async () => {
        const err = new Error("relation place_trust_feedback does not exist") as Error & { code: string };
        err.code = "42P01";
        throw err;
      },
    } as never);
    const feedbackStore = new HybridPlaceTrustFeedbackStore(
      failingPg,
      new JsonlPlaceTrustFeedbackStore(logPath),
    );

    const dayOne = new Date("2026-12-04T02:00:00.000Z");
    const first = await evaluatePublicPlaceFeedbackRequest({
      method: "POST",
      savvyPlaceId: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
      body: {
        signal_type: "foreign_card_ok",
        social_link_id: "psl_shanghai000001",
        client_surface: "ios_map",
        reason_text: "Alipay 外卡 OK，聯絡 test@example.com",
      },
      reporterIdentity: "203.0.113.99|TestAgent",
      feedbackStore,
      hashSalt: "unit-salt",
      now: dayOne,
    });
    assert.equal(first.statusCode, 201);
    assert.equal(first.body.ok, true);
    assert.equal(first.body.accepted, true);
    assert.equal(first.body.deduplicated, false);
    assert.match(String(first.body.feedback_id), /^ptf_[a-z0-9]{12,32}$/);

    // Duplicate same place + signal + reporter + UTC day -> deduplicated: true with same feedback_id
    const duplicate = await evaluatePublicPlaceFeedbackRequest({
      method: "POST",
      savvyPlaceId: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
      body: {
        signal_type: "foreign_card_ok",
        client_surface: "ios_saved",
      },
      reporterIdentity: "203.0.113.99|TestAgent",
      feedbackStore,
      hashSalt: "unit-salt",
      now: new Date("2026-12-04T15:30:00.000Z"),
    });
    assert.equal(duplicate.statusCode, 200);
    assert.equal(duplicate.body.ok, true);
    assert.equal(duplicate.body.accepted, true);
    assert.equal(duplicate.body.deduplicated, true);
    assert.equal(duplicate.body.feedback_id, first.body.feedback_id);

    // Next UTC day creates a fresh record
    const dayTwo = await evaluatePublicPlaceFeedbackRequest({
      method: "POST",
      savvyPlaceId: "svp_shanghai_lanxin_restaurant_a1b2c3d4",
      body: {
        signal_type: "suspected_ad_shill",
        client_surface: "web_explore",
        reason_text: "疑似業配開箱",
      },
      reporterIdentity: "203.0.113.99|TestAgent",
      feedbackStore,
      hashSalt: "unit-salt",
      now: new Date("2026-12-05T01:00:00.000Z"),
    });
    assert.equal(dayTwo.statusCode, 201);
    assert.equal(dayTwo.body.deduplicated, false);
    assert.notEqual(dayTwo.body.feedback_id, first.body.feedback_id);

    // Stored JSONL has zero raw IP, zero raw email, zero "notes" key
    const rawJsonl = await readFile(logPath, "utf8");
    assert.doesNotMatch(rawJsonl, /203\.0\.113\.99|test@example\.com|"notes"\s*:/);

    // Run exportTrainingFeedback.ts CLI against the JSONL log
    const { code, stdout, stderr } = await new Promise<{
      code: number;
      stdout: string;
      stderr: string;
    }>((resolvePromise, rejectPromise) => {
      const child = spawn(
        "npx",
        ["tsx", "scripts/exportTrainingFeedback.ts", "--input-jsonl", logPath, "--output", outPath],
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
    const summary = JSON.parse(stdout) as Record<string, unknown>;
    assert.equal(summary.mode, "written");
    assert.equal(summary.exported_count, 2);

    const exportedText = await readFile(outPath, "utf8");
    assert.doesNotMatch(exportedText, /203\.0\.113\.99|test@example\.com|"notes"\s*:/);
    const exportedLines = exportedText.trim().split("\n").map((line) => JSON.parse(line));
    assert.equal(exportedLines.length, 2);
    assert.ok(exportedLines.every((row) => row.pii_redacted === true));
    assert.ok(exportedLines.some((row) => row.task_type === "inbound_fact_verification"));
    assert.ok(exportedLines.some((row) => row.task_type === "anti_shill_classifier"));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
