/**
 * On-demand 2025-2026 community review fetcher & Postgres cache ("大家怎麼說").
 *
 * Enforces:
 *   - 2025-2026 recency cutoff (unix ts >= 1735689600 / bounded relative date <= ~18 months)
 *   - Deterministic anti-shill rejection ([廣宣], 業配, 合作, 折扣碼, #ad, etc.)
 *   - SQL CHECK constraint invariants for every emitted `place_social_links` row
 *   - 24-hour per-place Postgres cooldown (`canonical_places.reviews_refreshed_at`)
 *   - In-flight deduplication per `savvy_place_id` + bounded per-IP rate limiting
 */

import { createHash } from "node:crypto";
import {
  safeSliceUtf16,
  type CanonicalPlaceDetailResponse,
  type CanonicalPlaceWithSocialLinks,
  type MustOrderItem,
  type PlaceSocialLink,
  type SocialLinkPlatform,
  type UnbiasedConsensus,
} from "./canonicalSocialPlaces.js";

export interface SimpleQueryable {
  query(
    sql: string,
    params?: unknown[],
  ): Promise<{ rows: Array<Record<string, unknown>>; rowCount: number | null }>;
}

// 2025-01-01T00:00:00Z .. 2100-01-01T00:00:00Z
export const MIN_REVIEW_UNIX_TS = 1735689600;
const MAX_REVIEW_UNIX_TS = 4102444800;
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
  taipei: "台北", new_taipei: "新北", keelung: "基隆", taoyuan: "桃園",
  hsinchu: "新竹", miaoli: "苗栗", taichung: "台中", changhua: "彰化",
  nantou: "南投", yunlin: "雲林", chiayi: "嘉義", tainan: "台南",
  kaohsiung: "高雄", pingtung: "屏東", yilan: "宜蘭", hualien: "花蓮",
  taitung: "台東", penghu: "澎湖", kinmen: "金門", shanghai: "上海",
  beijing: "北京", shenzhen: "深圳", chengdu: "成都", guangzhou: "廣州",
  hangzhou: "杭州", chongqing: "重慶", xian: "西安", suzhou: "蘇州",
  xiamen: "廈門",
};

const HTML_ENTITY_MAP: Record<string, string> = {
  "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": '"',
  "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
};
const HTML_ENTITY_RE = /&(?:amp|lt|gt|quot|#39|apos|nbsp);/g;

const PTT_SKIP_PREFIXES = [
  "餐廳名稱", "消費時間", "地址", "電話", "營業時間", "每人平均價位",
  "可否刷卡", "有無包廂", "推薦菜色", "官網", "圖文", "網誌", "http", "※", "--",
];

const GOOGLE_VENDOR_URL_RE = /https?:\/\/\S*(?:google|goo\.gl|g\.co|gstatic)\S*/gi;
const GOOGLE_VENDOR_TEXT_RE =
  /\b(?:maps\.google\.[a-z.]+|google(?:\s*[-_/]?\s*(?:maps?|places?|reviews?|apis?))?|google\w*|gstatic\w*)\b|谷歌(?:地圖|評論|評分)?/gi;

const RELATIVE_YT_UNITS: ReadonlyArray<[RegExp, number]> = [
  [/(\d+)\s*(?:minutes?|分鐘)\s*(?:ago|前)/i, 60 * 24 * 548],
  [/(\d+)\s*(?:hours?|小時)\s*(?:ago|前)/i, 24 * 548],
  [/(\d+)\s*(?:days?|天)\s*(?:ago|前)/i, 548],
  [/(\d+)\s*(?:weeks?|週|周)\s*(?:ago|前)/i, 78],
  [/(\d+)\s*(?:months?|個月)\s*(?:ago|前)/i, 18],
  [/(\d+)\s*(?:years?|年前)/i, 1],
];

const YT_RENDERER_MARKER = '"videoRenderer":{"videoId":"';

export type DiscoveredReviewLink = Omit<
  PlaceSocialLink,
  "ownership" | "trust_tier" | "anti_shill_flags" | "attribution_required" | "media_rehosted"
> & {
  ownership: "external_viral";
  trust_tier: "verified_viral";
  anti_shill_flags: string[];
  attribution_required: true;
  media_rehosted: false;
};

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
      if (out.length >= 4) break;
    }
  }
  return out;
}

function decodeHtmlEntities(input: string): string {
  return input.includes("&")
    ? input.replace(HTML_ENTITY_RE, (entity) => HTML_ENTITY_MAP[entity] ?? entity)
    : input;
}

function toIsoSeconds(ms: number): string {
  return new Date(ms).toISOString().replace(/\.\d{3}Z$/, "Z");
}

function isValidReviewUnixTs(ts: number): boolean {
  return Number.isFinite(ts) && ts >= MIN_REVIEW_UNIX_TS && ts <= MAX_REVIEW_UNIX_TS;
}

function sanitizeExcerpt(raw: string, maxLen = 155, fallback = ""): string {
  const cap = Math.max(1, Math.min(160, maxLen));
  const clean = (s: string) =>
    decodeHtmlEntities(s).replace(/https?:\/\/\S+/g, "").replace(/\s+/g, " ").trim();
  const cleaned = clean(raw) || clean(fallback) || "社群網友實訪心得";
  if (cleaned.length <= cap) return cleaned;
  const sliced = safeSliceUtf16(cleaned, cap - 1).replace(/[ 、，,；;｜|]+$/, "");
  return `${sliced || safeSliceUtf16(cleaned, cap - 1)}…`;
}

function sanitizeCreatorSlug(raw: string, fallback: string, maxLen = 40): string {
  return raw.toLowerCase().replace(/[^a-z0-9._-]/g, "").slice(0, maxLen) || fallback;
}

/**
 * Single validated factory for discovered links. Enforces every SQL CHECK constraint
 * on `place_social_links` so no fetcher can emit a row that fails Postgres insert.
 */
function buildDiscoveredReviewLink(params: {
  savvyPlaceId: string;
  canonicalUrl: string;
  platform: SocialLinkPlatform;
  creatorId: string;
  creatorHandle?: string;
  creatorDisplayName: string | null;
  likes?: number | null;
  replies?: number | null;
  views?: number | null;
  engagementScore: number;
  evidenceQuote: string;
  quoteFallback: string;
  caveatNotes: string[];
  sourceTitle: string | null;
  publishedAtMs: number;
  freshnessWeight: number;
}): DiscoveredReviewLink | null {
  const trimmedUrl = params.canonicalUrl.trim().replace(/\/+$/, "");
  if (!/^https?:\/\/\S+$/i.test(trimmedUrl) || trimmedUrl.length > 2048 || /[\x00-\x1f\x7f]/.test(trimmedUrl)) {
    return null;
  }
  const canonicalUrl = trimmedUrl.replace(/^https?:\/\//i, (m) => m.toLowerCase());
  const creatorId = sanitizeCreatorSlug(params.creatorId, "community", 76);
  const rawHandle = (params.creatorHandle ?? `@${creatorId}`).replace(/^@+/, "");
  const creatorHandle = `@${rawHandle.replace(/[^A-Za-z0-9._-]/g, "").slice(0, 78) || creatorId}`;

  return {
    link_id: makeCanonicalLinkId(params.savvyPlaceId, canonicalUrl),
    savvy_place_id: params.savvyPlaceId,
    canonical_url: canonicalUrl,
    platform: params.platform,
    creator_id: creatorId,
    creator_handle: creatorHandle,
    creator_display_name: params.creatorDisplayName
      ? safeSliceUtf16(params.creatorDisplayName.trim(), 60) || null
      : null,
    ownership: "external_viral",
    trust_tier: "verified_viral",
    relation: "mentions_place",
    anti_shill_flags: [],
    virality_signals: {
      likes: params.likes ?? null,
      replies: params.replies ?? null,
      reposts: null,
      views: params.views ?? null,
      saves: null,
      engagement_score: Math.max(0, Math.min(100, Math.round(params.engagementScore))),
      is_viral_threshold_met: true,
    },
    evidence_quote: sanitizeExcerpt(params.evidenceQuote, 155, params.quoteFallback),
    extracted_facts: {
      signature_items: [],
      price_note: null,
      hours_note: null,
      transit_note: null,
      caveat_notes: params.caveatNotes.slice(0, 4),
    },
    source_title: params.sourceTitle ? safeSliceUtf16(params.sourceTitle.trim(), 160) || null : null,
    published_at: toIsoSeconds(params.publishedAtMs),
    freshness_weight: Math.max(0, Math.min(1, params.freshnessWeight)),
    attribution_required: true,
    media_rehosted: false,
  };
}

export function isRecentYoutubeDateText(dateText: string): boolean {
  const s = dateText.trim().toLowerCase();
  if (!s) return false;
  for (const [re, maxVal] of RELATIVE_YT_UNITS) {
    const m = s.match(re);
    if (m) return Number(m[1]) <= maxVal;
  }
  const explicitYear = s.match(/\b(20\d{2})\b/);
  return explicitYear ? Number(explicitYear[1]) >= MIN_REVIEW_YEAR : false;
}

function parseCompactNumber(raw: string): number | null {
  const s = raw.replace(/,/g, "").trim();
  const zhWan = s.match(/(\d+(?:\.\d+)?)\s*萬/);
  if (zhWan) return Math.round(Number(zhWan[1]) * 10_000);
  const enK = s.match(/(\d+(?:\.\d+)?)\s*([kKmM])\b/);
  if (enK) return Math.round(Number(enK[1]) * (enK[2]!.toLowerCase() === "m" ? 1_000_000 : 1_000));
  const plain = s.match(/(\d+)/);
  return plain ? Number(plain[1]) : null;
}

function createPlaceTextMatcher(...names: Array<string | null | undefined>): (text: string) => boolean {
  const targets: string[] = [];
  for (const raw of names) {
    if (!raw) continue;
    const full = normalizeMatchText(raw);
    if (full.length >= 2 && !targets.includes(full)) targets.push(full);
    const base = normalizeMatchText(stripBranchSuffix(raw));
    if (base.length >= 3 && !targets.includes(base)) targets.push(base);
  }
  return (text: string): boolean => {
    if (targets.length === 0) return false;
    const hay = normalizeMatchText(text);
    return hay.length > 0 && targets.some((t) => hay.includes(t));
  };
}

async function fetchWithTimeout<T>(
  fetchImpl: FetchLike,
  url: string,
  init: RequestInit,
  timeoutMs: number,
  mode: "text" | "json",
): Promise<T | null> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetchImpl(url, { ...init, signal: controller.signal });
    if (!res.ok) return null;
    return (mode === "json" ? await res.json() : await res.text()) as T;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

/** 1. PTT Food Live Search (strictly 2025-2026, skips [廣宣] ads). */
export async function fetchPttRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const queryName = stripBranchSuffix(input.placeName) || input.placeName;
  if (queryName.trim().length < 2) return [];

  const pttHeaders = {
    "User-Agent": "Mozilla/5.0 (compatible; SavvyReviewBot/1.0)",
    Cookie: "over18=1",
    "Accept-Language": "zh-TW,zh;q=0.9",
  };
  const searchHtml = await fetchWithTimeout<string>(
    input.fetchImpl,
    `https://www.ptt.cc/bbs/Food/search?q=${encodeURIComponent(queryName)}`,
    { headers: pttHeaders },
    6000,
    "text",
  );
  if (!searchHtml) return [];

  const matchesPlace = createPlaceTextMatcher(input.placeName);
  const candidates: Array<{ url: string; ts: number; title: string; author: string }> = [];
  const blocks = searchHtml.split('<div class="r-ent">');
  for (let i = 1; i < blocks.length; i += 1) {
    const blk = blocks[i]!;
    const linkM = blk.match(/<a href="(\/bbs\/Food\/M\.(\d+)\.A\.[A-Z0-9]+\.html)">([^<]+)<\/a>/);
    if (!linkM) continue;
    const ts = Number(linkM[2]);
    if (!isValidReviewUnixTs(ts)) continue;
    const title = decodeHtmlEntities(linkM[3]!).trim();
    if (title.startsWith("[廣宣]") || title.startsWith("[公告]") || isShillText(title) || !matchesPlace(title)) {
      continue;
    }
    const authorM = blk.match(/<div class="author">([^<]+)<\/div>/);
    const author = authorM ? decodeHtmlEntities(authorM[1]!).trim() : "ptt_food";
    candidates.push({ url: `https://www.ptt.cc${linkM[1]}`, ts, title, author });
    if (candidates.length >= 3) break;
  }

  const results = await Promise.all(
    candidates.map(async (c): Promise<DiscoveredReviewLink | null> => {
      const htmlText = await fetchWithTimeout<string>(input.fetchImpl, c.url, { headers: pttHeaders }, 5500, "text");
      if (!htmlText) return null;
      const mainM = htmlText.match(
        /<div id="main-content"[^>]*>([\s\S]*?)(?:<span class="f2">※ 發信站:|<div id="article-polling")/,
      );
      const plainBody = decodeHtmlEntities(
        (mainM ? mainM[1]! : "")
          .replace(/<div class="article-metaline[^"]*">[\s\S]*?<\/div>/g, "")
          .replace(/<[^>]+>/g, "\n"),
      );
      if (isShillText(plainBody.slice(0, 1500))) return null;

      let pushCount = 0;
      let booCount = 0;
      let arrowCount = 0;
      for (const pm of htmlText.matchAll(/<span class="[^"]*push-tag">([^<]+)<\/span>/g)) {
        const tag = pm[1]!.trim();
        if (tag === "推") pushCount += 1;
        else if (tag === "噓") booCount += 1;
        else arrowCount += 1;
      }

      const opinionLines = plainBody
        .split("\n")
        .map((line) => line.trim())
        .filter((line) => line.length >= 10 && !PTT_SKIP_PREFIXES.some((p) => line.startsWith(p)));
      const caveats = extractCaveatsFromText(plainBody);
      if (booCount >= 3) caveats.unshift(`PTT 討論含 ${booCount} 則負評／噓文，建議參考實訪留言`);

      const safeAuthor = c.author.toLowerCase().replace(/[^a-z0-9_]/g, "").slice(0, 40) || "food";
      return buildDiscoveredReviewLink({
        savvyPlaceId: input.savvyPlaceId,
        canonicalUrl: c.url,
        platform: "blog",
        creatorId: `ptt_${safeAuthor}`,
        creatorDisplayName: `PTT ${c.author} (Food板食記)`,
        likes: Math.max(pushCount, 3),
        replies: pushCount + booCount + arrowCount,
        engagementScore: 25 + pushCount * 4,
        evidenceQuote: opinionLines.slice(0, 4).join(" "),
        quoteFallback: `${c.title}（PTT Food 網友實訪食記）`,
        caveatNotes: caveats,
        sourceTitle: c.title,
        publishedAtMs: c.ts * 1000,
        freshnessWeight: 0.95,
      });
    }),
  );

  return results.filter((v): v is DiscoveredReviewLink => v !== null);
}

/** 2. YouTube Live Search (strictly 2025-2026 food review videos, zero API key). */
export async function fetchYoutubeRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const baseName = stripBranchSuffix(input.placeName) || input.placeName;
  if (baseName.trim().length < 2) return [];
  const query = [baseName, CITY_ZH_LABELS[input.city.toLowerCase()] ?? "", "美食"].filter(Boolean).join(" ");
  const htmlText = await fetchWithTimeout<string>(
    input.fetchImpl,
    `https://www.youtube.com/results?search_query=${encodeURIComponent(query)}&sp=EgIIBQ%253D%253D`,
    {
      headers: {
        "User-Agent":
          "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
        "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.5",
      },
    },
    6500,
    "text",
  );
  if (!htmlText) return [];

  const matchesPlace = createPlaceTextMatcher(input.placeName);
  const out: DiscoveredReviewLink[] = [];
  const seen = new Set<string>();
  const nowMs = Date.now();
  let cursor = 0;

  while (cursor < htmlText.length) {
    const start = htmlText.indexOf(YT_RENDERER_MARKER, cursor);
    if (start === -1) break;
    const idStart = start + YT_RENDERER_MARKER.length;
    const videoId = htmlText.slice(idStart, idStart + 11);
    const nextStart = htmlText.indexOf(YT_RENDERER_MARKER, idStart + 11);
    const chunkEnd = Math.min(nextStart === -1 ? htmlText.length : nextStart, idStart + 3500);
    cursor = idStart + 11;

    if (!/^[A-Za-z0-9_-]{11}$/.test(videoId) || htmlText[idStart + 11] !== '"' || seen.has(videoId)) {
      continue;
    }

    // Slice strictly within this videoRenderer so livestreams never bleed into the next video.
    const chunk = htmlText.slice(idStart + 12, chunkEnd);
    const pubM = chunk.match(/"publishedTimeText":\{"simpleText":"([^"]+)"\}/);
    if (!pubM || !isRecentYoutubeDateText(pubM[1]!)) continue;

    const titleM = chunk.match(/"title":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"\}/);
    if (!titleM) continue;
    const channelM = chunk.match(/"ownerText":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"/);
    const viewsM = chunk.match(/"viewCountText":\{"simpleText":"([^"]+)"\}/);

    let title = titleM[1]!;
    let channel = channelM ? channelM[1]! : "YouTube 美食實測";
    try {
      title = JSON.parse(`"${title}"`);
      if (channelM) channel = JSON.parse(`"${channelM[1]}"`);
    } catch {
      /* keep raw */
    }
    if (isShillText(title) || !matchesPlace(title)) continue;

    const views = viewsM ? parseCompactNumber(viewsM[1]!) : null;
    if (views !== null && views < 1000) continue;

    const safeChan =
      channel.toLowerCase().replace(/[^a-z0-9_]/g, "").slice(0, 20) ||
      videoId.toLowerCase().slice(0, 8);
    const link = buildDiscoveredReviewLink({
      savvyPlaceId: input.savvyPlaceId,
      canonicalUrl: `https://www.youtube.com/watch?v=${videoId}`,
      platform: "youtube",
      creatorId: `yt_${safeChan}`,
      creatorDisplayName: channel,
      views,
      engagementScore: views ? Math.log10(Math.max(views, 10)) * 18 : 45,
      evidenceQuote: `${channel} 實測影片：《${title}》（${pubM[1]}）`,
      quoteFallback: title,
      caveatNotes: extractCaveatsFromText(title),
      sourceTitle: title,
      publishedAtMs: nowMs,
      freshnessWeight: 0.92,
    });
    if (!link) continue;

    seen.add(videoId);
    out.push(link);
    if (out.length >= 3) break;
  }

  return out;
}

/** 2b. Reddit Live Search (strictly 2025-2026, English & international travelers, zero API key). */
export async function fetchRedditRecentReviews(input: {
  savvyPlaceId: string;
  placeName: string;
  englishName?: string | null;
  city: string;
  fetchImpl: FetchLike;
}): Promise<DiscoveredReviewLink[]> {
  const enName = (input.englishName ?? "").trim();
  const searchTerm = enName.length >= 3 ? enName : stripBranchSuffix(input.placeName) || input.placeName;
  if (searchTerm.trim().length < 2) return [];

  const query = `"${searchTerm}" ${input.city.replace(/_/g, " ")}`.trim();
  const payload = await fetchWithTimeout<{ data?: { children?: Array<{ data?: Record<string, unknown> }> } }>(
    input.fetchImpl,
    `https://www.reddit.com/search.json?q=${encodeURIComponent(query)}&t=year&sort=relevance&limit=8`,
    {
      headers: {
        "User-Agent": "SavvyTravelMap/1.0 (+https://savvy.jeezlabs.io)",
        Accept: "application/json",
      },
    },
    6000,
    "json",
  );
  if (!payload) return [];

  const matchesPlace = createPlaceTextMatcher(input.placeName, enName.length >= 3 ? enName : null);
  const out: DiscoveredReviewLink[] = [];
  const seen = new Set<string>();

  for (const child of payload.data?.children ?? []) {
    const post = child?.data;
    if (!post || typeof post !== "object") continue;
    const createdUtc = Number(post.created_utc ?? 0);
    if (!isValidReviewUnixTs(createdUtc)) continue;
    const permalink = typeof post.permalink === "string" ? post.permalink : "";
    if (!/^\/r\/[A-Za-z0-9_]+\/comments\/[a-z0-9]{5,8}(?:\/|$)/.test(permalink)) continue;

    const title = typeof post.title === "string" ? post.title.trim() : "";
    const selftext = typeof post.selftext === "string" ? post.selftext.trim() : "";
    const subreddit = typeof post.subreddit === "string" ? post.subreddit : "travel";
    const author = typeof post.author === "string" ? post.author : "redditor";
    const ups = typeof post.ups === "number" ? post.ups : 0;
    const numComments = typeof post.num_comments === "number" ? post.num_comments : 0;

    if (author === "[deleted]" || author === "AutoModerator" || (ups < 5 && numComments < 3)) continue;
    const combined = `${title} ${selftext}`;
    if (isShillText(combined) || !matchesPlace(combined)) continue;

    const canonicalUrl = `https://www.reddit.com${permalink.replace(/\/+$/, "")}`;
    if (seen.has(canonicalUrl)) continue;

    const link = buildDiscoveredReviewLink({
      savvyPlaceId: input.savvyPlaceId,
      canonicalUrl,
      platform: "reddit",
      creatorId: `u_${sanitizeCreatorSlug(author, "redditor", 24)}`,
      creatorDisplayName: `r/${subreddit} · u/${author}`,
      likes: ups,
      replies: numComments,
      engagementScore: 25 + ups * 1.2 + numComments * 2,
      evidenceQuote: selftext.length >= 24 ? `${title} — ${selftext}` : `r/${subreddit}: ${title}`,
      quoteFallback: `r/${subreddit}: ${title}`,
      caveatNotes: extractCaveatsFromText(combined),
      sourceTitle: title,
      publishedAtMs: createdUtc * 1000,
      freshnessWeight: 0.94,
    });
    if (!link) continue;

    seen.add(canonicalUrl);
    out.push(link);
    if (out.length >= 3) break;
  }

  return out;
}

/** 3. Optional Serper Live Search for Threads / Instagram / Xiaohongshu (2025-2026 ONLY). */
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
  const siteClause =
    input.jurisdiction === "CN_MAINLAND"
      ? "(site:xiaohongshu.com/explore OR site:threads.com OR site:instagram.com/p OR site:instagram.com/reel)"
      : "(site:threads.com OR site:instagram.com/p OR site:instagram.com/reel)";
  const q = `${siteClause} "${baseName}" ${CITY_ZH_LABELS[input.city.toLowerCase()] ?? ""} after:2025-01-01`.trim();

  const data = await fetchWithTimeout<{ organic?: Array<Record<string, unknown>> }>(
    input.fetchImpl,
    "https://google.serper.dev/search",
    {
      method: "POST",
      headers: { "X-API-KEY": input.serperApiKey, "Content-Type": "application/json" },
      body: JSON.stringify({ q, hl: "zh-tw", num: 8 }),
    },
    7000,
    "json",
  );
  if (!data || !Array.isArray(data.organic)) return [];

  const matchesPlace = createPlaceTextMatcher(input.placeName);
  const out: DiscoveredReviewLink[] = [];
  const nowMs = Date.now();

  for (const item of data.organic) {
    const linkUrl = typeof item.link === "string" ? item.link.split("?")[0]! : "";
    const title = typeof item.title === "string" ? item.title : "";
    const snippet = typeof item.snippet === "string" ? item.snippet : "";
    const combined = `${title} ${snippet}`;
    if (!linkUrl || isShillText(combined) || !matchesPlace(combined)) continue;

    let platform: SocialLinkPlatform | null = null;
    let handle = "@community";
    const threadsM = linkUrl.match(/^https:\/\/(?:www\.)?threads\.(?:com|net)\/@([^/]+)\/post\/([A-Za-z0-9_-]{8,14})$/);
    if (threadsM) {
      platform = "threads";
      handle = `@${threadsM[1]}`;
    } else if (/^https:\/\/(?:www\.)?instagram\.com\/(?:[^/]+\/)?(?:p|reel|reels)\/([A-Za-z0-9_-]{8,14})\/?$/.test(linkUrl)) {
      platform = "instagram";
      const hm = title.match(/\(@([A-Za-z0-9._]+)\)/);
      handle = hm ? `@${hm[1]}` : "@ig_community";
    } else if (/^https:\/\/(?:www\.)?xiaohongshu\.com\/(?:explore|discovery\/item)\/[0-9a-f]{24}$/i.test(linkUrl)) {
      platform = "xiaohongshu";
      handle = "@xhs_community";
    }
    if (!platform) continue;

    const built = buildDiscoveredReviewLink({
      savvyPlaceId: input.savvyPlaceId,
      canonicalUrl: linkUrl,
      platform,
      creatorId: handle.slice(1),
      creatorHandle: handle,
      creatorDisplayName: title || handle,
      engagementScore: 50,
      evidenceQuote: snippet || title,
      quoteFallback: title || `${input.placeName} 社群分享`,
      caveatNotes: extractCaveatsFromText(combined),
      sourceTitle: title || null,
      publishedAtMs: nowMs,
      freshnessWeight: 0.94,
    });
    if (!built) continue;
    out.push(built);
    if (out.length >= 4) break;
  }
  return out;
}

export class BoundedRateLimiter {
  private readonly hits = new Map<string, number[]>();
  private readonly maxRequests: number;
  private readonly windowMs: number;
  private readonly maxKeys: number;

  constructor(maxRequests = 12, windowMs = 10 * 60 * 1000, maxKeys = 2000) {
    this.maxRequests = Number.isFinite(maxRequests) ? Math.max(0, Math.floor(maxRequests)) : 0;
    this.windowMs = Number.isFinite(windowMs) ? Math.max(0, windowMs) : 0;
    this.maxKeys = Number.isFinite(maxKeys) ? Math.max(0, Math.floor(maxKeys)) : 0;
  }

  get size(): number {
    return this.hits.size;
  }

  allow(key: string, nowMs = Date.now()): boolean {
    if (this.maxRequests <= 0 || this.maxKeys <= 0 || !Number.isFinite(nowMs)) return false;
    const cutoff = nowMs - this.windowMs;
    const existing = this.hits.get(key);

    if (existing) {
      let expired = 0;
      while (expired < existing.length && existing[expired]! <= cutoff) expired += 1;
      if (expired > 0) existing.splice(0, expired);
      if (existing.length >= this.maxRequests) return false;
      if (existing.length === 0 || existing[existing.length - 1]! <= nowMs) {
        existing.push(nowMs);
      } else {
        let idx = existing.length;
        while (idx > 0 && existing[idx - 1]! > nowMs) idx -= 1;
        existing.splice(idx, 0, nowMs);
      }
      return true;
    }

    if (this.hits.size >= this.maxKeys) {
      const oldestKey = this.hits.keys().next().value;
      if (oldestKey !== undefined) this.hits.delete(oldestKey);
    }
    this.hits.set(key, [nowMs]);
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

export function scrubVendorMentions(raw: unknown, maxLen: number): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw
    .replace(GOOGLE_VENDOR_URL_RE, "")
    .replace(GOOGLE_VENDOR_TEXT_RE, "local maps")
    .replace(/\s+/g, " ")
    .trim();
  return safeSliceUtf16(cleaned, maxLen).trim();
}

export async function distillEnglishConsensusWithGemini(input: {
  place: CanonicalPlaceWithSocialLinks;
  links: Array<PlaceSocialLink | DiscoveredReviewLink>;
  geminiApiKey: string;
  fetchImpl: FetchLike;
}): Promise<EnglishDistillation | null> {
  if (!input.geminiApiKey.trim() || input.links.length === 0) return null;
  const quotes = input.links.slice(0, 5).map((l) => `[${l.platform}] ${l.evidence_quote}`).filter(Boolean);
  if (quotes.length === 0) return null;

  const model = process.env.SAVE_GEMINI_DISTILL_MODEL?.trim() || "gemini-3.5-flash-lite";
  const data = await fetchWithTimeout<{
    candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }>;
  }>(
    input.fetchImpl,
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(input.geminiApiKey)}`,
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
        contents: [
          {
            role: "user",
            parts: [
              {
                text: JSON.stringify({
                  name: input.place.canonical_name,
                  en_hint: input.place.localized_names?.en ?? null,
                  city: input.place.city,
                  district: input.place.district,
                  region: input.place.region_jurisdiction,
                  category: input.place.category,
                  reviews: quotes,
                }),
              },
            ],
          },
        ],
        generationConfig: { temperature: 0.2, responseMimeType: "application/json" },
      }),
    },
    9000,
    "json",
  );
  if (!data) return null;

  try {
    const rawText = (data.candidates?.[0]?.content?.parts ?? []).map((p) => p.text ?? "").join("").trim();
    if (!rawText) return null;
    const parsed = JSON.parse(rawText) as Record<string, unknown>;
    const summaryEn = scrubVendorMentions(parsed.summary_en, 220);
    if (!summaryEn) return null;
    const mustOrder: MustOrderItem[] = [];
    if (Array.isArray(parsed.must_order)) {
      const seenLocal = new Set<string>();
      for (const item of parsed.must_order) {
        if (!item || typeof item !== "object") continue;
        const rec = item as Record<string, unknown>;
        const en = scrubVendorMentions(rec.en, 60);
        const local = scrubVendorMentions(rec.local, 40);
        if (en && local && !seenLocal.has(local)) {
          seenLocal.add(local);
          mustOrder.push({ en, local });
        }
        if (mustOrder.length >= 4) break;
      }
    }
    return {
      en_name: scrubVendorMentions(parsed.en_name, 90) || null,
      summary_en: summaryEn,
      highlights_en: Array.isArray(parsed.highlights_en)
        ? parsed.highlights_en.map((h) => scrubVendorMentions(h, 130)).filter((h) => h.length >= 6).slice(0, 4)
        : [],
      caveats_en: Array.isArray(parsed.caveats_en)
        ? parsed.caveats_en.map((c) => scrubVendorMentions(c, 130)).filter((c) => c.length >= 6).slice(0, 4)
        : [],
      must_order: mustOrder,
    };
  } catch {
    return null;
  }
}

const BATCH_UPSERT_LINKS_SQL = `insert into place_social_links (
  link_id, savvy_place_id, canonical_url, platform, creator_id,
  creator_handle, creator_display_name, ownership, trust_tier, relation,
  anti_shill_flags, virality_signals, evidence_quote, extracted_facts,
  source_title, published_at, freshness_weight, attribution_required,
  media_rehosted, pack_version
)
select
  u.link_id, u.savvy_place_id, u.canonical_url, u.platform, u.creator_id,
  u.creator_handle, u.creator_display_name, u.ownership, u.trust_tier, u.relation,
  array(select jsonb_array_elements_text(u.anti_shill_flags_json)),
  u.virality_signals, u.evidence_quote, u.extracted_facts,
  u.source_title, u.published_at, u.freshness_weight, u.attribution_required,
  u.media_rehosted, u.pack_version
from unnest(
  $1::text[], $2::text[], $3::text[], $4::text[], $5::text[],
  $6::text[], $7::text[], $8::text[], $9::text[], $10::text[],
  $11::jsonb[], $12::jsonb[], $13::text[], $14::jsonb[],
  $15::text[], $16::timestamptz[], $17::double precision[], $18::boolean[],
  $19::boolean[], $20::text[]
) as u(
  link_id, savvy_place_id, canonical_url, platform, creator_id,
  creator_handle, creator_display_name, ownership, trust_tier, relation,
  anti_shill_flags_json, virality_signals, evidence_quote, extracted_facts,
  source_title, published_at, freshness_weight, attribution_required,
  media_rehosted, pack_version
)
on conflict (savvy_place_id, canonical_url) do update set
  evidence_quote = excluded.evidence_quote,
  virality_signals = excluded.virality_signals,
  extracted_facts = excluded.extracted_facts,
  freshness_weight = excluded.freshness_weight,
  pack_version = excluded.pack_version,
  updated_at = now()`;

export function createOnDemandReviewRefresher(options: {
  pool?: SimpleQueryable;
  getPlace: (savvyPlaceId: string) => Promise<CanonicalPlaceDetailResponse | undefined>;
  fetchImpl?: FetchLike;
  serperApiKey?: string;
  geminiApiKey?: string;
  cooldownMs?: number;
}) {
  const fetchImpl: FetchLike = options.fetchImpl ?? ((url, init) => fetch(url, init));
  const cooldownMs = options.cooldownMs ?? DEFAULT_COOLDOWN_MS;
  const inFlight = new Map<string, Promise<OnDemandRefreshResult | undefined>>();
  const rateLimiter = new BoundedRateLimiter();

  async function persistDiscoveredLinks(
    pool: SimpleQueryable,
    place: CanonicalPlaceWithSocialLinks,
    newLinks: DiscoveredReviewLink[],
  ): Promise<number> {
    const uniqueNewLinks = [...new Map(newLinks.map((l) => [l.canonical_url, l])).values()];
    let inserted = 0;

    if (uniqueNewLinks.length > 0) {
      const packVersion = place.pack_version?.trim() || "ondemand-2026";
      const cols: unknown[][] = Array.from({ length: 20 }, () => []);
      for (const l of uniqueNewLinks) {
        cols[0]!.push(l.link_id);
        cols[1]!.push(l.savvy_place_id);
        cols[2]!.push(l.canonical_url);
        cols[3]!.push(l.platform);
        cols[4]!.push(l.creator_id);
        cols[5]!.push(l.creator_handle);
        cols[6]!.push(l.creator_display_name);
        cols[7]!.push(l.ownership);
        cols[8]!.push(l.trust_tier);
        cols[9]!.push(l.relation);
        cols[10]!.push(JSON.stringify(l.anti_shill_flags));
        cols[11]!.push(JSON.stringify(l.virality_signals));
        cols[12]!.push(l.evidence_quote);
        cols[13]!.push(JSON.stringify(l.extracted_facts));
        cols[14]!.push(l.source_title);
        cols[15]!.push(l.published_at);
        cols[16]!.push(l.freshness_weight);
        cols[17]!.push(l.attribution_required);
        cols[18]!.push(l.media_rehosted);
        cols[19]!.push(packVersion);
      }
      const res = await pool.query(BATCH_UPSERT_LINKS_SQL, cols);
      inserted = res.rowCount ?? 0;
    }

    const existingUrls = new Set(place.social_links.map((l) => l.canonical_url));
    const mergedLinks: Array<PlaceSocialLink | DiscoveredReviewLink> = [
      ...place.social_links,
      ...uniqueNewLinks.filter((l) => !existingUrls.has(l.canonical_url)),
    ];
    const creators = new Set(mergedLinks.map((l) => l.creator_id));
    const breakdown: Record<string, number> = {};
    const caveats = new Set<string>(place.unbiased_consensus.caveats);
    const highlightsSet = new Set<string>(place.unbiased_consensus.highlights);
    for (const l of mergedLinks) {
      breakdown[l.platform] = (breakdown[l.platform] ?? 0) + 1;
      for (const c of l.extracted_facts?.caveat_notes ?? []) caveats.add(c);
    }
    for (const l of uniqueNewLinks) {
      if (highlightsSet.size < 4 && l.evidence_quote.length >= 16) highlightsSet.add(l.evidence_quote);
    }

    const geminiKey = (options.geminiApiKey ?? process.env.GEMINI_API_KEY ?? "").trim();
    const enDistilled =
      geminiKey && mergedLinks.length > 0 && (uniqueNewLinks.length > 0 || !place.unbiased_consensus.summary_en)
        ? await distillEnglishConsensusWithGemini({ place, links: mergedLinks, geminiApiKey: geminiKey, fetchImpl })
        : null;

    const updatedConsensus: UnbiasedConsensus = {
      ...place.unbiased_consensus,
      ...(enDistilled?.summary_en ? { summary_en: enDistilled.summary_en } : {}),
      ...(enDistilled?.highlights_en?.length ? { highlights_en: enDistilled.highlights_en } : {}),
      ...(enDistilled?.caveats_en?.length ? { caveats_en: enDistilled.caveats_en } : {}),
      ...(enDistilled?.must_order?.length ? { must_order: enDistilled.must_order } : {}),
      creator_count: creators.size,
      source_count: mergedLinks.length,
      platform_breakdown: breakdown,
      highlights: [...highlightsSet].slice(0, 4),
      caveats: [...caveats].slice(0, 4),
      freshness_updated_at: toIsoSeconds(Date.now()),
      freshness_score: Math.min(
        1,
        Math.max(0, place.unbiased_consensus.freshness_score ?? 0.5, uniqueNewLinks.length > 0 ? 0.92 : 0.5),
      ),
      summary:
        uniqueNewLinks.length > 0 && place.social_links.length === 0
          ? uniqueNewLinks[0]!.evidence_quote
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
    const updateParams = [
      place.savvy_place_id,
      JSON.stringify(updatedConsensus),
      JSON.stringify(updatedLocalizedNames),
    ];
    try {
      await pool.query(
        `update canonical_places set unbiased_consensus = $2::jsonb, localized_names = $3::jsonb, reviews_refreshed_at = now(), updated_at = now() where savvy_place_id = $1`,
        updateParams,
      );
    } catch {
      await pool.query(
        `update canonical_places set unbiased_consensus = $2::jsonb, localized_names = $3::jsonb, updated_at = now() where savvy_place_id = $1`,
        updateParams,
      );
    }
    return inserted;
  }

  return {
    allowIp(ip: string): boolean {
      return rateLimiter.allow(ip || "unknown");
    },

    async refreshPlaceReviews(savvyPlaceId: string): Promise<OnDemandRefreshResult | undefined> {
      const existingPromise = inFlight.get(savvyPlaceId);
      if (existingPromise) return await existingPromise;

      const work = (async (): Promise<OnDemandRefreshResult | undefined> => {
        const detail = await options.getPlace(savvyPlaceId);
        if (!detail) return undefined;
        const place = detail.place;

        if (options.pool && cooldownMs > 0) {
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

        const sourcesChecked = ["youtube_2025_2026", "reddit_2025_2026"];
        if (place.region_jurisdiction === "TW") sourcesChecked.push("ptt_food_2025_2026");
        const serperKey = (options.serperApiKey ?? process.env.SERPER_API_KEY ?? "").trim();
        if (serperKey) sourcesChecked.push("serper_threads_ig_xhs_2025_2026");

        const [ytLinks, redditLinks, serperLinks, pttLinks] = await Promise.all([
          fetchYoutubeRecentReviews({ savvyPlaceId, placeName: place.canonical_name, city: place.city, fetchImpl }),
          fetchRedditRecentReviews({
            savvyPlaceId,
            placeName: place.canonical_name,
            englishName: place.localized_names?.en ?? null,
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
            ? fetchPttRecentReviews({ savvyPlaceId, placeName: place.canonical_name, city: place.city, fetchImpl })
            : Promise.resolve([]),
        ]);

        const discovered = [
          ...new Map([...ytLinks, ...redditLinks, ...serperLinks, ...pttLinks].map((l) => [l.canonical_url, l])).values(),
        ];
        const addedLinks = options.pool ? await persistDiscoveredLinks(options.pool, place, discovered) : 0;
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
        if (inFlight.get(savvyPlaceId) === work) inFlight.delete(savvyPlaceId);
      }
    },
  };
}
