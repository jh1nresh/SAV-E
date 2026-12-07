import assert from "node:assert/strict";
import test from "node:test";
import {
  CANONICAL_SCHEMA_VERSION,
  PUBLIC_PACK_POLICY,
  type CanonicalPlaceDetailResponse,
} from "./canonicalSocialPlaces.js";
import {
  BoundedRateLimiter,
  MIN_REVIEW_UNIX_TS,
  createOnDemandReviewRefresher,
  distillEnglishConsensusWithGemini,
  fetchPttRecentReviews,
  fetchRedditRecentReviews,
  fetchYoutubeRecentReviews,
  isRecentYoutubeDateText,
  type FetchLike,
  type SimpleQueryable,
} from "./onDemandReviews.js";

function makeSamplePlaceDetail(): CanonicalPlaceDetailResponse {
  return {
    schema_version: CANONICAL_SCHEMA_VERSION,
    pack_version: "2026-12-07.50k",
    source: "postgres",
    policy: PUBLIC_PACK_POLICY,
    place: {
      savvy_place_id: "svp_taipei_cat_testramen01",
      canonical_name: "勝王拉麵",
      localized_names: { zh_hant: "勝王拉麵", zh_hans: "胜王拉面", en: "Katsuo Ramen" },
      category: "restaurant",
      amap_type_code: null,
      city: "taipei",
      district: "中山區",
      address: "台北市中山區林森北路",
      nearest_transit: "捷運中山站",
      region_jurisdiction: "TW",
      canonical_wgs84: { lat: 25.052, lng: 121.525 },
      display_gcj02: null,
      coord_precision: "rooftop",
      external_refs: { amap_id: null, google_place_id: null, apple_muid: null, overture_id: null, osm_id: null },
      inbound_china_kit: null,
      unbiased_consensus: {
        anti_ad_badge: {
          zero_paid_ads: true,
          label_zh: "待補充口碑",
          label_en: "Catalog place",
          quarantined_count: 0,
          verified_source_count: 0,
        },
        summary: "勝王拉麵（台北中山區）",
        highlights: [],
        caveats: [],
        creator_count: 0,
        source_count: 0,
        platform_breakdown: {},
        freshness_updated_at: "2026-12-07T00:00:00Z",
        freshness_score: 0.5,
      },
      place_info: null,
      cover_image: null,
      pack_version: "2026-12-07.50k",
      updated_at: "2026-12-07T00:00:00Z",
      aliases: [],
      social_links: [],
    },
  };
}

test("isRecentYoutubeDateText admits 2025-2026 uploads and rejects 2+ year old videos", () => {
  for (const ok of ["3 days ago", "2 weeks ago", "5 months ago", "1 year ago", "2 天前", "4 個月前", "1 年前", "2025年8月", "2026"]) {
    assert.equal(isRecentYoutubeDateText(ok), true, `expected recent: ${ok}`);
  }
  for (const old of ["2 years ago", "5 years ago", "2 年前", "4 年前", "2023年5月", "2024", ""]) {
    assert.equal(isRecentYoutubeDateText(old), false, `expected stale: ${old}`);
  }
});

test("fetchPttRecentReviews keeps 2025-2026 non-ad reviews and rejects pre-2025 & [廣宣] posts", async () => {
  const recentTs = MIN_REVIEW_UNIX_TS + 20_000_000; // 2025-08
  const oldTs = MIN_REVIEW_UNIX_TS - 86400 * 30; // 2024-12
  const searchHtml = `
    <div class="r-ent"><a href="/bbs/Food/M.${oldTs}.A.OLD.html">[食記] 台北 勝王拉麵 2024老文</a><div class="author">olduser</div></div>
    <div class="r-ent"><a href="/bbs/Food/M.${recentTs}.A.AD1.html">[廣宣] 台北 勝王拉麵 開幕邀約</a><div class="author">aduser</div></div>
    <div class="r-ent"><a href="/bbs/Food/M.${recentTs}.A.OK1.html">[食記] 台北 中山 勝王拉麵 雞白湯實吃</a><div class="author">foodie99</div></div>
  `;
  const articleHtml = `
    <div id="main-content">
      餐廳名稱：勝王拉麵
      地址：台北市中山區
      這次排隊等了40分鐘才吃到，雞白湯湯頭非常濃郁但稍微偏鹹，叉燒嫩度很棒，整體值得排一次！
      <span class="f2">※ 發信站: 批踢踢實業坊</span>
      <span class="hl push-tag">推 </span><span class="f3 hl push-userid">u1</span>
      <span class="hl push-tag">推 </span><span class="f3 hl push-userid">u2</span>
      <span class="hl push-tag">噓 </span><span class="f3 hl push-userid">u3</span>
    </div>
  `;

  const mockFetch: FetchLike = async (url) => {
    const s = String(url);
    return {
      ok: true,
      status: 200,
      text: async () => (s.includes("/search?") ? searchHtml : articleHtml),
      json: async () => ({}),
    };
  };

  const links = await fetchPttRecentReviews({
    savvyPlaceId: "svp_taipei_cat_testramen01",
    placeName: "勝王拉麵",
    city: "taipei",
    fetchImpl: mockFetch,
  });

  assert.equal(links.length, 1);
  assert.match(links[0].link_id, /^psl_[a-z0-9]{12,32}$/);
  assert.equal(links[0].canonical_url, `https://www.ptt.cc/bbs/Food/M.${recentTs}.A.OK1.html`);
  assert.equal(links[0].creator_handle, "@ptt_foodie99");
  assert.match(links[0].creator_id, /^[a-z0-9._-]+$/);
  assert.match(links[0].creator_handle, /^@[A-Za-z0-9._-]+$/);
  assert.ok(links[0].evidence_quote.length >= 1 && links[0].evidence_quote.length <= 160);
  assert.match(links[0].evidence_quote, /雞白湯/);
  assert.ok(links[0].extracted_facts.caveat_notes.some((c) => c.includes("排隊")));
});

test("fetchYoutubeRecentReviews keeps recent non-sponsored videos and skips old or sponsored videos", async () => {
  const ytHtml = [
    `"videoRenderer":{"videoId":"abc12345678","title":{"runs":[{"text":"台北勝王拉麵實測！排隊1小時值不值得"}]},"ownerText":{"runs":[{"text":"老饕實測"}]},"viewCountText":{"simpleText":"85,000 views"},"publishedTimeText":{"simpleText":"3 months ago"}}`,
    `"videoRenderer":{"videoId":"old12345678","title":{"runs":[{"text":"台北勝王拉麵 2022 吃播"}]},"ownerText":{"runs":[{"text":"舊片頻道"}]},"viewCountText":{"simpleText":"120,000 views"},"publishedTimeText":{"simpleText":"3 years ago"}}`,
    `"videoRenderer":{"videoId":"ads12345678","title":{"runs":[{"text":"勝王拉麵 #業配 合作開箱"}]},"ownerText":{"runs":[{"text":"業配頻道"}]},"viewCountText":{"simpleText":"50,000 views"},"publishedTimeText":{"simpleText":"1 month ago"}}`,
  ].join(",");

  const mockFetch: FetchLike = async () => ({
    ok: true,
    status: 200,
    text: async () => ytHtml,
    json: async () => ({}),
  });

  const links = await fetchYoutubeRecentReviews({
    savvyPlaceId: "svp_taipei_cat_testramen01",
    placeName: "勝王拉麵",
    city: "taipei",
    fetchImpl: mockFetch,
  });

  assert.equal(links.length, 1);
  assert.equal(links[0].canonical_url, "https://www.youtube.com/watch?v=abc12345678");
  assert.equal(links[0].virality_signals.views, 85000);
});

test("on-demand refresher enforces 24h Postgres cooldown and deduplicates concurrent requests", async () => {
  let fetchCalls = 0;
  let refreshedAt: string | null = null;
  const insertedLinks: unknown[] = [];

  const mockPool: SimpleQueryable = {
    async query(sql: string, params?: unknown[]) {
      if (sql.includes("select reviews_refreshed_at")) {
        return { rows: [{ reviews_refreshed_at: refreshedAt }], rowCount: 1 };
      }
      if (sql.includes("insert into place_social_links")) {
        insertedLinks.push(params);
        return { rows: [], rowCount: 1 };
      }
      if (sql.includes("update canonical_places")) {
        refreshedAt = new Date().toISOString();
        return { rows: [], rowCount: 1 };
      }
      return { rows: [], rowCount: 0 };
    },
  };

  const mockFetch: FetchLike = async () => {
    fetchCalls += 1;
    await new Promise((r) => setTimeout(r, 15));
    return { ok: true, status: 200, text: async () => "", json: async () => ({}) };
  };

  const refresher = createOnDemandReviewRefresher({
    pool: mockPool,
    getPlace: async () => makeSamplePlaceDetail(),
    fetchImpl: mockFetch,
  });

  // Two concurrent refreshes trigger only one upstream pass (YT + Reddit + PTT = 3 fetches, not 6)
  const [r1, r2] = await Promise.all([
    refresher.refreshPlaceReviews("svp_taipei_cat_testramen01"),
    refresher.refreshPlaceReviews("svp_taipei_cat_testramen01"),
  ]);
  assert.equal(r1?.refreshed, true);
  assert.equal(r2?.refreshed, true);
  assert.equal(fetchCalls, 3);

  // Subsequent refresh hits 24h Postgres cooldown with zero upstream fetches
  const r3 = await refresher.refreshPlaceReviews("svp_taipei_cat_testramen01");
  assert.equal(r3?.refreshed, false);
  assert.equal(r3?.cached, true);
  assert.equal(r3?.reason, "cooldown_active");
  assert.equal(fetchCalls, 3);
});

test("fetchRedditRecentReviews keeps 2025-2026 English community reviews and skips pre-2025 & sponsored posts", async () => {
  const recentTs = MIN_REVIEW_UNIX_TS + 15_000_000;
  const oldTs = MIN_REVIEW_UNIX_TS - 86400 * 60;
  const mockPayload = {
    data: {
      children: [
        {
          data: {
            created_utc: oldTs,
            permalink: "/r/taipei/comments/old123/katsuo_ramen_2024",
            title: "Katsuo Ramen review from 2024",
            selftext: "Great chicken broth",
            subreddit: "taipei",
            author: "oldtraveler",
            ups: 42,
            num_comments: 15,
          },
        },
        {
          data: {
            created_utc: recentTs,
            permalink: "/r/taipei/comments/ads123/katsuo_sponsored",
            title: "Katsuo Ramen #sponsored paid partnership",
            selftext: "Use promo code",
            subreddit: "taipei",
            author: "shillbot",
            ups: 80,
            num_comments: 10,
          },
        },
        {
          data: {
            created_utc: recentTs,
            permalink: "/r/taipei/comments/ok9876/best_ramen_in_taipei_2025",
            title: "Tried Katsuo Ramen in Taipei — worth the 40 min queue?",
            selftext: "Rich chicken paitan broth, tender chashu, cash only inside.",
            subreddit: "taipei",
            author: "euro_foodie",
            ups: 34,
            num_comments: 19,
          },
        },
      ],
    },
  };

  const mockFetch: FetchLike = async () => ({
    ok: true,
    status: 200,
    text: async () => JSON.stringify(mockPayload),
    json: async () => mockPayload,
  });

  const links = await fetchRedditRecentReviews({
    savvyPlaceId: "svp_taipei_cat_testramen01",
    placeName: "勝王拉麵",
    englishName: "Katsuo Ramen",
    city: "taipei",
    fetchImpl: mockFetch,
  });

  assert.equal(links.length, 1);
  assert.equal(links[0].platform, "reddit");
  assert.match(links[0].link_id, /^psl_[a-z0-9]{12,32}$/);
  assert.equal(links[0].canonical_url, "https://www.reddit.com/r/taipei/comments/ok9876/best_ramen_in_taipei_2025");
  assert.equal(links[0].creator_handle, "@u_euro_foodie");
  assert.equal(links[0].virality_signals.likes, 34);
});

test("distillEnglishConsensusWithGemini produces natural English consensus, point-and-order dishes, and scrubs vendor mentions", async () => {
  const sample = makeSamplePlaceDetail().place;
  const mockGeminiResponse = {
    candidates: [
      {
        content: {
          parts: [
            {
              text: JSON.stringify({
                en_name: "Katsuo Ramen Taipei",
                summary_en: "Locals on Threads rave about the rich chicken paitan broth; rated higher than most Google Maps picks.",
                highlights_en: ["Creamy chicken broth", "Tender pork chashu"],
                caveats_en: ["Expect a 40-min queue", "Cash only"],
                must_order: [{ en: "Chicken paitan ramen", local: "雞白湯拉麵" }],
              }),
            },
          ],
        },
      },
    ],
  };

  const mockFetch: FetchLike = async () => ({
    ok: true,
    status: 200,
    text: async () => JSON.stringify(mockGeminiResponse),
    json: async () => mockGeminiResponse,
  });

  const out = await distillEnglishConsensusWithGemini({
    place: sample,
    links: [
      {
        link_id: "psl_0123456789abcdef",
        savvy_place_id: sample.savvy_place_id,
        canonical_url: "https://www.threads.com/@foodie/post/DRabc12345",
        platform: "threads",
        creator_id: "foodie",
        creator_handle: "@foodie",
        creator_display_name: "@foodie",
        ownership: "external_viral",
        trust_tier: "verified_viral",
        relation: "mentions_place",
        anti_shill_flags: [],
        virality_signals: { likes: 120, replies: 10, reposts: null, views: null, saves: null, engagement_score: 60, is_viral_threshold_met: true },
        evidence_quote: "排隊40分鐘但雞白湯拉麵超濃郁，只收現金",
        extracted_facts: { signature_items: [], price_note: null, hours_note: null, transit_note: null, caveat_notes: [] },
        source_title: null,
        published_at: "2026-05-01T00:00:00Z",
        freshness_weight: 0.95,
        attribution_required: true,
        media_rehosted: false,
      },
    ],
    geminiApiKey: "test-key",
    fetchImpl: mockFetch,
  });

  assert.ok(out);
  assert.equal(out.en_name, "Katsuo Ramen Taipei");
  assert.equal(out.summary_en.toLowerCase().includes("google"), false);
  assert.deepEqual(out.must_order, [{ en: "Chicken paitan ramen", local: "雞白湯拉麵" }]);
  assert.equal(out.caveats_en.length, 2);
});

test("BoundedRateLimiter caps per-IP requests and evicts oldest keys when full", () => {
  const rl = new BoundedRateLimiter(2, 60_000, 2);
  assert.equal(rl.allow("ip-a", 1000), true);
  assert.equal(rl.allow("ip-a", 1001), true);
  assert.equal(rl.allow("ip-a", 1002), false);
  assert.equal(rl.allow("ip-b", 1003), true);
  assert.equal(rl.allow("ip-c", 1004), true); // evicts ip-a
  assert.equal(rl.allow("ip-a", 1005), true); // allowed again after eviction
});
