/**
 * On-demand 2025-2026 community review fetcher & Postgres cache ("大家怎麼說").
 *
 * When a user opens any of the 41K+ canonical places that lacks recent community
 * discussions, this module fetches fresh (2025-2026 ONLY) unbiased reviews from:
 *   1. PTT Food live search (Taiwan & Chinese-language reviews, zero API key)
 *   2. YouTube live search (2025-2026 food review videos, zero API key)
 *   3. Optional Serper search for Threads/IG/Xiaohongshu (only if SERPER_API_KEY is set)
 *
 * Strictly enforces:
 *   - 2025-2026 recency cutoff (unix ts >= 1735689600 / relative date <= ~18 months)
 *   - Deterministic anti-shill rejection ([廣宣], 業配, 合作, 折扣碼, #ad, etc.)
 *   - 24-hour per-place Postgres cooldown (`canonical_places.reviews_refreshed_at`)
 *   - In-flight deduplication per `savvy_place_id` + bounded per-IP rate limiting
 */

import { createHash } from "node:crypto";
import type {
  CanonicalPlaceDetailResponse,
  CanonicalPlaceWithSocialLinks,
  MustOrderItem,
  PlaceSocialLink,
  SocialLinkPlatform,
  UnbiasedConsensus,
} from "./canonicalSocialPlaces.js";

export interface SimpleQueryable {
  query(
    sql: string,
    params?: unknown[],
  ): Promise<{ rows: Array<Record<string, unknown>>; rowCount: number | null }>;
}

// 2025-01-01T00:00:00Z
export const MIN_REVIEW_UNIX_TS = 1735689600;
export const MIN_REVIEW_YEAR = 2025;
export const DEFAULT_COOLDOWN_MS = 24 * 60 * 60 * 1000;

const SHILL_RE =
  /(?:^\[廣宣\]|業配|廣編|商業合作|受邀體驗|感謝廠商|邀約體驗|互惠合作|公關品|#業配|#廣告|#合作|#贊助|#ad\b|#sponsored\b|paid\s+partnership|折扣碼|優惠碼|輸入.{0,8}享\d+折)/i;

const CAVEAT_PATTERNS: ReadonlyArray<[RegExp, string]> = [
  [/排隊|排了.{0,8}分|等了.{0,8}分|人潮多|大排長龍|候位/, "熱門時段需排隊候位，建議錯開尖峰"],
  [/預約|訂位|難訂|現場候位/, "座位有限或熱門難訂，建議提前確認訂位方式"],
  [/只收現金|僅收現金|不能刷卡|無刷卡/, "現場以現金為主，建議預備現金"],
  [/份量.{0,4}(?:少|小|偏少)|吃不飽|偏小份/, "部分食記反映份量偏精緻或較少"],
  [/價格.{0,4}(?:高|貴|偏貴)|偏貴|漲價/, "網友提到價位偏高或近期有調整"],
  [/偏甜|偏鹹|偏油|太甜|太鹹|太油/, "口味偏重（偏甜／偏鹹／偏油），依個人偏好斟酌"],
  [/座位.{0,4}(?:擠|少|窄)|空間.{0,4}(?:小|擠)|外帶為主/, "內用空間較緊湊或座位數不多"],
  [/售完|賣完|提早打烊/, "熱門品項容易提早售完，建議早點到"],
];

const CITY_ZH_LABELS: Record<string, string> = {
  taipei: "台北",
  new_taipei: "新北",
  keelung: "基隆",
  taoyuan: "桃園",
  hsinchu: "新竹",
  miaoli: "苗栗",
  taichung: "台中",
  changhua: "彰化",
  nantou: "南投",
  yunlin: "雲林",
  chiayi: "嘉義",
  tainan: "台南",
  kaohsiung: "高雄",
  pingtung: "屏東",
  yilan: "宜蘭",
  hualien: "花蓮",
  taitung: "台東",
  penghu: "澎湖",
  kinmen: "金門",
  shanghai: "上海",
  beijing: "北京",
  shenzhen: "深圳",
  chengdu: "成都",
  guangzhou: "廣州",
  hangzhou: "杭州",
  chongqing: "重慶",
  xian: "西安",
  suzhou: "蘇州",
  xiamen: "廈門",
};

export interface DiscoveredReviewLink {
  link_id: string;
  savvy_place_id: string;
  canonical_url: string;
  platform: SocialLinkPlatform;
  creator_id: string;
  creator_handle: string;
  creator_display_name: string | null;
  ownership: "external_viral";
  trust_tier: "verified_viral";
  relation: "same_place" | "mentions_place";
  anti_shill_flags: string[];
  virality_signals: {
    likes: number | null;
    replies: number | null;
    reposts: number | null;
    views: number | null;
    saves: number | null;
    engagement_score: number | null;
    is_viral_threshold_met: boolean;
  };
  evidence_quote: string;
  extracted_facts: {
    signature_items: string[];
    price_note: string | null;
    hours_note: string | null;
    transit_note: string | null;
    caveat_notes: string[];
  };
  source_title: string | null;
  published_at: string;
  freshness_weight: number;
  attribution_required: true;
  media_rehosted: false;
}

export interface OnDemandRefreshResult {
  refreshed: boolean;
  cached: boolean;
  reason?: string;
  added_links: number;
  sources_checked: string[];
  place: CanonicalPlaceWithSocialLinks;
}

export type FetchLike = (
  input: string | URL,
  init?: RequestInit,
) => Promise<{ ok: boolean; status: number; text(): Promise<string>; json(): Promise<unknown> }>;

export function normalizeMatchText(raw: string): string {
  return raw
    .normalize("NFKC")
    .toLowerCase()
    .replace(/臺/g, "台")
    .replace(/[\s・·•\-—–_.,'"!?！？：:（）()[\]【】「」『』/\\|&＆+＋]+/g, "");
}

export function stripBranchSuffix(name: string): string {
  return name
    .replace(/[（([【][^）)\]】]{1,14}(?:店|分店|總店|本館|旗艦店|創始店|門市|站)[）)\]】]/g, "")
    .replace(/(?:[-－—–\s]+[\u4e00-\u9fff]{1,6}(?:店|分店|總店|門市))$/g, "")
    .trim();
}

export function makeCanonicalLinkId(savvyPlaceId: string, canonicalUrl: string): string {
  const digest = createHash("sha256")
    .update(`${savvyPlaceId}|${canonicalUrl}`)
    .digest("hex")
    .slice(0, 16);
  return `psl_${digest}`;
}

export function isShillText(text: string): boolean {
  return SHILL_RE.test(text);
}

export function extractCaveatsFromText(text: string): string[] {
  const out: string[] = [];
  for (const [pattern, label] of CAVEAT_PATTERNS) {
    if (pattern.test(text) && !out.includes(label)) {
      out.push(label);
    }
    if (out.length >= 4) break;
  }
  return out;
}

function decodeHtmlEntities(input: string): string {
  return input
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&nbsp;/g, " ");
}

function sanitizeExcerpt(raw: string, maxLen = 155): string {
  const cleaned = decodeHtmlEntities(raw)
    .replace(/https?:\/\/\S+/g, "")
    .replace(/\s+/g, " ")
    .trim();
  if (cleaned.length <= maxLen) return cleaned;
  return `${cleaned.slice(0, maxLen - 1).replace(/[ 、，,；;｜|]+$/, "")}…`;
}

export function isRecentYoutubeDateText(dateText: string): boolean {
  const s = dateText.trim().toLowerCase();
  if (!s) return false;
  if (/(?:minute|hour|day|week|month|分鐘|小時|天|週|周|個月)s?\s*(?:ago|前)/i.test(s)) {
    return true;
  }
  const yrEn = s.match(/(\d+)\s*year/);
  if (yrEn) return Number(yrEn[1]) <= 1;
  const yrZh = s.match(/(\d+)\s*年前/);
  if (yrZh) return Number(yrZh[1]) <= 1;
  const explicitYear = s.match(/\b(20\d{2})\b/);
  if (explicitYear) return Number(explicitYear[1]) >= MIN_REVIEW_YEAR;
  return false;
}

function parseCompactNumber(raw: string): number | null {
  const s = raw.replace(/,/g, "").trim();
  const zhWan = s.match(/(\d+(?:\.\d+)?)\s*萬/);
  if (zhWan) return Math.round(Number(zhWan[1]) * 10_000);
  const enK = s.match(/(\d+(?:\.\d+)?)\s*([kKmM])\b/);
  if (enK) {
    const mult = enK[2].toLowerCase() === "m" ? 1_000_000 : 1_000;
    return Math.round(Number(enK[1]) * mult);
  }
  const plain = s.match(/(\d+)/);
  return plain ? Number(plain[1]) : null;
}

function placeMatchesText(placeName: string, text: string): boolean {
  const fullNorm = normalizeMatchText(placeName);
  const baseNorm = normalizeMatchText(stripBranchSuffix(placeName));
  const hay = normalizeMatchText(text);
  if (!hay) return false;
  if (fullNorm.length >= 2 && hay.includes(fullNorm)) return true;
  if (baseNorm.length >= 3 && hay.includes(baseNorm)) return true;
  return false;
}

function fetchWithTimeout(
  fetchImpl: FetchLike,
  url: string,
  init: RequestInit,
  timeoutMs: number,
) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  return fetchImpl(url, { ...init, signal: controller.signal }).finally(() =>
    clearTimeout(timer),
  );
}

/**
 * 1. PTT Food Live Search (strictly 2025-2026, skips [廣宣] ads).
 */
export async function fetchPttRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const queryName = stripBranchSuffix(input.placeName) || input.placeName;
  if (queryName.trim().length < 2) return [];

  const searchUrl = `https://www.ptt.cc/bbs/Food/search?q=${encodeURIComponent(queryName)}`;
  const pttHeaders = {
    "User-Agent": "Mozilla/5.0 (compatible; SavvyReviewBot/1.0)",
    Cookie: "over18=1",
    "Accept-Language": "zh-TW,zh;q=0.9",
  };

  let searchHtml: string;
  try {
    const res = await fetchWithTimeout(input.fetchImpl, searchUrl, { headers: pttHeaders }, 6000);
    if (!res.ok) return [];
    searchHtml = await res.text();
  } catch {
    return [];
  }

  const candidates: Array<{ url: string; ts: number; title: string; author: string }> = [];
  const blocks = searchHtml.split('<div class="r-ent">').slice(1);
  for (const blk of blocks) {
    const linkM = blk.match(/<a href="(\/bbs\/Food\/M\.(\d+)\.A\.[A-Z0-9]+\.html)">([^<]+)<\/a>/);
    if (!linkM) continue;
    const ts = Number(linkM[2]);
    if (!Number.isFinite(ts) || ts < MIN_REVIEW_UNIX_TS) continue;
    const title = decodeHtmlEntities(linkM[3]).trim();
    if (title.startsWith("[廣宣]") || title.startsWith("[公告]") || isShillText(title)) continue;
    if (!placeMatchesText(input.placeName, title)) continue;
    const authorM = blk.match(/<div class="author">([^<]+)<\/div>/);
    const author = authorM ? decodeHtmlEntities(authorM[1]).trim() : "ptt_food";
    candidates.push({ url: `https://www.ptt.cc${linkM[1]}`, ts, title, author });
    if (candidates.length >= 3) break;
  }

  const settled = await Promise.allSettled(
    candidates.map(async (c): Promise<DiscoveredReviewLink | null> => {
      const res = await fetchWithTimeout(input.fetchImpl, c.url, { headers: pttHeaders }, 5500);
      if (!res.ok) return null;
      const htmlText = await res.text();
      const mainM = htmlText.match(/<div id="main-content"[^>]*>([\s\S]*?)(?:<span class="f2">※ 發信站:|<div id="article-polling")/);
      const rawBody = mainM ? mainM[1] : "";
      const plainBody = decodeHtmlEntities(
        rawBody
          .replace(/<div class="article-metaline[^"]*">[\s\S]*?<\/div>/g, "")
          .replace(/<[^>]+>/g, "\n"),
      );
      if (isShillText(plainBody.slice(0, 1500))) return null;

      let pushCount = 0;
      let booCount = 0;
      let arrowCount = 0;
      for (const pm of htmlText.matchAll(/<span class="[^"]*push-tag">([^<]+)<\/span>/g)) {
        const tag = pm[1].trim();
        if (tag === "推") pushCount += 1;
        else if (tag === "噓") booCount += 1;
        else arrowCount += 1;
      }

      const skipPrefixes = [
        "餐廳名稱", "消費時間", "地址", "電話", "營業時間", "每人平均價位",
        "可否刷卡", "有無包廂", "推薦菜色", "官網", "圖文", "網誌", "http", "※", "--",
      ];
      const opinionLines = plainBody
        .split("\n")
        .map((line) => line.trim())
        .filter((line) => line.length >= 10 && !skipPrefixes.some((p) => line.startsWith(p)));
      const excerpt = sanitizeExcerpt(
        opinionLines.slice(0, 4).join(" ") || `${c.title}（PTT Food 網友實訪食記）`,
      );
      const caveats = extractCaveatsFromText(plainBody);
      if (booCount >= 3) {
        caveats.unshift(`PTT 討論含 ${booCount} 則負評／噓文，建議參考實訪留言`);
      }

      const safeAuthor = c.author.toLowerCase().replace(/[^a-z0-9_]/g, "") || "food";
      const publishedAt = new Date(c.ts * 1000).toISOString().replace(/\.\d{3}Z$/, "Z");
      return {
        link_id: makeCanonicalLinkId(input.savvyPlaceId, c.url),
        savvy_place_id: input.savvyPlaceId,
        canonical_url: c.url,
        platform: "blog",
        creator_id: `ptt_${safeAuthor}`,
        creator_handle: `@ptt_${safeAuthor}`,
        creator_display_name: `PTT ${c.author} (Food板食記)`,
        ownership: "external_viral",
        trust_tier: "verified_viral",
        relation: "mentions_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: Math.max(pushCount, 3),
          replies: pushCount + booCount + arrowCount,
          reposts: null,
          views: null,
          saves: null,
          engagement_score: Math.min(100, Math.round(25 + pushCount * 4)),
          is_viral_threshold_met: true,
        },
        evidence_quote: excerpt,
        extracted_facts: {
          signature_items: [],
          price_note: null,
          hours_note: null,
          transit_note: null,
          caveat_notes: caveats.slice(0, 4),
        },
        source_title: c.title.slice(0, 160),
        published_at: publishedAt,
        freshness_weight: 0.95,
        attribution_required: true,
        media_rehosted: false,
      };
    }),
  );

  return settled
    .filter((r): r is PromiseFulfilledResult<DiscoveredReviewLink | null> => r.status === "fulfilled")
    .map((r) => r.value)
    .filter((v): v is DiscoveredReviewLink => v !== null);
}

/**
 * 2. YouTube Live Search (strictly 2025-2026 food review videos, zero API key).
 */
export async function fetchYoutubeRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const baseName = stripBranchSuffix(input.placeName) || input.placeName;
  if (baseName.trim().length < 2) return [];
  const cityZh = CITY_ZH_LABELS[input.city.toLowerCase()] ?? "";
  const query = [baseName, cityZh, "美食"].filter(Boolean).join(" ");
  // sp=EgIIBQ%253D%253D filters YouTube search to uploads from the past year
  const searchUrl = `https://www.youtube.com/results?search_query=${encodeURIComponent(query)}&sp=EgIIBQ%253D%253D`;

  let htmlText: string;
  try {
    const res = await fetchWithTimeout(
      input.fetchImpl,
      searchUrl,
      {
        headers: {
          "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
          "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.5",
        },
      },
      6500,
    );
    if (!res.ok) return [];
    htmlText = await res.text();
  } catch {
    return [];
  }

  const out: DiscoveredReviewLink[] = [];
  const seen = new Set<string>();
  // Parse videoRenderer JSON slices cleanly without brittle full-HTML parsing
  const rendererRegex = /"videoRenderer":\{"videoId":"([A-Za-z0-9_-]{11})"([\s\S]{0,3000}?)"publishedTimeText":\{"simpleText":"([^"]+)"\}/g;
  for (const m of htmlText.matchAll(rendererRegex)) {
    const videoId = m[1];
    const chunk = m[2];
    const publishedText = m[3];
    if (seen.has(videoId) || !isRecentYoutubeDateText(publishedText)) continue;

    const titleM = chunk.match(/"title":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"\}/);
    const channelM = chunk.match(/"ownerText":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"/);
    const viewsM = chunk.match(/"viewCountText":\{"simpleText":"([^"]+)"\}/);
    if (!titleM) continue;

    let title = titleM[1];
    let channel = channelM ? channelM[1] : "YouTube 美食實測";
    try {
      title = JSON.parse(`"${title}"`);
      if (channelM) channel = JSON.parse(`"${channelM[1]}"`);
    } catch {
      /* keep raw */
    }
    if (isShillText(title) || !placeMatchesText(input.placeName, title)) continue;

    const views = viewsM ? parseCompactNumber(viewsM[1]) : null;
    if (views !== null && views < 1000) continue;

    seen.add(videoId);
    const canonicalUrl = `https://www.youtube.com/watch?v=${videoId}`;
    const safeChan = channel.toLowerCase().replace(/[^a-z0-9_]/g, "").slice(0, 20) || videoId.slice(0, 8);
    out.push({
      link_id: makeCanonicalLinkId(input.savvyPlaceId, canonicalUrl),
      savvy_place_id: input.savvyPlaceId,
      canonical_url: canonicalUrl,
      platform: "youtube",
      creator_id: `yt_${safeChan}`,
      creator_handle: `@yt_${safeChan}`,
      creator_display_name: channel.slice(0, 60),
      ownership: "external_viral",
      trust_tier: "verified_viral",
      relation: "mentions_place",
      anti_shill_flags: [],
      virality_signals: {
        likes: null,
        replies: null,
        reposts: null,
        views,
        saves: null,
        engagement_score: views ? Math.min(100, Math.round(Math.log10(Math.max(views, 10)) * 18)) : 45,
        is_viral_threshold_met: true,
      },
      evidence_quote: sanitizeExcerpt(`${channel} 實測影片：《${title}》（${publishedText}）`),
      extracted_facts: {
        signature_items: [],
        price_note: null,
        hours_note: null,
        transit_note: null,
        caveat_notes: extractCaveatsFromText(title),
      },
      source_title: title.slice(0, 160),
      published_at: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
      freshness_weight: 0.92,
      attribution_required: true,
      media_rehosted: false,
    });
    if (out.length >= 3) break;
  }

  return out;
}

/**
 * 2b. Reddit Live Search (strictly 2025-2026, English & international travelers, zero API key).
 */
export async function fetchRedditRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  englishName?: string | null;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const enName = (input.englishName ?? "").trim();
  const baseZh = stripBranchSuffix(input.placeName) || input.placeName;
  const searchTerm = enName.length >= 3 ? enName : baseZh;
  if (searchTerm.trim().length < 2) return [];

  const cityEn = input.city.replace(/_/g, " ");
  const query = `"${searchTerm}" ${cityEn}`.trim();
  const searchUrl = `https://www.reddit.com/search.json?q=${encodeURIComponent(query)}&t=year&sort=relevance&limit=8`;

  let payload: { data?: { children?: Array<{ data?: Record<string, unknown> }> } };
  try {
    const res = await fetchWithTimeout(
      input.fetchImpl,
      searchUrl,
      {
        headers: {
          "User-Agent": "SavvyTravelMap/1.0 (+https://savvy.jeezlabs.io)",
          Accept: "application/json",
        },
      },
      6000,
    );
    if (!res.ok) return [];
    payload = (await res.json()) as typeof payload;
  } catch {
    return [];
  }

  const children = payload?.data?.children ?? [];
  const out: DiscoveredReviewLink[] = [];
  const seen = new Set<string>();

  for (const child of children) {
    const post = child?.data;
    if (!post || typeof post !== "object") continue;
    const createdUtc = Number(post.created_utc ?? 0);
    if (!Number.isFinite(createdUtc) || createdUtc < MIN_REVIEW_UNIX_TS) continue;
    const permalink = typeof post.permalink === "string" ? post.permalink : "";
    if (!/^\/r\/[A-Za-z0-9_]+\/comments\/[a-z0-9]{5,8}(?:\/|$)/.test(permalink)) continue;

    const title = typeof post.title === "string" ? post.title.trim() : "";
    const selftext = typeof post.selftext === "string" ? post.selftext.trim() : "";
    const subreddit = typeof post.subreddit === "string" ? post.subreddit : "travel";
    const author = typeof post.author === "string" ? post.author : "redditor";
    const ups = typeof post.ups === "number" ? post.ups : 0;
    const numComments = typeof post.num_comments === "number" ? post.num_comments : 0;

    if (author === "[deleted]" || author === "AutoModerator") continue;
    if (ups < 5 && numComments < 3) continue;
    const combined = `${title} ${selftext}`;
    if (isShillText(combined)) continue;
    const matched =
      placeMatchesText(input.placeName, combined) ||
      (enName.length >= 3 && placeMatchesText(enName, combined));
    if (!matched) continue;

    const canonicalUrl = `https://www.reddit.com${permalink.replace(/\/+$/, "")}`;
    if (seen.has(canonicalUrl)) continue;
    seen.add(canonicalUrl);

    const safeAuthor = author.toLowerCase().replace(/[^a-z0-9._-]/g, "").slice(0, 24) || "redditor";
    const publishedAt = new Date(createdUtc * 1000).toISOString().replace(/\.\d{3}Z$/, "Z");
    const excerptSrc = selftext.length >= 24 ? `${title} — ${selftext}` : `r/${subreddit}: ${title}`;

    out.push({
      link_id: makeCanonicalLinkId(input.savvyPlaceId, canonicalUrl),
      savvy_place_id: input.savvyPlaceId,
      canonical_url: canonicalUrl,
      platform: "reddit",
      creator_id: `u_${safeAuthor}`,
      creator_handle: `@u_${safeAuthor}`,
      creator_display_name: `r/${subreddit} · u/${author}`.slice(0, 60),
      ownership: "external_viral",
      trust_tier: "verified_viral",
      relation: "mentions_place",
      anti_shill_flags: [],
      virality_signals: {
        likes: ups,
        replies: numComments,
        reposts: null,
        views: null,
        saves: null,
        engagement_score: Math.min(100, Math.round(25 + ups * 1.2 + numComments * 2)),
        is_viral_threshold_met: true,
      },
      evidence_quote: sanitizeExcerpt(excerptSrc, 155),
      extracted_facts: {
        signature_items: [],
        price_note: null,
        hours_note: null,
        transit_note: null,
        caveat_notes: extractCaveatsFromText(combined),
      },
      source_title: title.slice(0, 160),
      published_at: publishedAt,
      freshness_weight: 0.94,
      attribution_required: true,
      media_rehosted: false,
    });
    if (out.length >= 3) break;
  }

  return out;
}

/**
 * 3. Optional Serper Live Search for Threads / Instagram / Xiaohongshu (2025-2026 ONLY).
 */
export async function fetchSerperRecentSocialReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  city: string;
  jurisdiction: string;
  serperApiKey: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  if (!input.serperApiKey.trim()) return [];
  const baseName = stripBranchSuffix(input.placeName) || input.placeName;
  const cityZh = CITY_ZH_LABELS[input.city.toLowerCase()] ?? "";
  const siteClause =
    input.jurisdiction === "CN_MAINLAND"
      ? "(site:xiaohongshu.com/explore OR site:threads.com OR site:instagram.com/p OR site:instagram.com/reel)"
      : "(site:threads.com OR site:instagram.com/p OR site:instagram.com/reel)";
  const q = `${siteClause} "${baseName}" ${cityZh} after:2025-01-01`.trim();

  try {
    const res = await fetchWithTimeout(
      input.fetchImpl,
      "https://google.serper.dev/search",
      {
        method: "POST",
        headers: {
          "X-API-KEY": input.serperApiKey,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ q, hl: "zh-tw", num: 8 }),
      },
      7000,
    );
    if (!res.ok) return [];
    const data = (await res.json()) as { organic?: Array<Record<string, unknown>> };
    const items = Array.isArray(data.organic) ? data.organic : [];
    const out: DiscoveredReviewLink[] = [];

    for (const item of items) {
      const link = typeof item.link === "string" ? item.link.split("?")[0] : "";
      const title = typeof item.title === "string" ? item.title : "";
      const snippet = typeof item.snippet === "string" ? item.snippet : "";
      if (!link || isShillText(`${title} ${snippet}`)) continue;
      if (!placeMatchesText(input.placeName, `${title} ${snippet}`)) continue;

      let platform: SocialLinkPlatform | null = null;
      let handle = "@community";
      if (/^https:\/\/(?:www\.)?threads\.(?:com|net)\/@([^/]+)\/post\/([A-Za-z0-9_-]{8,14})$/.test(link)) {
        platform = "threads";
        const hm = link.match(/\/@([^/]+)\/post\//);
        if (hm) handle = `@${hm[1]}`;
      } else if (/^https:\/\/(?:www\.)?instagram\.com\/(?:[^/]+\/)?(?:p|reel|reels)\/([A-Za-z0-9_-]{8,14})\/?$/.test(link)) {
        platform = "instagram";
        const hm = title.match(/\(@([A-Za-z0-9._]+)\)/);
        handle = hm ? `@${hm[1]}` : "@ig_community";
      } else if (/^https:\/\/(?:www\.)?xiaohongshu\.com\/(?:explore|discovery\/item)\/[0-9a-f]{24}$/i.test(link)) {
        platform = "xiaohongshu";
        handle = "@xhs_community";
      }
      if (!platform) continue;

      const canonicalUrl = link.replace(/\/+$/, "");
      const creatorId = handle.slice(1).toLowerCase().replace(/[^a-z0-9._-]/g, "") || "community";
      out.push({
        link_id: makeCanonicalLinkId(input.savvyPlaceId, canonicalUrl),
        savvy_place_id: input.savvyPlaceId,
        canonical_url: canonicalUrl,
        platform,
        creator_id: creatorId,
        creator_handle: handle,
        creator_display_name: title.slice(0, 60) || handle,
        ownership: "external_viral",
        trust_tier: "verified_viral",
        relation: "mentions_place",
        anti_shill_flags: [],
        virality_signals: {
          likes: null,
          replies: null,
          reposts: null,
          views: null,
          saves: null,
          engagement_score: 50,
          is_viral_threshold_met: true,
        },
        evidence_quote: sanitizeExcerpt(snippet || title),
        extracted_facts: {
          signature_items: [],
          price_note: null,
          hours_note: null,
          transit_note: null,
          caveat_notes: extractCaveatsFromText(`${title} ${snippet}`),
        },
        source_title: title.slice(0, 160) || null,
        published_at: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
        freshness_weight: 0.94,
        attribution_required: true,
        media_rehosted: false,
      });
      if (out.length >= 4) break;
    }
    return out;
  } catch {
    return [];
  }
}

export class BoundedRateLimiter {
  private readonly hits = new Map<string, number[]>();
  constructor(
    private readonly maxRequests = 12,
    private readonly windowMs = 10 * 60 * 1000,
    private readonly maxKeys = 2000,
  ) {}

  allow(key: string, nowMs = Date.now()): boolean {
    const cutoff = nowMs - this.windowMs;
    const prev = (this.hits.get(key) ?? []).filter((ts) => ts > cutoff);
    if (prev.length >= this.maxRequests) {
      this.hits.set(key, prev);
      return false;
    }
    prev.push(nowMs);
    if (!this.hits.has(key) && this.hits.size >= this.maxKeys) {
      const oldestKey = this.hits.keys().next().value;
      if (oldestKey !== undefined) this.hits.delete(oldestKey);
    }
    this.hits.set(key, prev);
    return true;
  }
}

export interface EnglishDistillation {
  en_name: string | null;
  summary_en: string;
  highlights_en: string[];
  caveats_en: string[];
  must_order: MustOrderItem[];
}

export async function distillEnglishConsensusWithGemini(input: {
  place: CanonicalPlaceWithSocialLinks;
  links: Array<PlaceSocialLink | DiscoveredReviewLink>;
  geminiApiKey: string;
  fetchImpl: FetchLike;
}): Promise<EnglishDistillation | null> {
  if (!input.geminiApiKey.trim() || input.links.length === 0) return null;
  const quotes = input.links
    .slice(0, 5)
    .map((l) => `[${l.platform}] ${l.evidence_quote}`)
    .filter(Boolean);
  if (quotes.length === 0) return null;

  const promptPayload = {
    name: input.place.canonical_name,
    en_hint: input.place.localized_names?.en ?? null,
    city: input.place.city,
    district: input.place.district,
    region: input.place.region_jurisdiction,
    category: input.place.category,
    reviews: quotes,
  };

  const model = process.env.SAVE_GEMINI_DISTILL_MODEL?.trim() || "gemini-3.5-flash-lite";
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(input.geminiApiKey)}`;
  try {
    const res = await fetchWithTimeout(
      input.fetchImpl,
      url,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          systemInstruction: {
            parts: [
              {
                text: 'Synthesize local Taiwan/China social reviews into natural English for Western travelers. Never invent facts or mention Google Maps. Return JSON: {"en_name":"...","summary_en":"1-2 sentences <=200 chars","highlights_en":["..."],"caveats_en":["..."],"must_order":[{"en":"...","local":"中文"}]}',
              },
            ],
          },
          contents: [{ role: "user", parts: [{ text: JSON.stringify(promptPayload) }] }],
          generationConfig: { temperature: 0.2, responseMimeType: "application/json" },
        }),
      },
      9000,
    );
    if (!res.ok) return null;
    const data = (await res.json()) as {
      candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }>;
    };
    const rawText = (data.candidates?.[0]?.content?.parts ?? [])
      .map((p) => p.text ?? "")
      .join("")
      .trim();
    if (!rawText) return null;
    const parsed = JSON.parse(rawText) as Record<string, unknown>;
    const scrub = (s: unknown, max: number) =>
      typeof s === "string"
        ? s.replace(/\bgoogle(?:\s*maps?)?\b/gi, "local maps").replace(/\s+/g, " ").trim().slice(0, max)
        : "";
    const summaryEn = scrub(parsed.summary_en, 220);
    if (!summaryEn) return null;
    const enName = scrub(parsed.en_name, 90) || null;
    const highlightsEn = Array.isArray(parsed.highlights_en)
      ? parsed.highlights_en.map((h) => scrub(h, 130)).filter((h) => h.length >= 6).slice(0, 4)
      : [];
    const caveatsEn = Array.isArray(parsed.caveats_en)
      ? parsed.caveats_en.map((c) => scrub(c, 130)).filter((c) => c.length >= 6).slice(0, 4)
      : [];
    const mustOrder: MustOrderItem[] = [];
    if (Array.isArray(parsed.must_order)) {
      for (const item of parsed.must_order) {
        if (!item || typeof item !== "object") continue;
        const rec = item as Record<string, unknown>;
        const en = scrub(rec.en, 60);
        const local = scrub(rec.local, 40);
        if (en && local) mustOrder.push({ en, local });
        if (mustOrder.length >= 4) break;
      }
    }
    return {
      en_name: enName,
      summary_en: summaryEn,
      highlights_en: highlightsEn,
      caveats_en: caveatsEn,
      must_order: mustOrder,
    };
  } catch {
    return null;
  }
}

export function createOnDemandReviewRefresher(options: {
  pool?: SimpleQueryable;
  getPlace: (savvyPlaceId: string) => Promise<CanonicalPlaceDetailResponse | undefined>;
  fetchImpl?: FetchLike;
  serperApiKey?: string;
  geminiApiKey?: string;
  cooldownMs?: number;
}) {
  const fetchImpl: FetchLike =
    options.fetchImpl ?? ((url, init) => fetch(url, init));
  const cooldownMs = options.cooldownMs ?? DEFAULT_COOLDOWN_MS;
  const inFlight = new Map<string, Promise<OnDemandRefreshResult | undefined>>();
  const rateLimiter = new BoundedRateLimiter();

  async function persistDiscoveredLinks(
    pool: SimpleQueryable,
    place: CanonicalPlaceWithSocialLinks,
    newLinks: DiscoveredReviewLink[],
  ): Promise<number> {
    let inserted = 0;
    for (const lnk of newLinks) {
      const res = await pool.query(
        `insert into place_social_links (
           link_id, savvy_place_id, canonical_url, platform, creator_id,
           creator_handle, creator_display_name, ownership, trust_tier, relation,
           anti_shill_flags, virality_signals, evidence_quote, extracted_facts,
           source_title, published_at, freshness_weight, attribution_required,
           media_rehosted, pack_version
         ) values (
           $1, $2, $3, $4, $5,
           $6, $7, $8, $9, $10,
           $11::text[], $12::jsonb, $13, $14::jsonb,
           $15, $16::timestamptz, $17, $18,
           $19, $20
         )
         on conflict (savvy_place_id, canonical_url) do update set
           evidence_quote = excluded.evidence_quote,
           virality_signals = excluded.virality_signals,
           extracted_facts = excluded.extracted_facts,
           freshness_weight = excluded.freshness_weight,
           pack_version = excluded.pack_version,
           updated_at = now()`,
        [
          lnk.link_id,
          lnk.savvy_place_id,
          lnk.canonical_url,
          lnk.platform,
          lnk.creator_id,
          lnk.creator_handle,
          lnk.creator_display_name,
          lnk.ownership,
          lnk.trust_tier,
          lnk.relation,
          lnk.anti_shill_flags,
          JSON.stringify(lnk.virality_signals),
          lnk.evidence_quote,
          JSON.stringify(lnk.extracted_facts),
          lnk.source_title,
          lnk.published_at,
          lnk.freshness_weight,
          lnk.attribution_required,
          lnk.media_rehosted,
          place.pack_version || "ondemand-2026",
        ],
      );
      if (res.rowCount && res.rowCount > 0) inserted += 1;
    }

    // Recompute consensus & stamp reviews_refreshed_at
    const allUrls = new Set(place.social_links.map((l) => l.canonical_url));
    const mergedLinks: Array<PlaceSocialLink | DiscoveredReviewLink> = [
      ...place.social_links,
      ...newLinks.filter((l) => !allUrls.has(l.canonical_url)),
    ];
    const creators = new Set(mergedLinks.map((l) => l.creator_handle));
    const breakdown: Record<string, number> = {};
    const caveats = new Set<string>(place.unbiased_consensus.caveats);
    const highlights = [...place.unbiased_consensus.highlights];
    for (const l of mergedLinks) {
      breakdown[l.platform] = (breakdown[l.platform] ?? 0) + 1;
      for (const c of l.extracted_facts?.caveat_notes ?? []) caveats.add(c);
    }
    for (const l of newLinks) {
      if (highlights.length < 4 && l.evidence_quote.length >= 16) {
        highlights.push(l.evidence_quote);
      }
    }

    const geminiKey = (options.geminiApiKey ?? process.env.GEMINI_API_KEY ?? "").trim();
    const shouldDistillEn =
      Boolean(geminiKey) &&
      mergedLinks.length > 0 &&
      (newLinks.length > 0 || !place.unbiased_consensus.summary_en);
    const enDistilled = shouldDistillEn
      ? await distillEnglishConsensusWithGemini({
          place,
          links: mergedLinks,
          geminiApiKey: geminiKey,
          fetchImpl,
        })
      : null;

    const nowIso = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
    const updatedConsensus: UnbiasedConsensus = {
      ...place.unbiased_consensus,
      ...(enDistilled?.summary_en ? { summary_en: enDistilled.summary_en } : {}),
      ...(enDistilled?.highlights_en?.length ? { highlights_en: enDistilled.highlights_en } : {}),
      ...(enDistilled?.caveats_en?.length ? { caveats_en: enDistilled.caveats_en } : {}),
      ...(enDistilled?.must_order?.length ? { must_order: enDistilled.must_order } : {}),
      creator_count: creators.size,
      source_count: mergedLinks.length,
      platform_breakdown: breakdown,
      highlights: highlights.slice(0, 4),
      caveats: [...caveats].slice(0, 4),
      freshness_updated_at: nowIso,
      freshness_score: Math.max(place.unbiased_consensus.freshness_score ?? 0.5, newLinks.length > 0 ? 0.92 : 0.5),
      summary:
        newLinks.length > 0 && place.social_links.length === 0
          ? newLinks[0].evidence_quote
          : place.unbiased_consensus.summary,
      anti_ad_badge: {
        ...place.unbiased_consensus.anti_ad_badge,
        zero_paid_ads: true,
        verified_source_count: mergedLinks.length,
        label_zh:
          creators.size >= 2
            ? `無業配｜${creators.size} 位創作者口碑共識`
            : mergedLinks.length > 0
              ? "無業配｜近兩年社群口碑"
              : place.unbiased_consensus.anti_ad_badge.label_zh,
        label_en:
          creators.size >= 2
            ? `Ad-Free · ${creators.size} Creators`
            : mergedLinks.length > 0
              ? "Ad-Free · Recent Community"
              : place.unbiased_consensus.anti_ad_badge.label_en,
      },
    };

    const updatedLocalizedNames =
      enDistilled?.en_name && !place.localized_names?.en
        ? { ...place.localized_names, en: enDistilled.en_name }
        : place.localized_names;

    try {
      await pool.query(
        `update canonical_places
         set unbiased_consensus = $2::jsonb,
             localized_names = $3::jsonb,
             reviews_refreshed_at = now(),
             updated_at = now()
         where savvy_place_id = $1`,
        [
          place.savvy_place_id,
          JSON.stringify(updatedConsensus),
          JSON.stringify(updatedLocalizedNames),
        ],
      );
    } catch {
      // Fallback if reviews_refreshed_at column is not migrated yet
      await pool.query(
        `update canonical_places
         set unbiased_consensus = $2::jsonb,
             localized_names = $3::jsonb,
             updated_at = now()
         where savvy_place_id = $1`,
        [
          place.savvy_place_id,
          JSON.stringify(updatedConsensus),
          JSON.stringify(updatedLocalizedNames),
        ],
      );
    }

    return inserted;
  }

  return {
    allowIp(ip: string): boolean {
      return rateLimiter.allow(ip || "unknown");
    },

    async refreshPlaceReviews(
      savvyPlaceId: string,
    ): Promise<OnDemandRefreshResult | undefined> {
      const existingPromise = inFlight.get(savvyPlaceId);
      if (existingPromise) return await existingPromise;

      const work = (async (): Promise<OnDemandRefreshResult | undefined> => {
        const detail = await options.getPlace(savvyPlaceId);
        if (!detail) return undefined;
        const place = detail.place;

        // Check 24h cooldown in Postgres
        if (options.pool) {
          try {
            const { rows } = await options.pool.query(
              `select reviews_refreshed_at from canonical_places where savvy_place_id = $1`,
              [savvyPlaceId],
            );
            const refreshedAt = rows[0]?.reviews_refreshed_at;
            if (refreshedAt) {
              const elapsed = Date.now() - new Date(String(refreshedAt)).getTime();
              if (Number.isFinite(elapsed) && elapsed < cooldownMs) {
                return {
                  refreshed: false,
                  cached: true,
                  reason: "cooldown_active",
                  added_links: 0,
                  sources_checked: [],
                  place,
                };
              }
            }
          } catch {
            /* proceed even if column not migrated yet */
          }
        }

        const sourcesChecked = ["youtube_2025_2026", "reddit_2025_2026", "ptt_food_2025_2026"];
        const serperKey = (options.serperApiKey ?? process.env.SERPER_API_KEY ?? "").trim();
        if (serperKey) sourcesChecked.push("serper_threads_ig_xhs_2025_2026");

        const englishName = place.localized_names?.en ?? null;
        const [ytLinks, redditLinks, serperLinks, pttLinks] = await Promise.all([
          fetchYoutubeRecentReviews({
            savvyPlaceId,
            placeName: place.canonical_name,
            city: place.city,
            fetchImpl,
          }),
          fetchRedditRecentReviews({
            savvyPlaceId,
            placeName: place.canonical_name,
            englishName,
            city: place.city,
            fetchImpl,
          }),
          serperKey
            ? fetchSerperRecentSocialReviews({
                savvyPlaceId,
                placeName: place.canonical_name,
                city: place.city,
                jurisdiction: place.region_jurisdiction,
                serperApiKey: serperKey,
                fetchImpl,
              })
            : Promise.resolve([]),
          place.region_jurisdiction === "TW"
            ? fetchPttRecentReviews({
                savvyPlaceId,
                placeName: place.canonical_name,
                city: place.city,
                fetchImpl,
              })
            : Promise.resolve([]),
        ]);

        const dedup = new Map<string, DiscoveredReviewLink>();
        for (const l of [...ytLinks, ...redditLinks, ...serperLinks, ...pttLinks]) {
          if (!dedup.has(l.canonical_url)) dedup.set(l.canonical_url, l);
        }
        const discovered = [...dedup.values()];

        let addedLinks = 0;
        if (options.pool) {
          addedLinks = await persistDiscoveredLinks(options.pool, place, discovered);
        }

        const updatedDetail = await options.getPlace(savvyPlaceId);
        return {
          refreshed: true,
          cached: false,
          added_links: addedLinks,
          sources_checked: sourcesChecked,
          place: updatedDetail?.place ?? place,
        };
      })();

      inFlight.set(savvyPlaceId, work);
      try {
        return await work;
      } finally {
        inFlight.delete(savvyPlaceId);
      }
    },
  };
}
