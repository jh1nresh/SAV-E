import assert from "node:assert/strict";
import test from "node:test";
import {
  CANONICAL_SCHEMA_VERSION,
  PUBLIC_PACK_POLICY,
  parsePlaceSocialLink,
  type CanonicalPlaceDetailResponse,
} from "./canonicalSocialPlaces.js";
import {
  BoundedRateLimiter,
  MIN_REVIEW_UNIX_TS,
  createOnDemandReviewRefresher,
  distillEnglishConsensusWithGemini,
  fetchPttRecentReviews,
  fetchRedditRecentReviews,
  fetchSerperRecentSocialReviews,
  fetchYoutubeRecentReviews,
  isRecentYoutubeDateText,
  isShillText,
  scrubVendorMentions,
  type DiscoveredReviewLink,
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

function assertSqlPlaceSocialLinkInvariants(link: DiscoveredReviewLink): void {
  // Verify against every CHECK constraint in backend/sql/canonical-social-places.sql
  assert.match(link.link_id, /^psl_[a-z0-9]{12,32}$/);
  assert.match(link.savvy_place_id, /^svp_[a-z0-9]+(?:_[a-z0-9]+)+$/);
  assert.match(link.canonical_url, /^https?:\/\//);
  assert.ok(link.canonical_url.length <= 2048);
  assert.match(link.creator_id, /^[a-z0-9._-]+$/);
  assert.ok(link.creator_id.length <= 80);
  assert.match(link.creator_handle, /^@[A-Za-z0-9._-]+$/);
  assert.ok(link.creator_handle.length <= 80);
  assert.equal(link.ownership, "external_viral");
  assert.equal(link.trust_tier, "verified_viral");
  assert.ok(link.relation === "same_place" || link.relation === "mentions_place");
  assert.equal(link.anti_shill_flags.length, 0);
  assert.equal(link.attribution_required, true);
  assert.equal(link.media_rehosted, false);
  assert.ok(link.evidence_quote.length >= 1 && link.evidence_quote.length <= 160);
  assert.ok(Array.from(link.evidence_quote).length <= 160);
  assert.equal(hasLoneSurrogate(link.evidence_quote), false);
  if (link.source_title) assert.equal(hasLoneSurrogate(link.source_title), false);
  if (link.creator_display_name) assert.equal(hasLoneSurrogate(link.creator_display_name), false);
  assert.ok(link.freshness_weight >= 0 && link.freshness_weight <= 1);
  assert.ok(!Number.isNaN(new Date(link.published_at).getTime()));
  // Also must pass strict canonicalSocialPlaces parser without throwing
  parsePlaceSocialLink(link);
}

test("P3-ODR-01: ALL 4 fetchers satisfy every place_social_links SQL CHECK constraint under adversarial counterexamples (200+ seeded runs)", async () => {
  const rng = mulberry32(0x70d00001);
  const placeId = "svp_taipei_cat_testramen01";
  const placeName = "勝王拉麵";

  // 1. YouTube counterexamples:
  //    (a) Uppercase videoId + CJK-only channel name (previously produced invalid uppercase creator_id!)
  //    (b) Livestream renderer (no publishedTimeText) right before normal video (previously bled across renderers!)
  //    (c) Emoji-heavy title exceeding 160 UTF-16 code units
  const ytHtml = [
    `"videoRenderer":{"videoId":"LIVEstream1","title":{"runs":[{"text":"勝王拉麵 直播中"}]},"ownerText":{"runs":[{"text":"直播頻道"}]},"viewCountText":{"simpleText":"99,000 watching"}}`,
    `"videoRenderer":{"videoId":"AbCdEfGhIjK","title":{"runs":[{"text":"勝王拉麵 ${"🍜".repeat(100)} 超濃雞白湯"}]},"ownerText":{"runs":[{"text":"老饕實測"}]},"viewCountText":{"simpleText":"85,000 views"},"publishedTimeText":{"simpleText":"2 months ago"}}`,
  ].join(",");
  const ytLinks = await fetchYoutubeRecentReviews({
    savvyPlaceId: placeId,
    placeName,
    city: "taipei",
    fetchImpl: async () => ({ ok: true, status: 200, text: async () => ytHtml, json: async () => ({}) }),
  });
  assert.equal(ytLinks.length, 1, "livestream must not bleed publishedTimeText from adjacent video");
  assert.equal(ytLinks[0]!.canonical_url, "https://www.youtube.com/watch?v=AbCdEfGhIjK");
  assertSqlPlaceSocialLinkInvariants(ytLinks[0]!);

  // 2. Serper counterexamples:
  //    (a) Non-ASCII / %20 / + / >80-char Threads handle (previously violated creator_handle regex!)
  //    (b) URL-only snippet (previously produced empty evidence_quote violating char_length >= 1!)
  const serperHandles = [
    "台灣美食%20+bar",
    "a".repeat(120),
    "MixedCase_User.99",
    "🔥emoji_user",
    "valid_foodie",
  ];
  const serperOrganic = serperHandles.map((h, idx) => ({
    link: `https://www.threads.com/@${h}/post/AbCdEf123${idx}`,
    title: `${placeName} 實訪心得 #${idx}`,
    snippet: idx % 2 === 0 ? "https://www.threads.com/only-a-url" : `${placeName} ${"🔥".repeat(100)} 超好吃`,
  }));
  const serperLinks = await fetchSerperRecentSocialReviews({
    savvyPlaceId: placeId,
    placeName,
    city: "taipei",
    jurisdiction: "TW",
    serperApiKey: "serper-test-key",
    fetchImpl: async () => ({
      ok: true,
      status: 200,
      text: async () => JSON.stringify({ organic: serperOrganic }),
      json: async () => ({ organic: serperOrganic }),
    }),
  });
  assert.equal(serperLinks.length, 4);
  for (const lnk of serperLinks) assertSqlPlaceSocialLinkInvariants(lnk);

  // 3. PTT counterexamples: overlong author, URL-only body, double-encoded HTML &amp;lt;, huge timestamp overflow
  const recentTs = MIN_REVIEW_UNIX_TS + 5_000_000;
  const pttSearchHtml = [
    `<div class="r-ent"><a href="/bbs/Food/M.9999999999999999.A.BAD.html">[食記] 勝王拉麵 溢位時間</a><div class="author">overflow</div></div>`,
    `<div class="r-ent"><a href="/bbs/Food/M.${recentTs}.A.OK2.html">[食記] 勝王拉麵 &amp;lt;實吃&amp;gt;</a><div class="author">${"LongAuthorName".repeat(8)}</div></div>`,
  ].join("");
  const pttArticleHtml = `<div id="main-content">https://imgur.com/only-links-here\n${"🍜".repeat(95)} &amp;lt;tag&amp;gt; 湯頭很濃！<span class="f2">※ 發信站:</span></div>`;
  const pttLinks = await fetchPttRecentReviews({
    savvyPlaceId: placeId,
    placeName,
    city: "taipei",
    fetchImpl: async (u) => ({
      ok: true,
      status: 200,
      text: async () => (String(u).includes("/search?") ? pttSearchHtml : pttArticleHtml),
      json: async () => ({}),
    }),
  });
  assert.equal(pttLinks.length, 1);
  assertSqlPlaceSocialLinkInvariants(pttLinks[0]!);
  assert.ok(!pttLinks[0]!.evidence_quote.includes("<tag>"), "double-encoded &amp;lt; must not decode twice into <tag>");

  // 4. Reddit randomized fuzzing (200 seeded posts: overflow timestamps, emoji quotes, weird authors, bad permalinks)
  const redditChildren: Array<{ data: Record<string, unknown> }> = [];
  for (let i = 0; i < 200; i += 1) {
    const tsChoices = [MIN_REVIEW_UNIX_TS - 10, MIN_REVIEW_UNIX_TS + i * 10000, 1e16, NaN];
    const authors = [`USER_${i}`, `bad!@#$%_${i}`, "AutoModerator", "[deleted]", "x".repeat(90)];
    redditChildren.push({
      data: {
        created_utc: tsChoices[Math.floor(rng() * tsChoices.length)],
        permalink: `/r/taipei/comments/ab${String(i).padStart(4, "0")}/katsuo_ramen_${i}`,
        title: `Katsuo Ramen ${"🍜".repeat(Math.floor(rng() * 110))} #${i}`,
        selftext: rng() < 0.3 ? "https://example.com/only-link" : `Great broth ${"✨".repeat(Math.floor(rng() * 100))}`,
        subreddit: "taipei",
        author: authors[Math.floor(rng() * authors.length)],
        ups: 10 + Math.floor(rng() * 50),
        num_comments: 5,
      },
    });
  }
  const redditLinks = await fetchRedditRecentReviews({
    savvyPlaceId: placeId,
    placeName,
    englishName: "Katsuo Ramen",
    city: "taipei",
    fetchImpl: async () => ({
      ok: true,
      status: 200,
      text: async () => JSON.stringify({ data: { children: redditChildren } }),
      json: async () => ({ data: { children: redditChildren } }),
    }),
  });
  assert.ok(redditLinks.length > 0 && redditLinks.length <= 3);
  for (const lnk of redditLinks) assertSqlPlaceSocialLinkInvariants(lnk);
});

test("P3-ODR-02: pre-2025 cutoff and bounded YouTube relative dates hold across 250 seeded date strings", () => {
  const rng = mulberry32(0x70d00002);
  // Explicit counterexamples that previously leaked through unbounded regex!
  for (const stale of ["25 months ago", "36 個月前", "900 days ago", "150 weeks ago", "2 years ago", "2 年前", "2024年12月"]) {
    assert.equal(isRecentYoutubeDateText(stale), false, `expected stale rejected: ${stale}`);
  }
  for (const fresh of ["18 months ago", "12 個月前", "540 days ago", "78 weeks ago", "1 year ago", "1 年前", "2025年1月", "Streamed 3 months ago"]) {
    assert.equal(isRecentYoutubeDateText(fresh), true, `expected fresh admitted: ${fresh}`);
  }

  for (let i = 0; i < 250; i += 1) {
    const kind = i % 4;
    if (kind === 0) {
      const months = 1 + Math.floor(rng() * 60);
      assert.equal(isRecentYoutubeDateText(`${months} months ago`), months <= 18);
    } else if (kind === 1) {
      const days = 1 + Math.floor(rng() * 1200);
      assert.equal(isRecentYoutubeDateText(`${days} days ago`), days <= 548);
    } else if (kind === 2) {
      const years = 1 + Math.floor(rng() * 10);
      assert.equal(isRecentYoutubeDateText(`${years} years ago`), years <= 1);
    } else {
      const yr = 2015 + Math.floor(rng() * 15);
      assert.equal(isRecentYoutubeDateText(`${yr}年5月`), yr >= 2025);
    }
  }
});

test("P3-ODR-03: anti-shill filter deterministically rejects all sponsored/promo markers across 250 seeded texts", () => {
  const rng = mulberry32(0x70d00003);
  const shillTokens = [
    "[廣宣]", "業配", "廣編", "商業合作", "受邀體驗", "感謝廠商",
    "邀約體驗", "互惠合作", "公關品", "#業配", "#廣告", "#合作",
    "#贊助", "#ad", "#SPONSORED", "paid partnership", "折扣碼", "優惠碼", "輸入SAVVY享8折",
  ];
  const benignSentences = [
    "排隊30分鐘終於吃到，雞白湯濃郁好喝",
    "Great broth and friendly staff, cash only",
    "店內座位不多建議離峰來",
    "Authentic Taiwanese beef noodles near MRT exit 2",
  ];

  for (let i = 0; i < 250; i += 1) {
    const base = benignSentences[i % benignSentences.length]!;
    assert.equal(isShillText(base), false);
    const tok = shillTokens[Math.floor(rng() * shillTokens.length)]!;
    const injected = tok === "[廣宣]" ? `${tok} ${base}` : `${base} ${tok} 推薦`;
    assert.equal(isShillText(injected), true, `expected shill rejection for token ${tok}`);
  }
});

test("P3-ODR-04: BoundedRateLimiter proves memory upper bound, zero-config fail-closed, and exactness under 500 non-monotonic clock-skew ops", () => {
  const rng = mulberry32(0x70d00004);

  // Counterexample 1: maxRequests=0 previously caused UNBOUNDED map growth!
  const zeroReq = new BoundedRateLimiter(0, 60_000, 10);
  for (let i = 0; i < 100; i += 1) {
    assert.equal(zeroReq.allow(`ip-${i}`, 1000 + i), false);
  }
  assert.equal(zeroReq.size, 0, "maxRequests=0 must never allocate entries in hits map");

  // Counterexample 2: maxKeys=0 previously inserted 1 entry violating size <= maxKeys!
  const zeroKeys = new BoundedRateLimiter(5, 60_000, 0);
  assert.equal(zeroKeys.allow("ip-1", 1000), false);
  assert.equal(zeroKeys.size, 0);

  // Counterexample 3: NaN/Infinity nowMs fails closed
  const normalRl = new BoundedRateLimiter(3, 10_000, 5);
  assert.equal(normalRl.allow("ip-nan", Number.NaN), false);
  assert.equal(normalRl.allow("ip-inf", Number.POSITIVE_INFINITY), false);
  assert.equal(normalRl.size, 0);

  // 500 randomized ops with backward/forward clock skew across 40 keys with maxKeys=10, maxRequests=4
  const maxKeys = 10;
  const maxReqs = 4;
  const windowMs = 5_000;
  const rl = new BoundedRateLimiter(maxReqs, windowMs, maxKeys);
  let now = 100_000;
  for (let i = 0; i < 500; i += 1) {
    // Skew backward 25% of the time, forward 75% of the time
    const delta = rng() < 0.25 ? -Math.floor(rng() * 3000) : Math.floor(rng() * 1500);
    now = Math.max(10_000, now + delta);
    const key = `client-${Math.floor(rng() * 40)}`;
    rl.allow(key, now);
    assert.ok(rl.size <= maxKeys, `size ${rl.size} exceeded maxKeys ${maxKeys} at op ${i}`);
  }
});

test("P3-ODR-05: persistDiscoveredLinks batches into 1 unnest query, handles blank pack_version, and cleans up inFlight on rejection", async () => {
  const sample = makeSamplePlaceDetail();
  sample.place.pack_version = "   "; // counterexample: blank whitespace pack_version!
  sample.place.region_jurisdiction = "GLOBAL"; // counterexample: non-TW must not claim ptt_food checked!

  let insertQueryCount = 0;
  let capturedInsertParams: unknown[] | undefined;
  let shouldFailGetPlace = true;

  const mockPool: SimpleQueryable = {
    async query(sql: string, params?: unknown[]) {
      if (sql.includes("select reviews_refreshed_at")) {
        return { rows: [{ reviews_refreshed_at: null }], rowCount: 1 };
      }
      if (sql.includes("insert into place_social_links")) {
        insertQueryCount += 1;
        capturedInsertParams = params;
        const n = Array.isArray(params?.[0]) ? (params![0] as unknown[]).length : 0;
        return { rows: [], rowCount: n };
      }
      return { rows: [], rowCount: 1 };
    },
  };

  const multiFetch: FetchLike = async (url) => {
    const u = String(url);
    if (u.includes("youtube.com")) {
      const html = [1, 2, 3]
        .map(
          (i) =>
            `"videoRenderer":{"videoId":"AbCdEfGh10${i}","title":{"runs":[{"text":"勝王拉麵 實測 ${i}"}]},"ownerText":{"runs":[{"text":"實測頻道"}]},"viewCountText":{"simpleText":"50,000 views"},"publishedTimeText":{"simpleText":"2 months ago"}}`,
        )
        .join(",");
      return { ok: true, status: 200, text: async () => html, json: async () => ({}) };
    }
    if (u.includes("reddit.com")) {
      const payload = {
        data: {
          children: [1, 2, 3].map((i) => ({
            data: {
              created_utc: MIN_REVIEW_UNIX_TS + 10_000_000 + i,
              permalink: `/r/taipei/comments/ok987${i}/katsuo_ramen_${i}`,
              title: `Katsuo Ramen review ${i}`,
              selftext: "Worth visiting for the chicken paitan broth!",
              subreddit: "taipei",
              author: `traveler_${i}`,
              ups: 25,
              num_comments: 10,
            },
          })),
        },
      };
      return { ok: true, status: 200, text: async () => JSON.stringify(payload), json: async () => payload };
    }
    return { ok: true, status: 200, text: async () => "", json: async () => ({}) };
  };

  const refresher = createOnDemandReviewRefresher({
    pool: mockPool,
    getPlace: async () => {
      if (shouldFailGetPlace) throw new Error("transient DB timeout");
      return sample;
    },
    fetchImpl: multiFetch,
  });

  // 1. First call rejects -> inFlight map MUST clean up so retry succeeds!
  await assert.rejects(() => refresher.refreshPlaceReviews(sample.place.savvy_place_id), /transient DB timeout/);

  // 2. Retry succeeds with a SINGLE batched unnest upsert for all 6 links!
  shouldFailGetPlace = false;
  const res = await refresher.refreshPlaceReviews(sample.place.savvy_place_id);
  assert.ok(res);
  assert.equal(res.refreshed, true);
  assert.equal(res.added_links, 6);
  assert.equal(insertQueryCount, 1, "must batch all 6 links into a single unnest SQL upsert");
  assert.ok(!res.sources_checked.includes("ptt_food_2025_2026"), "non-TW place must not list PTT in sources_checked");

  // Verify pack_version fallback (param index 19) is non-blank "ondemand-2026"
  const packVersions = capturedInsertParams?.[19] as string[] | undefined;
  assert.ok(Array.isArray(packVersions) && packVersions.length === 6);
  assert.ok(packVersions.every((pv) => pv === "ondemand-2026"));
});

test("P3-ODR-06: English consensus vendor scrubbing eliminates all Google/gstatic/goo.gl/谷歌 variants across 250 seeded strings", () => {
  const rng = mulberry32(0x70d00006);
  const vendorPayloads = [
    "Google",
    "Google Maps",
    "GoogleMap",
    "Google-Maps",
    "Google Places",
    "Google Reviews",
    "googleapis.com",
    "maps.google.com/place/abc",
    "https://maps.google.com/?q=ramen",
    "https://goo.gl/maps/abc123",
    "https://g.co/kgs/xyz789",
    "gstatic.com/images",
    "谷歌",
    "谷歌地圖",
    "谷歌評論",
  ];
  const forbiddenOutRe = /google|gstatic|goo\.gl|g\.co\/|谷歌/i;

  for (let i = 0; i < 250; i += 1) {
    const v1 = vendorPayloads[Math.floor(rng() * vendorPayloads.length)]!;
    const v2 = vendorPayloads[Math.floor(rng() * vendorPayloads.length)]!;
    const raw = `Rich broth ${"🍜".repeat(Math.floor(rng() * 30))} rated 4.9 on ${v1} and ${v2} with short queues`;
    const maxLen = 40 + Math.floor(rng() * 180);
    const scrubbed = scrubVendorMentions(raw, maxLen);
    assert.equal(forbiddenOutRe.test(scrubbed), false, `vendor token leaked in: ${scrubbed}`);
    assert.ok(scrubbed.length <= maxLen);
    assert.equal(hasLoneSurrogate(scrubbed), false);
  }
});
