import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  FileCanonicalSocialPlacesStore,
  parseCanonicalSocialPlacePack,
} from "./canonicalSocialPlaces.js";
import {
  buildCityCanonicalPack,
  createDefaultVenueGrounder,
  gcj02ToWgs84,
  ingestCityFromMonid,
  resolveCityPreset,
  wgs84ToGcj02,
} from "./monidCityIngestion.js";
import { MonidClient, type MonidResolvedSocialPost } from "./monidSocialSource.js";

test("CN_MAINLAND city ingestion enforces Xiaohongshu+Douyin only, quarantines shills, and builds Amap+InboundChinaKit pack", async () => {
  const posts: MonidResolvedSocialPost[] = [
    {
      platform: "douyin",
      originalURL: "https://www.douyin.com/video/7411111111111111111",
      resolvedURL: "https://www.douyin.com/video/7411111111111111111",
      canonicalContentID: "7411111111111111111",
      title: "静安寺宝藏蟹黄面",
      caption: "📍 老弄堂蟹黄面 (静安区愚园路168号)\n必点：蟹黄拌面，人均98元，支持支付宝和微信扫码点餐，地铁2号线静安寺站3口步行5分钟。",
      comments: ["饭点排队20分钟，建议错峰"],
      poi: {
        name: "老弄堂蟹黄面",
        address: "上海市静安区愚园路168号",
        latitude: 31.224361,
        longitude: 121.445512,
        amapId: "B00155L123",
      },
      authorHandle: "@魔都本地吃货",
      authorDisplayName: "魔都本地吃货🍜",
      publishedAt: "2026-12-09T10:00:00.000Z",
      engagement: { likes: 1200, replies: 40, reposts: 15, views: 25000, saves: 450 },
      antiShillFlags: [],
      costMicros: 1_000,
    },
    {
      platform: "xiaohongshu",
      originalURL: "https://www.xiaohongshu.com/explore/66a0eacb000000000f03ac01",
      resolvedURL: "https://www.xiaohongshu.com/explore/66a0eacb000000000f03ac01",
      canonicalContentID: "66a0eacb000000000f03ac01",
      title: "上海老弄堂蟹黄面真实避雷",
      caption: "📍 老弄堂蟹黄面 (愚园路168号)\n口味不错但周末排队太久，记得现场取号。",
      comments: ["不要周末中午来，排队40分钟"],
      authorHandle: "@xhs_shanghai_01",
      authorDisplayName: "上海真实测评",
      publishedAt: "2026-12-10T08:00:00.000Z",
      engagement: { likes: 620, replies: 55, reposts: 12, views: null, saves: 310 },
      antiShillFlags: [],
      costMicros: 10_000,
    },
    {
      // Paid ad on Douyin — must be quarantined and excluded from public consensus!
      platform: "douyin",
      originalURL: "https://www.douyin.com/video/7422222222222222222",
      resolvedURL: "https://www.douyin.com/video/7422222222222222222",
      canonicalContentID: "7422222222222222222",
      title: "开业半价福利 #探店合作",
      caption: "📍 老弄堂蟹黄面 (愚园路168号)\n点击左下角团购立减50！",
      comments: [],
      poi: { name: "老弄堂蟹黄面", address: "愚园路168号", amapId: "B00155L123" },
      authorHandle: "@shill_promo_99",
      authorDisplayName: "探店团购号",
      publishedAt: "2026-12-10T09:00:00.000Z",
      engagement: { likes: 90, replies: 2, reposts: 1, views: 3000, saves: 5 },
      antiShillFlags: ["sponsored_hashtag", "promo_code_or_affiliate_shill"],
      costMicros: 1_000,
    },
    {
      // Shill-only venue with ZERO organic backing — must never enter pack.places!
      platform: "xiaohongshu",
      originalURL: "https://www.xiaohongshu.com/explore/66a0eacb000000000f03ac99",
      resolvedURL: "https://www.xiaohongshu.com/explore/66a0eacb000000000f03ac99",
      canonicalContentID: "66a0eacb000000000f03ac99",
      title: "纯广告网红店 #探店合作",
      caption: "📍 网红纯广子餐厅 (静安区南京西路999号)\n点击左下角团购！",
      comments: [],
      poi: { name: "网红纯广子餐厅", address: "南京西路999号", amapId: "B00155SHILL" },
      authorHandle: "@pure_ad_bot",
      authorDisplayName: "纯广子号",
      publishedAt: "2026-12-10T09:30:00.000Z",
      engagement: { likes: 50, replies: 0, reposts: 0, views: 1000, saves: 1 },
      antiShillFlags: ["sponsored_hashtag"],
      costMicros: 10_000,
    },
    {
      // Non-mainland Reddit post must be filtered out when ingesting CN_MAINLAND!
      platform: "reddit",
      originalURL: "https://www.reddit.com/r/shanghai/comments/1abcde/test/",
      resolvedURL: "https://www.reddit.com/r/shanghai/comments/1abcde/test/",
      title: "Foreign tourist thread",
      caption: "📍 Tourist Trap Restaurant",
      comments: [],
      engagement: { likes: 50, replies: 5, reposts: null, views: null, saves: null },
      antiShillFlags: [],
      costMicros: 0,
    },
  ];

  const { pack, summary } = await buildCityCanonicalPack({
    citySlug: "shanghai",
    cityName: "上海",
    jurisdiction: "CN_MAINLAND",
    now: new Date("2026-12-10T12:00:00.000Z"),
    posts,
    groundVenue: async ({ name, poi }) => ({
      canonicalName: poi?.name ?? name,
      zhHans: poi?.name ?? name,
      address: "上海市静安区愚园路168号",
      district: "静安区",
      category: "restaurant",
      amapTypeCode: "050000",
      wgs84: { lat: 31.2262, lng: 121.441 },
      gcj02: { lat: 31.224361, lng: 121.445512 },
      coordPrecision: "rooftop",
      amapId: poi?.amapId ?? "B00155L123",
      googlePlaceId: null,
      amapMapUrl: "https://uri.amap.com/marker?position=121.445512,31.224361",
    }),
  });

  // Pack must pass strict canonical parser.
  const reparsed = parseCanonicalSocialPlacePack(pack);
  assert.equal(summary.postsReceived, 5);
  assert.equal(summary.postsAcceptedByRegion, 4); // Reddit dropped for CN_MAINLAND
  assert.equal(summary.placesBuilt, 1); // Shill-only venue excluded from public map!
  assert.equal(summary.verifiedLinks, 2);
  assert.equal(summary.quarantinedLinks, 1);

  const place = reparsed.places[0]!;
  assert.equal(place.region_jurisdiction, "CN_MAINLAND");
  assert.ok(place.display_gcj02 !== null);
  assert.ok(place.inbound_china_kit !== null);
  assert.match(place.inbound_china_kit.zh_taxi_card, /老弄堂蟹黄面/);
  assert.ok(place.inbound_china_kit.payment_support.includes("alipay_foreign_card"));
  assert.equal(place.unbiased_consensus.anti_ad_badge.quarantined_count, 1);
  assert.equal(place.unbiased_consensus.anti_ad_badge.verified_source_count, 2);
  assert.deepEqual(place.unbiased_consensus.platform_breakdown, {
    douyin: 1,
    xiaohongshu: 1,
  });

  // Public file store must strictly exclude the quarantined Douyin ad link.
  const dir = await mkdtemp(join(tmpdir(), "savvy-monid-pack-"));
  try {
    const packFile = join(dir, "shanghai.json");
    await writeFile(packFile, JSON.stringify(reparsed), "utf8");
    const store = new FileCanonicalSocialPlacesStore(packFile);
    const detail = await store.getPlace(place.savvy_place_id);
    assert.ok(detail);
    assert.equal(detail.place.social_links.length, 2);
    assert.ok(detail.place.social_links.every((l) => l.anti_shill_flags.length === 0));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("GLOBAL city ingestion uses Reddit/YouTube/TikTok, ignores Douyin/XHS, and keeps gcj02 & inbound_china_kit strictly null", async () => {
  const posts: MonidResolvedSocialPost[] = [
    {
      platform: "reddit",
      originalURL: "https://www.reddit.com/r/Tokyo/comments/1xyz99/fuunji/",
      resolvedURL: "https://www.reddit.com/r/Tokyo/comments/1xyz99/fuunji/",
      title: "Fuunji Ramen is still worth the queue",
      caption: "📍 Fuunji Ramen (2-14-3 Yoyogi, Shibuya)\nMust-try: Tsukemen dipping ramen. Long wait at lunch.",
      comments: ["Long wait after 11:30am, go early"],
      authorHandle: "@ramen_nerd",
      authorDisplayName: "Ramen Nerd",
      publishedAt: "2026-12-08T12:00:00.000Z",
      engagement: { likes: 740, replies: 92, reposts: null, views: null, saves: null },
      antiShillFlags: [],
      costMicros: 0,
    },
    {
      platform: "douyin",
      originalURL: "https://www.douyin.com/video/7433333333333333333",
      resolvedURL: "https://www.douyin.com/video/7433333333333333333",
      title: "Should be ignored for GLOBAL",
      caption: "📍 Fuunji Ramen",
      comments: [],
      engagement: { likes: 100, replies: 1, reposts: 0, views: 500, saves: 10 },
      antiShillFlags: [],
      costMicros: 1_000,
    },
  ];

  const { pack, summary } = await buildCityCanonicalPack({
    citySlug: "tokyo",
    cityName: "Tokyo",
    jurisdiction: "GLOBAL",
    now: new Date("2026-12-10T12:00:00.000Z"),
    posts,
    groundVenue: async () => ({
      canonicalName: "Fuunji Ramen",
      en: "Fuunji Ramen",
      address: "2-14-3 Yoyogi, Shibuya, Tokyo",
      district: "Shibuya",
      category: "restaurant",
      amapTypeCode: null,
      wgs84: { lat: 35.687312, lng: 139.697023 },
      gcj02: null,
      coordPrecision: "rooftop",
      amapId: null,
      googlePlaceId: "ChIJ_Fuunji_Tokyo",
      amapMapUrl: null,
    }),
  });

  assert.equal(summary.postsAcceptedByRegion, 1);
  const place = pack.places[0]!;
  assert.equal(place.region_jurisdiction, "GLOBAL");
  assert.equal(place.display_gcj02, null);
  assert.equal(place.inbound_china_kit, null);
  assert.equal(place.external_refs.google_place_id, "ChIJ_Fuunji_Tokyo");
  assert.deepEqual(place.unbiased_consensus.platform_breakdown, { reddit: 1 });
});

test("resolveCityPreset and WGS-84 <-> GCJ-02 round-trip preserve accuracy across CN_MAINLAND and non-mainland", () => {
  assert.equal(resolveCityPreset("shanghai").jurisdiction, "CN_MAINLAND");
  assert.equal(resolveCityPreset("taipei").jurisdiction, "TW");
  assert.equal(resolveCityPreset("tokyo").jurisdiction, "GLOBAL");

  const cnCoords = [
    { lat: 31.2304, lng: 121.4737 }, // Shanghai
    { lat: 30.5728, lng: 104.0668 }, // Chengdu
    { lat: 39.9042, lng: 116.4074 }, // Beijing
    { lat: 22.5431, lng: 114.0579 }, // Shenzhen
  ];
  for (const wgs of cnCoords) {
    const gcj = wgs84ToGcj02(wgs);
    assert.notEqual(gcj.lat, wgs.lat);
    const back = gcj02ToWgs84(gcj);
    assert.ok(Math.abs(back.lat - wgs.lat) < 0.0005, `lat drift too high for ${JSON.stringify(wgs)}`);
    assert.ok(Math.abs(back.lng - wgs.lng) < 0.0005, `lng drift too high for ${JSON.stringify(wgs)}`);
  }

  // Outside Mainland China (Tokyo) stays unchanged.
  const tokyo = { lat: 35.6895, lng: 139.6917 };
  assert.deepEqual(wgs84ToGcj02(tokyo), tokyo);
});

test("ingestCityFromMonid wires default Google Places grounder for non-mainland presets (Taipei) without an injected groundVenue", async () => {
  const googleQueries: string[] = [];
  const mockFetch: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url.endsWith("/v1/run")) {
      return new Response(
        JSON.stringify({
          runId: "run_tw_1",
          status: "COMPLETED",
          providerResponse: { httpStatus: 200 },
          cost: { value: 0, currency: "USD" },
          output: {
            posts: [
              {
                id: "1abcde",
                url: "https://www.reddit.com/r/taipei/comments/1abcde/fuhang/",
                title: "Best breakfast in Taipei",
                selftext: "📍 阜杭豆漿 (台北市中正區忠孝東路一段108號)\nMust try: 厚燒餅油條",
                author: "taipei_eater",
                score: 520,
                num_comments: 42,
              },
            ],
          },
        }),
        { status: 200, headers: { "content-type": "application/json" } },
      );
    }
    if (url === "https://places.googleapis.com/v1/places:searchText") {
      const payload = JSON.parse(String(init?.body)) as { textQuery: string; languageCode?: string };
      googleQueries.push(payload.textQuery);
      assert.equal(payload.languageCode, "zh-TW");
      return new Response(
        JSON.stringify({
          places: [
            {
              id: "ChIJ_Fuhang_Taipei",
              displayName: { text: "阜杭豆漿" },
              formattedAddress: "100台灣台北市中正區忠孝東路一段108號2樓",
              location: { latitude: 25.044167, longitude: 121.524722 },
              types: ["restaurant", "breakfast_restaurant"],
            },
          ],
        }),
        { status: 200, headers: { "content-type": "application/json" } },
      );
    }
    return new Response("not found", { status: 404 });
  };

  const client = new MonidClient({
    apiKey: "monid_test_key",
    fetchImpl: mockFetch,
    sleep: async () => {},
  });

  const { pack, summary } = await ingestCityFromMonid({
    citySlug: "taipei",
    cityName: "台北",
    jurisdiction: "TW",
    platforms: ["reddit"],
    limitPerPlatform: 5,
    client,
    googlePlacesApiKey: "test-google-key",
    fetchImpl: mockFetch,
    now: new Date("2026-12-11T00:00:00.000Z"),
  });

  assert.equal(googleQueries.length, 1);
  assert.match(googleQueries[0]!, /阜杭豆漿/);
  assert.equal(summary.placesBuilt, 1);
  assert.equal(pack.places[0]?.canonical_name, "阜杭豆漿");
  assert.equal(pack.places[0]?.external_refs.google_place_id, "ChIJ_Fuhang_Taipei");
  assert.equal(pack.places[0]?.display_gcj02, null);
  assert.equal(pack.places[0]?.inbound_china_kit, null);
});

test("buildCityCanonicalPack scopes signature items and caveats per venue in multi-venue posts", async () => {
  const multiPost: MonidResolvedSocialPost = {
    platform: "xiaohongshu",
    originalURL: "https://www.xiaohongshu.com/explore/multi-venue-1",
    resolvedURL: "https://www.xiaohongshu.com/explore/multi-venue-1",
    canonicalContentID: "multi-venue-1",
    title: "上海两家店实测",
    caption: [
      "📍 Example Cafe",
      "必点：手冲拿铁",
      "周末排队长，建议错峰",
      "📍 Example Noodles",
      "必点：红烧牛肉面",
      "汤底太咸注意少盐",
    ].join("\n"),
    comments: [
      "Example Cafe 咖啡不错但排队久",
      "Example Noodles 牛肉面分量大但太咸",
    ],
    authorHandle: "local_eater",
    authorDisplayName: "本地吃货",
    publishedAt: "2026-12-10T10:00:00.000Z",
    engagement: { likes: 620, replies: 40, reposts: 15, views: 8000, saves: 260 },
    antiShillFlags: [],
    costMicros: 1_000,
  };

  const { pack } = await buildCityCanonicalPack({
    citySlug: "shanghai",
    cityName: "上海",
    jurisdiction: "CN_MAINLAND",
    posts: [multiPost],
    now: new Date("2026-12-11T00:00:00.000Z"),
    groundVenue: async ({ name }) => {
      if (name === "Example Cafe") {
        return {
          canonicalName: "Example Cafe",
          address: "静安区愚园路10号",
          district: "静安区",
          category: "cafe",
          amapTypeCode: "050500",
          wgs84: { lat: 31.224, lng: 121.445 },
          gcj02: { lat: 31.222, lng: 121.45 },
          coordPrecision: "rooftop",
          amapId: "B000CAFE01",
          googlePlaceId: null,
          amapMapUrl: "https://uri.amap.com/marker?position=121.45,31.222",
        };
      }
      if (name === "Example Noodles") {
        return {
          canonicalName: "Example Noodles",
          address: "黄浦区南京西路20号",
          district: "黄浦区",
          category: "restaurant",
          amapTypeCode: "050100",
          wgs84: { lat: 31.231, lng: 121.465 },
          gcj02: { lat: 31.229, lng: 121.47 },
          coordPrecision: "rooftop",
          amapId: "B000NOOD02",
          googlePlaceId: null,
          amapMapUrl: "https://uri.amap.com/marker?position=121.47,31.229",
        };
      }
      return undefined;
    },
  });

  const cafe = pack.places.find((p) => p.canonical_name === "Example Cafe");
  const noodles = pack.places.find((p) => p.canonical_name === "Example Noodles");
  assert.ok(cafe, "Expected Example Cafe place");
  assert.ok(noodles, "Expected Example Noodles place");

  const cafeLink = pack.social_links.find((l) => l.savvy_place_id === cafe.savvy_place_id);
  const noodlesLink = pack.social_links.find((l) => l.savvy_place_id === noodles.savvy_place_id);
  assert.ok(cafeLink && noodlesLink);

  assert.deepEqual(cafeLink.extracted_facts.signature_items, ["手冲拿铁"]);
  assert.deepEqual(noodlesLink.extracted_facts.signature_items, ["红烧牛肉面"]);
  assert.ok(!cafeLink.extracted_facts.caveat_notes.some((c) => c.includes("太咸")));
  assert.ok(cafeLink.extracted_facts.caveat_notes.some((c) => c.includes("排队")));
  assert.ok(!noodlesLink.extracted_facts.caveat_notes.some((c) => c.includes("排队")));
  assert.ok(noodlesLink.extracted_facts.caveat_notes.some((c) => c.includes("太咸")));
});

test("createDefaultVenueGrounder rejects unrelated Google/Amap candidates instead of blindly taking matches[0]", async () => {
  const grounder = createDefaultVenueGrounder({
    googleSearch: async () => [
      {
        id: "ChIJ_UNRELATED",
        name: "好宴世家非遗技艺上海菜(世博店)",
        address: "上南路3041号",
        latitude: 31.18,
        longitude: 121.49,
        types: ["restaurant"],
      },
    ],
  });
  const mismatched = await grounder({
    name: "馥春记精致家常菜",
    address: "静安寺",
    citySlug: "taipei",
    cityName: "台北",
    jurisdiction: "TW",
  });
  assert.equal(mismatched, undefined);
});

test("buildCityCanonicalPack requires affirmative payment evidence and rejects negated or queue-only mentions", async () => {
  const makePost = (id: string, caption: string): MonidResolvedSocialPost => ({
    platform: "xiaohongshu",
    originalURL: `https://www.xiaohongshu.com/explore/${id}`,
    resolvedURL: `https://www.xiaohongshu.com/explore/${id}`,
    canonicalContentID: id,
    title: "上海实测",
    caption,
    comments: [],
    authorHandle: "tester",
    authorDisplayName: "测试",
    publishedAt: "2026-12-10T10:00:00.000Z",
    engagement: { likes: 50, replies: 2, reposts: 1, views: 500, saves: 10 },
    antiShillFlags: [],
    costMicros: 1000,
  });

  const { pack } = await buildCityCanonicalPack({
    citySlug: "shanghai",
    cityName: "上海",
    jurisdiction: "CN_MAINLAND",
    now: new Date("2026-12-11T00:00:00.000Z"),
    posts: [
      makePost("pay-neg", "📍 老字号汤包\n不支持支付宝和Visa，只能现金"),
      makePost("pay-queue", "📍 排队老面馆\n微信取号，现金结账"),
    ],
    groundVenue: async ({ name }) => ({
      canonicalName: name,
      address: "上海市静安区1号",
      district: "静安区",
      category: "restaurant",
      amapTypeCode: "050100",
      wgs84: { lat: 31.22, lng: 121.44 },
      gcj02: { lat: 31.22, lng: 121.45 },
      coordPrecision: "rooftop",
      amapId: `B_${name}`,
      googlePlaceId: null,
      amapMapUrl: "https://uri.amap.com/marker?position=121.45,31.22",
    }),
  });

  const cashOnlyPlace = pack.places.find((p) => p.canonical_name === "老字号汤包");
  const queuePlace = pack.places.find((p) => p.canonical_name === "排队老面馆");
  assert.deepEqual(cashOnlyPlace?.inbound_china_kit?.payment_support, ["cash_cny"]);
  assert.deepEqual(queuePlace?.inbound_china_kit?.payment_support, ["cash_cny"]);
});
