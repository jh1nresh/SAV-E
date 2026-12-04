import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  ASSISTANT_MAX_GROUNDING_PLACES,
  extractGroundingPlacesFromGeminiResponse,
  isInsideMainlandChinaAssistantCoords,
  resolveAssistantGeminiModels,
  resolveAssistantGroundingConfig,
} from "./assistantQuery.js";
import {
  normalizeAmapPhotoUrls,
  normalizeChinaPlaceResolveRequest,
  resolveChinaPlace,
} from "./chinaPlaceResolver.js";
import { AnalysisControlError } from "./analysisUsage.js";
import {
  CLIP_LIST_NEARBY_DUPLICATE_METERS,
  FREE_LIST_SAVE_LIMIT,
  clipListPlaceIdentities,
  clipListPlacesAreNearbyDuplicate,
  clipListSavedIdentity,
  mergeClipListPlace,
  planClipListSave,
  promoteGooglePlaceId,
  uniqueClipListItems,
} from "./clipListSave.js";
import { listDatabasePublicDiscoveryPosts, upsertEditorialDiscoveryBatch } from "./editorialDiscoveryStore.js";
import {
  normalizeGoogleMapsUrl,
  resolveMapsUrlsWithMapsTools,
} from "./mapsExperienceTools.js";
import {
  executePlacePhotoProxy,
  executePlacePhotoResolve,
  isInsideMainlandChinaCoords,
  normalizeMapSafePublicHttpsUrl,
  normalizeWikimediaThumbnailUrl,
} from "./placePhotoProxy.js";
import {
  PublicDiscoveryError,
  gcj02ToWgs84,
  servePublicDiscoveryIndex,
  validatePublicDiscoveryManifest,
  type PublicDiscoveryIndex,
} from "./publicDiscovery.js";
import {
  consolidatedSavedPlaceGroups,
  decideSavedPlaceInsert,
  freeSavedPlaceLimit,
  savedPlacesMatch,
  type SavedPlaceIdentity,
} from "./savedPlaceLimit.js";

function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state |= 0;
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function forwardWgs84ToGcj02(lat: number, lon: number): { latitude: number; longitude: number } {
  const a = 6_378_245.0;
  const ee = 0.00669342162296594323;
  const x = lon - 105.0;
  const y = lat - 35.0;
  let dLat = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * Math.sqrt(Math.abs(x));
  dLat += ((20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0) / 3.0;
  dLat += ((20.0 * Math.sin(y * Math.PI) + 40.0 * Math.sin((y / 3.0) * Math.PI)) * 2.0) / 3.0;
  dLat += ((160.0 * Math.sin((y / 12.0) * Math.PI) + 320.0 * Math.sin((y * Math.PI) / 30.0)) * 2.0) / 3.0;
  let dLon = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * Math.sqrt(Math.abs(x));
  dLon += ((20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0) / 3.0;
  dLon += ((20.0 * Math.sin(x * Math.PI) + 40.0 * Math.sin((x / 3.0) * Math.PI)) * 2.0) / 3.0;
  dLon += ((150.0 * Math.sin((x / 12.0) * Math.PI) + 300.0 * Math.sin((x / 30.0) * Math.PI)) * 2.0) / 3.0;
  const radLat = (lat / 180.0) * Math.PI;
  const sinLat = Math.sin(radLat);
  const magic = 1.0 - ee * sinLat * sinLat;
  const sqrtMagic = Math.sqrt(magic);
  return {
    latitude: lat + (dLat * 180.0) / (((a * (1.0 - ee)) / (magic * sqrtMagic)) * Math.PI),
    longitude: lon + (dLon * 180.0) / ((a / sqrtMagic) * Math.cos(radLat) * Math.PI),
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

// ============================================================================
// 1. Mainland China Coordinates & GCJ-02 <-> WGS-84 Datum Invariants
// ============================================================================

test("property: China coord classifiers reject NaN/Infinity and preserve Taiwan/HK/Macau/KR/JP exclusions across 250 trials", () => {
  const nonFinitePairs: Array<[number, number]> = [
    [Number.NaN, Number.NaN],
    [31.23, Number.NaN],
    [Number.NaN, 121.47],
    [Number.POSITIVE_INFINITY, 121.47],
    [31.23, Number.NEGATIVE_INFINITY],
    [-91, 121.47],
    [31.23, 181],
  ];
  for (const [lat, lon] of nonFinitePairs) {
    assert.equal(isInsideMainlandChinaCoords(lat, lon), false, `isInsideMainlandChinaCoords(${lat}, ${lon}) must be false`);
    assert.equal(
      isInsideMainlandChinaAssistantCoords(lat, lon),
      false,
      `isInsideMainlandChinaAssistantCoords(${lat}, ${lon}) must be false`,
    );
    const inv = gcj02ToWgs84(lat, lon);
    assert.ok(Object.is(inv.latitude, lat) && Object.is(inv.longitude, lon), "gcj02ToWgs84 must be identity on non-finite/outside coords");
  }

  const rng = mulberry32(202612041);
  // 250 random Mainland interior points: round-trip gcj02ToWgs84(wgs84ToGcj02(p)) within 1e-6 deg (< 0.12m).
  for (let i = 0; i < 250; i += 1) {
    const lat = 26.5 + rng() * 14.0; // 26.5 .. 40.5 (Guizhou/Hunan/Shanghai/Beijing interior)
    const lon = 100.0 + rng() * 21.5; // 100.0 .. 121.5
    assert.equal(isInsideMainlandChinaCoords(lat, lon), true);
    assert.equal(isInsideMainlandChinaAssistantCoords(lat, lon), true);
    const gcj = forwardWgs84ToGcj02(lat, lon);
    const back = gcj02ToWgs84(gcj.latitude, gcj.longitude);
    assert.ok(Math.abs(back.latitude - lat) < 1e-6, `lat round-trip drift too large at trial ${i}`);
    assert.ok(Math.abs(back.longitude - lon) < 1e-6, `lon round-trip drift too large at trial ${i}`);
  }

  // Non-Mainland East Asian exclusion regions must NEVER be classified as Mainland China in assistant routing.
  const excludedRegions = [
    { name: "Taiwan", minLat: 22.0, maxLat: 25.2, minLon: 120.0, maxLon: 122.0 },
    { name: "HK/Macau", minLat: 22.15, maxLat: 22.52, minLon: 113.52, maxLon: 114.4 },
    { name: "South Korea", minLat: 33.2, maxLat: 38.5, minLon: 126.0, maxLon: 129.5 },
    { name: "Western Japan", minLat: 31.0, maxLat: 35.5, minLon: 129.8, maxLon: 135.0 },
    { name: "Okinawa", minLat: 24.3, maxLat: 28.5, minLon: 124.0, maxLon: 130.0 },
  ];
  for (let i = 0; i < 250; i += 1) {
    const region = excludedRegions[i % excludedRegions.length]!;
    const lat = region.minLat + rng() * (region.maxLat - region.minLat);
    const lon = region.minLon + rng() * (region.maxLon - region.minLon);
    assert.equal(
      isInsideMainlandChinaAssistantCoords(lat, lon),
      false,
      `${region.name} (${lat.toFixed(4)}, ${lon.toFixed(4)}) must not be classified as Mainland China`,
    );
  }
});

// ============================================================================
// 2. chinaPlaceResolver Counterexamples (blank halves, redirects, OOM, SSRF, AnalysisControlError)
// ============================================================================

test("property: chinaPlaceResolver rejects blank/invalid coords, 3xx redirects, oversized chunked bodies, bad photo URLs, and propagates AnalysisControlError", async () => {
  const rng = mulberry32(202612042);

  // Blank coordinate halves must NEVER coerce to 0 (Equator / Prime Meridian).
  const badLocations = [
    "121.47,",
    ",31.23",
    ",",
    " , ",
    "0,0",
    "181,31.23",
    "121.47,91",
    "NaN,31.23",
    "121.47,Infinity",
    "121.47,31.23,10",
    "",
  ];
  const req = normalizeChinaPlaceResolveRequest({ query: "蘭心餐廳", provider: "china" });
  const badLocResult = await resolveChinaPlace(req, {
    usageAuthorized: true,
    domesticApiKey: "amap-key",
    fetcher: async () =>
      Response.json({
        status: "1",
        pois: badLocations.map((location, idx) => ({
          id: `B000BAD${idx}`,
          name: `BadLoc ${idx}`,
          address: "Shanghai",
          location,
        })),
      }),
  });
  assert.equal(badLocResult.matches.length, 0, "blank/invalid/Null-Island POI locations must all be dropped");

  // 3xx redirect MUST be rejected with redirect: "manual" and body cancelled.
  let redirectCancelled = false;
  let sawManualRedirect = false;
  const redirectResult = await resolveChinaPlace(req, {
    usageAuthorized: true,
    domesticApiKey: "amap-key",
    fetcher: async (_input, init) => {
      sawManualRedirect = init?.redirect === "manual";
      const stream = new ReadableStream({
        start(controller) {
          controller.enqueue(new TextEncoder().encode("redirect body"));
        },
        cancel() {
          redirectCancelled = true;
        },
      });
      return new Response(stream, { status: 302, headers: { location: "https://evil.example/?leak=1" } });
    },
  });
  assert.equal(sawManualRedirect, true, "chinaPlaceResolver must pass redirect: 'manual'");
  assert.equal(redirectCancelled, true, "chinaPlaceResolver must cancel 3xx redirect body");
  assert.equal(redirectResult.matches.length, 0);

  // Oversized chunked response (no content-length header) MUST stop reading and cancel the stream.
  let oversizeCancelled = false;
  let chunksPulled = 0;
  const oversizeResult = await resolveChinaPlace(req, {
    usageAuthorized: true,
    domesticApiKey: "amap-key",
    maxResponseBytes: 4096,
    fetcher: async () => {
      const stream = new ReadableStream({
        pull(controller) {
          chunksPulled += 1;
          controller.enqueue(new Uint8Array(2048).fill(65));
        },
        cancel() {
          oversizeCancelled = true;
        },
      });
      return new Response(stream, { status: 200, headers: { "content-type": "application/json" } });
    },
  });
  assert.equal(oversizeResult.matches.length, 0);
  assert.equal(oversizeCancelled, true, "oversized chunked stream must be cancelled");
  assert.ok(chunksPulled <= 4, `stream must stop early on overflow, pulled=${chunksPulled}`);

  // AnalysisControlError MUST propagate instead of returning [].
  await assert.rejects(
    () =>
      resolveChinaPlace(req, {
        usageAuthorized: true,
        domesticApiKey: "amap-key",
        fetcher: async () => {
          throw new AnalysisControlError(429, "quota_exceeded", "Daily limit");
        },
      }),
    (err: unknown) => err instanceof AnalysisControlError && err.code === "quota_exceeded",
  );

  // 250 adversarial trials for normalizeAmapPhotoUrls.
  const badPhotoUrls = [
    "javascript:alert(1)",
    "http://evil.example/store.is.autonavi.com/a.jpg",
    "https://user:pass@store.is.autonavi.com/a.jpg",
    "https://store.is.autonavi.com:8443/a.jpg",
    "https://169.254.169.254/latest/meta-data",
    "https://store.is.autonavi.com.evil.com/a.jpg",
    "ftp://aos-comment.amap.com/a.jpg",
  ];
  const goodPhotoUrls = [
    "http://store.is.autonavi.com/showpic/abc",
    "https://aos-comment.amap.com/p/1.jpg",
    "https://aos-cdn-image.amap.com/p/2.jpg",
    "https://img.amap.com/p/3.jpg",
  ];
  for (let trial = 0; trial < 250; trial += 1) {
    const raw = Array.from({ length: 12 }, (_, idx) => {
      if (rng() < 0.5) return { url: badPhotoUrls[(trial + idx) % badPhotoUrls.length] };
      return { url: `${goodPhotoUrls[(trial + idx) % goodPhotoUrls.length]}?id=${trial}_${idx}` };
    });
    const out = normalizeAmapPhotoUrls(raw);
    assert.ok(out.length <= 6);
    assert.equal(new Set(out).size, out.length, "AMap photo URLs must be deduplicated");
    for (const href of out) {
      const parsed = new URL(href);
      assert.equal(parsed.protocol, "https:");
      assert.equal(parsed.username, "");
      assert.equal(parsed.password, "");
      assert.equal(parsed.port, "");
      assert.ok(parsed.hostname.endsWith(".autonavi.com") || parsed.hostname.endsWith(".amap.com"));
    }
  }
});

// ============================================================================
// 3. clipListSave: 200-Trial Brute-Force Oracle Parity + Null-Island Counterexample
// ============================================================================

function bruteForceUniqueClipListItems(items: unknown[]): Record<string, unknown>[] {
  let unique: Record<string, unknown>[] = [];
  for (const raw of items) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
    const obj = raw as Record<string, unknown>;
    const keys = new Set(clipListPlaceIdentities(obj));
    if (keys.size === 0) continue;
    const matched: number[] = [];
    for (let i = 0; i < unique.length; i += 1) {
      const existing = unique[i]!;
      const keyHit = clipListPlaceIdentities(existing).some((k) => keys.has(k));
      if (keyHit || clipListPlacesAreNearbyDuplicate(existing, obj)) {
        matched.push(i);
      }
    }
    if (matched.length === 0) {
      unique.push(promoteGooglePlaceId({ ...obj }));
      continue;
    }
    const keep = matched[0]!;
    let merged = mergeClipListPlace(unique[keep]!, obj);
    for (const other of matched.slice(1)) {
      merged = mergeClipListPlace(merged, unique[other]!);
    }
    unique[keep] = merged;
    if (matched.length > 1) {
      const remove = new Set(matched.slice(1));
      unique = unique.filter((_, idx) => !remove.has(idx));
    }
  }
  return unique;
}

test("property: clipListSave Null-Island non-collision + 200-trial exact parity with O(N^2) oracle + 500-cap boundary", () => {
  // Counterexample lock: two same-name places with null or empty coords MUST NOT collide at Null Island (0, 0).
  const nullTaipei = { id: "id-tpe", name: "Starbucks", latitude: null, longitude: null };
  const nullTokyo = { id: "id-tyo", name: "Starbucks", latitude: "", longitude: "" };
  assert.equal(clipListPlacesAreNearbyDuplicate(nullTaipei, nullTokyo), false);
  assert.ok(!clipListPlaceIdentities(nullTaipei).some((k) => k.startsWith("n:")));
  assert.ok(!clipListPlaceIdentities(nullTokyo).some((k) => k.startsWith("n:")));
  assert.equal(uniqueClipListItems([nullTaipei, nullTokyo]).length, 2);
  const nullIdentity = clipListSavedIdentity(nullTaipei);
  assert.equal(nullIdentity.latitude, undefined, "null latitude must not become 0");
  assert.equal(nullIdentity.longitude, undefined, "null longitude must not become 0");

  // 500-cap exact boundary checks.
  assert.equal(FREE_LIST_SAVE_LIMIT, 500);
  const oneNovel = [{ id: "new-1", name: "Novel Spot", latitude: 25.033, longitude: 121.565 }];
  assert.equal(
    planClipListSave({ items: oneNovel, existingIdentities: [], savedPlaceCount: 499 }).newlySaved,
    1,
  );
  const atCap = planClipListSave({ items: oneNovel, existingIdentities: [], savedPlaceCount: 500 });
  assert.equal(atCap.newlySaved, 0);
  assert.equal(atCap.overCap, 1);
  assert.equal(
    planClipListSave({ items: oneNovel, existingIdentities: [], savedPlaceCount: undefined }).newlySaved,
    1,
    "Pro/unknown tier (undefined count) must remain unlimited",
  );

  // 200 randomized trials proving indexed O(N) uniqueClipListItems matches O(N^2) brute-force oracle identically.
  const rng = mulberry32(202612043);
  const names = ["Onibus Coffee", "Katsu Midori", "Din Tai Fung", "Simple Kaffa", "Fuhang Soy Milk", "Starbucks"];
  for (let trial = 0; trial < 200; trial += 1) {
    const count = 5 + Math.floor(rng() * 25);
    const idPool = Array.from({ length: 8 }, (_, i) => (i % 2 === 0 ? `ChIJ_pool_${i}` : `id-${i}`));
    const items = Array.from({ length: count }, (_, idx) => {
      const name = names[Math.floor(rng() * names.length)]!;
      const hasCoords = rng() < 0.75;
      const baseLat = 25.033 + (Math.floor(rng() * 3) * 0.0004); // ~44m spacing so some are <120m and some >120m
      const baseLng = 121.565 + (Math.floor(rng() * 3) * 0.0012);
      const item: Record<string, unknown> = {
        name,
        ...(rng() < 0.6 ? { id: rng() < 0.4 ? idPool[Math.floor(rng() * idPool.length)] : `u-${trial}-${idx}` } : {}),
        ...(rng() < 0.3 ? { provider_place_id: idPool[Math.floor(rng() * idPool.length)] } : {}),
        ...(rng() < 0.25 ? { google_place_id: idPool[Math.floor(rng() * idPool.length)] } : {}),
        latitude: hasCoords ? baseLat : (rng() < 0.5 ? null : undefined),
        longitude: hasCoords ? baseLng : (rng() < 0.5 ? "" : undefined),
      };
      return item;
    });

    const fastUnique = uniqueClipListItems(items);
    const oracleUnique = bruteForceUniqueClipListItems(items);
    assert.deepEqual(fastUnique, oracleUnique, `uniqueClipListItems diverged from O(N^2) oracle on trial ${trial}`);

    // Verify planClipListSave invariants: newlySaved + alreadySaved + overCap === countable inputs.
    const existingPlaces = items.slice(0, Math.floor(count / 3));
    const existingIdentities = existingPlaces.flatMap((row) => clipListPlaceIdentities(row));
    const plan = planClipListSave({
      items,
      existingIdentities,
      existingPlaces,
      savedPlaceCount: 495,
    });
    const countable = items.filter((row) => clipListPlaceIdentities(row).length > 0).length;
    assert.equal(plan.newlySaved + plan.alreadySaved + plan.overCap, countable);
    assert.ok(plan.newlySaved <= 5);
    assert.ok(CLIP_LIST_NEARBY_DUPLICATE_METERS === 120);
  }
});

// ============================================================================
// 4. publicDiscovery & editorialDiscoveryStore 200-Trial Property Suite
// ============================================================================

test("property: publicDiscovery pagination, antimeridian bbox, GCJ02 projection, and empty 200 DB discovery hold across 200 trials", async () => {
  const rng = mulberry32(202612044);
  const now = new Date("2026-12-04T12:00:00.000Z");

  // 42P01 and empty DB rows must return 200-shape empty response (never 503), and reject non-null cursor with 400.
  const emptyUrl = new URL("https://api.example/v0/discovery/posts?bbox=121.4,24.9,121.7,25.2&limit=20");
  const missingTableRes = await listDatabasePublicDiscoveryPosts(
    {
      query: async () => {
        const err = new Error("relation does not exist") as Error & { code: string };
        err.code = "42P01";
        throw err;
      },
    },
    emptyUrl,
    { now },
  );
  assert.deepEqual(missingTableRes.posts, []);
  assert.equal(missingTableRes.nextCursor, null);
  await assert.rejects(
    () =>
      listDatabasePublicDiscoveryPosts(
        { query: async () => ({ rows: [] }) },
        new URL(`https://api.example/v0/discovery/posts?bbox=121.4,24.9,121.7,25.2&cursor=${"a".repeat(43)}`),
        { now },
      ),
    (err: unknown) => err instanceof PublicDiscoveryError && err.statusCode === 400,
  );

  // Build an index containing Mainland GCJ02, Taipei WGS84, and Antimeridian (+/-179) posts.
  const rawPosts = [
    ...Array.from({ length: 40 }, (_, i) => ({
      id: `threads:post_${i}`,
      platform: "threads" as const,
      sourceURL: `https://www.threads.com/@savvy/post/post_${i}`,
      authorName: "Savvy",
      authorHandle: "@savvy",
      title: `Post ${i}`,
      publishedAt: "2026-12-04T08:00:00.000Z",
      verifiedAt: `2026-12-04T10:${String(i % 60).padStart(2, "0")}:00.000Z`,
      visibility: "public" as const,
      locationEvidence: "reviewed_match" as const,
      cover: null,
      place:
        i < 15
          ? {
              provider: "amap" as const,
              providerPlaceID: `B000SH${i}`,
              name: `Shanghai ${i}`,
              address: `Shanghai Rd ${i}`,
              latitude: 31.23 + i * 0.002,
              longitude: 121.47 + i * 0.002,
              coordinateSystem: "GCJ02" as const,
              category: "food",
            }
          : i < 30
            ? {
                provider: "google_places" as const,
                providerPlaceID: `ChIJ_tpe_${i}`,
                name: `Taipei ${i}`,
                address: `Taipei Rd ${i}`,
                latitude: 25.03 + (i - 15) * 0.002,
                longitude: 121.56 + (i - 15) * 0.002,
                coordinateSystem: "WGS84" as const,
                category: "cafe",
              }
            : {
                provider: "google_places" as const,
                providerPlaceID: `ChIJ_fiji_${i}`,
                name: `Dateline ${i}`,
                address: `Fiji ${i}`,
                latitude: -17.8 + (i - 30) * 0.05,
                longitude: i % 2 === 0 ? 179.2 : -179.2,
                coordinateSystem: "WGS84" as const,
                category: "attraction",
              },
    })),
  ];

  const manifest: PublicDiscoveryIndex = validatePublicDiscoveryManifest(
    {
      schemaVersion: 1,
      generatedAt: "2026-12-04T11:00:00.000Z",
      expiresAt: "2026-12-05T11:00:00.000Z",
      coverage: [
        { platform: "instagram", status: "not_connected" },
        { platform: "threads", status: "connected" },
        { platform: "xiaohongshu", status: "not_connected" },
      ],
      posts: rawPosts,
    },
    now,
  );

  // Antimeridian bbox must return all 10 dateline posts across +179.2 and -179.2 and 0 Taipei/Shanghai posts.
  const datelineRes = servePublicDiscoveryIndex(
    manifest,
    new URL("https://api.example/v0/discovery/posts?bbox=178.0,-20.0,-178.0,-16.0&limit=50"),
    now,
    { googleVenues: true, multiVenue: true },
  );
  assert.equal(datelineRes.posts.length, 10);
  assert.ok(datelineRes.posts.every((p) => Math.abs(p.place.longitude) > 178));

  // 200 randomized pagination & revision-invariance trials across varied bboxes & page sizes.
  const bboxes = [
    "120.0,24.0,123.0,33.0",
    "178.0,-20.0,-178.0,-16.0",
    "-180.0,-90.0,180.0,90.0",
    "121.0,31.0,122.0,32.0",
  ];
  for (let trial = 0; trial < 200; trial += 1) {
    const bbox = bboxes[trial % bboxes.length]!;
    const limit = 1 + Math.floor(rng() * 12);
    const googleVenues = rng() < 0.7;
    const multiVenue = rng() < 0.5;
    const seenIds: string[] = [];
    let cursor: string | null = null;
    let firstRevision: string | undefined;
    let safety = 0;
    do {
      const qs = `bbox=${bbox}&limit=${limit}${cursor ? `&cursor=${cursor}` : ""}`;
      const page = servePublicDiscoveryIndex(
        manifest,
        new URL(`https://api.example/v0/discovery/posts?${qs}`),
        now,
        { googleVenues, multiVenue },
      );
      if (firstRevision === undefined) firstRevision = page.indexRevision;
      else assert.equal(page.indexRevision, firstRevision, "indexRevision must remain invariant across pages");
      assert.ok(page.posts.length <= limit);
      for (const p of page.posts) seenIds.push(`${p.id}:${p.place.providerPlaceID}`);
      cursor = page.nextCursor;
      safety += 1;
      assert.ok(safety <= 60, "pagination loop must terminate");
    } while (cursor !== null);
    assert.equal(new Set(seenIds).size, seenIds.length, "paginated cursor walk must never duplicate rows");
  }
});

// ============================================================================
// 5. placePhotoProxy: Surrogate-Safe Clamping, Redirect Key Stripping, Body Cancel, Deadline Budget
// ============================================================================

test("property: placePhotoProxy enforces surrogate-safe queries, case-insensitive key stripping, redirect cancellation, and bounded AMap deadline", async () => {
  const rng = mulberry32(202612045);

  // 200 trials with astral emoji/CJK strings at boundary index 79..80: AMap keywords must never contain lone surrogates.
  for (let trial = 0; trial < 200; trial += 1) {
    const padLen = 70 + (trial % 12);
    const emoji = trial % 2 === 0 ? "🍜" : "🍣";
    const name = "A".repeat(padLen) + emoji.repeat(8);
    let capturedKeyword = "";
    await executePlacePhotoResolve(
      { name, address: "上海市黃浦區進賢路130號", latitude: 31.22, longitude: 121.46, locationProvider: "amap" },
      {
        publicOrigin: "https://api.example",
        env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
        fetchImpl: async (input) => {
          const url = new URL(String(input));
          capturedKeyword = url.searchParams.get("keywords") ?? "";
          return Response.json({ status: "1", pois: [] });
        },
      },
    );
    assert.ok(capturedKeyword.length > 0);
    assert.equal(hasLoneSurrogate(capturedKeyword), false, `lone surrogate leaked on trial ${trial}`);
  }

  // Proxy redirect: strips case-insensitive KEY query param on CDN hop AND cancels redirect body.
  let redirectBodyCancelled = false;
  let cdnUrl = "";
  let cdnHadHeader = false;
  const proxyRes = await executePlacePhotoProxy(
    new URL("https://api.example/v0/places/photo?ref=legacy%3AAbcDef123456&maxWidth=640"),
    {
      env: { GOOGLE_PLACES_API_KEY: "SECRET_GOOGLE_KEY" },
      fetchImpl: async (input, init) => {
        const url = String(input);
        if (url.includes("maps.googleapis.com")) {
          const stream = new ReadableStream({
            start(controller) {
              controller.enqueue(new TextEncoder().encode("redirect"));
            },
            cancel() {
              redirectBodyCancelled = true;
            },
          });
          return new Response(stream, {
            status: 302,
            headers: { location: "https://lh3.googleusercontent.com/p/photo123?KEY=SECRET_GOOGLE_KEY&w=640" },
          });
        }
        cdnUrl = url;
        cdnHadHeader = Boolean((init?.headers as Record<string, string> | undefined)?.["X-Goog-Api-Key"]);
        return new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xd9]), {
          status: 200,
          headers: { "content-type": "image/jpeg" },
        });
      },
    },
  );
  assert.equal(proxyRes.statusCode, 200);
  assert.equal(redirectBodyCancelled, true, "3xx redirect body must be cancelled");
  assert.equal(cdnHadHeader, false, "X-Goog-Api-Key must never be forwarded to CDN host");
  assert.ok(!cdnUrl.includes("SECRET_GOOGLE_KEY"), "case-insensitive KEY param must be stripped on CDN redirect");

  // Bounded AMap deadline: once budget drops below 500ms after first pass, second domestic pass is skipped.
  let amapCalls = 0;
  await executePlacePhotoResolve(
    { name: "蘭心餐廳", address: "進賢路130號", latitude: 31.22, longitude: 121.46, locationProvider: "amap" },
    {
      publicOrigin: "https://api.example",
      timeoutMs: 100,
      env: {
        AMAP_USAGE_AUTHORIZED: "true",
        AMAP_INTERNATIONAL_WEB_SERVICE_KEY: "intl-key",
        AMAP_WEB_SERVICE_KEY: "dom-key",
      },
      fetchImpl: async () => {
        amapCalls += 1;
        return Response.json({
          status: "1",
          pois: [{ id: "B1", name: "蘭心餐廳", address: "進賢路130號", location: "121.46,31.22", photos: [] }],
        });
      },
    },
  );
  assert.equal(amapCalls, 0, "AMap lookup must skip cleanly when total deadlineMs < 500ms");
  assert.ok(rng() >= 0);
});

// ============================================================================
// 6. mapsExperienceTools & assistantQuery 200-Trial Property Suite
// ============================================================================

test("property: mapsExperienceTools SSRF/stream-cancel + assistantQuery grounding invariants across 200 trials", async () => {
  const rng = mulberry32(202612046);

  // Oversized Maps Tools response cancels reader and returns null cleanly.
  let mapsToolsCancelled = false;
  const mtResult = await resolveMapsUrlsWithMapsTools(["https://maps.app.goo.gl/abc123"], {
    env: { GOOGLE_MAPS_TOOLS_API_KEY: "mt-key" },
    fetchImpl: async () => {
      const stream = new ReadableStream({
        pull(controller) {
          controller.enqueue(new Uint8Array(64 * 1024).fill(65));
        },
        cancel() {
          mapsToolsCancelled = true;
        },
      });
      return new Response(stream, { status: 200, headers: { "content-type": "application/json" } });
    },
  });
  assert.equal(mtResult, null);
  assert.equal(mapsToolsCancelled, true, "oversized Maps Tools stream must be cancelled");

  // 200 adversarial SSRF/URL inputs must all be rejected by normalizeGoogleMapsUrl.
  const badUrls = [
    "http://maps.app.goo.gl/abc",
    "https://user:pass@maps.app.goo.gl/abc",
    "https://maps.app.goo.gl:8443/abc",
    "https://maps.app.goo.gl/",
    "https://goo.gl/other/abc",
    "https://www.google.com/search?q=ramen",
    "https://[::1]/maps/place/foo",
    "https://169.254.169.254/maps",
    "https://maps.google.com.evil.com/maps",
    "https://maps.app.goo.gl/abc\r\nX-Injected: 1",
    "javascript:alert(1)",
  ];
  for (let i = 0; i < 200; i += 1) {
    assert.equal(normalizeGoogleMapsUrl(badUrls[i % badUrls.length]), null);
  }

  // assistantQuery: 200 trials verifying supportsGroundingSources gate, model candidate invariants, and <= 6 groundingPlaces.
  for (let trial = 0; trial < 200; trial += 1) {
    const optIn = rng() < 0.5;
    const cfg = resolveAssistantGroundingConfig({
      query: "What is open now?",
      locale: "en",
      city: "Taipei",
      supportsGroundingSources: optIn,
      places: [{ id: "tw-1", name: "Spot", city: "Taipei", latitude: 25.033, longitude: 121.565, status: "want_to_go" }],
    });
    assert.equal(cfg.enableGoogleMaps, optIn);

    const envModels = rng() < 0.5 ? "gemini-1.5-flash,models/gemini-3.5-flash" : "";
    const resolvedModels = resolveAssistantGeminiModels({ SAVE_GEMINI_PROXY_MODELS: envModels });
    assert.ok(resolvedModels.length >= 1 && resolvedModels.length <= 4);
    assert.ok(resolvedModels.includes("gemini-2.5-flash"), "gemini-2.5-flash fallback must always be included");
    assert.ok(resolvedModels.every((m) => !/^gemini-1\.5/i.test(m) && !m.startsWith("models/")));

    const groundingPlaces = extractGroundingPlacesFromGeminiResponse({
      candidates: [
        {
          groundingMetadata: {
            groundingChunks: Array.from({ length: 12 }, (_, idx) => ({
              maps: {
                title: `Place ${idx}`,
                uri: idx % 3 === 0 ? badUrls[idx % badUrls.length] : `https://maps.google.com/?cid=${trial}_${idx}`,
                placeId: `places/ChIJ_${trial}_${idx}`,
              },
            })),
          },
        },
      ],
    });
    assert.ok(groundingPlaces.length <= ASSISTANT_MAX_GROUNDING_PLACES);
    assert.ok(groundingPlaces.every((p) => p.uri.startsWith("https://")));
  }
});

// ============================================================================
// 7. savedPlaceLimit 200-Trial Consolidation & 500-Cap + server.ts Bearer 401 Invariant
// ============================================================================

test("property: savedPlaceLimit consolidation determinism & 500-cap + server.ts rejects malformed Bearer JWT with 401 (never 500)", async () => {
  const rng = mulberry32(202612047);
  assert.equal(freeSavedPlaceLimit, 500);

  for (let trial = 0; trial < 200; trial += 1) {
    const count = 4 + Math.floor(rng() * 25);
    const places: SavedPlaceIdentity[] = Array.from({ length: count }, (_, idx) => ({
      id: `p-${trial}-${idx}`,
      name: `Venue ${idx % 6}`,
      address: `Addr ${idx % 4}`,
      latitude: rng() < 0.7 ? 25.033 + (idx % 3) * 0.0005 : null,
      longitude: rng() < 0.7 ? 121.565 + (idx % 3) * 0.0005 : null,
      google_place_id: rng() < 0.35 ? `ChIJ_g_${idx % 5}` : null,
      created_at: new Date(1_700_000_000_000 + Math.floor(rng() * 10) * 1000),
    }));
    const groupsA = consolidatedSavedPlaceGroups(places);
    const groupsB = consolidatedSavedPlaceGroups([...places].reverse());
    assert.deepEqual(
      groupsA.map((g) => g.memberIDs),
      groupsB.map((g) => g.memberIDs),
      `consolidation must be invariant to input order on trial ${trial}`,
    );
    // Every member of a group must match its representative.
    const byId = new Map(places.map((p) => [String(p.id), p]));
    for (const group of groupsA) {
      for (const memberId of group.memberIDs) {
        const member = byId.get(memberId);
        assert.ok(member);
        assert.equal(savedPlacesMatch(group.representative, member), true);
      }
    }

    const currentCount = 495 + (trial % 12);
    const isNew = trial % 3 !== 0;
    const tier = trial % 5 === 0 ? "pro" : "free";
    const decision = decideSavedPlaceInsert({ tier, savedPlaceCount: currentCount, isNewPlace: isNew });
    if (!isNew || tier === "pro" || currentCount < 500) {
      assert.equal(decision, "allowed");
    } else {
      assert.equal(decision, "over_free_limit");
    }
  }

  // Server auth invariant (#335 counterexample): verifiedPrivySubject MUST wrap jwtVerify failures
  // into ApiError(401, "Invalid bearer token") so malformed/non-JWT bearer tokens return 401, never 500.
  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const fnStart = serverSource.indexOf("async function verifiedPrivySubject(");
  const fnEnd = serverSource.indexOf("function subjectFromPayload(", fnStart);
  assert.ok(fnStart > 0 && fnEnd > fnStart);
  const verifiedFn = serverSource.slice(fnStart, fnEnd);
  assert.match(verifiedFn, /try\s*\{[\s\S]*jwtVerify\(/);
  assert.match(verifiedFn, /throw new ApiError\(401,\s*"Invalid bearer token"\)/);
});

// ============================================================================
// 8. Verifier INV-04, INV-05, INV-14 Counterexample & Property Tests
// ============================================================================

test("property: INV-04 (Google Mainland GCJ-02/WGS-84 photo parity), INV-05 (cross-datum Mainland dedup), INV-14 (atomic editorial batch)", async () => {
  const rng = mulberry32(202612048);

  // INV-04: When Google Places returns a Mainland China candidate in GCJ-02 (exact Shanghai coords),
  // a request with coordinateSystem: "GCJ-02" OR "WGS84" must STILL match within 300m,
  // while a distant branch (>1.5km) must still be rejected.
  const shanghaiWgs = { lat: 31.237863, lng: 121.482205 };
  const shanghaiGcj = forwardWgs84ToGcj02(shanghaiWgs.lat, shanghaiWgs.lng);

  for (const [reqSystem, reqLat, reqLng] of [
    ["GCJ-02", shanghaiGcj.latitude, shanghaiGcj.longitude],
    ["WGS84", shanghaiWgs.lat, shanghaiWgs.lng],
  ] as const) {
    const res = await executePlacePhotoResolve(
      {
        name: "大壺春（四川中路店）",
        latitude: reqLat,
        longitude: reqLng,
        coordinateSystem: reqSystem,
      },
      {
        publicOrigin: "https://api.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: async () =>
          Response.json({
            places: [
              {
                id: "ChIJ_shanghai_gcj02_google",
                location: { latitude: shanghaiGcj.latitude, longitude: shanghaiGcj.longitude },
                photos: [{ name: "places/ChIJ_shanghai_gcj02_google/photos/gcj02_match" }],
              },
            ],
          }),
      },
    );
    assert.equal(res.statusCode, 200, `INV-04: ${reqSystem} request must match Google Mainland GCJ-02 candidate`);
    if (res.statusCode === 200) {
      assert.match(res.body.url, /gcj02_match/);
    }
  }

  // Known-datum AMap regression (PRRT_kwDOTYZUp86_lHPT): an explicit WGS84 Shanghai request MUST reject
  // a known WGS84 international AMap candidate ~480m away (never treat a known WGS84 AMap match as GCJ-02).
  const amapShiftedReject = await executePlacePhotoResolve(
    {
      name: "大壺春",
      latitude: shanghaiWgs.lat,
      longitude: shanghaiWgs.lng,
      coordinateSystem: "WGS84",
      locationProvider: "amap",
    },
    {
      publicOrigin: "https://api.example",
      env: {
        AMAP_USAGE_AUTHORIZED: "true",
        AMAP_INTERNATIONAL_WEB_SERVICE_KEY: "intl-key",
      },
      fetchImpl: async () =>
        Response.json({
          status: "1",
          pois: [
            {
              id: "B00155SHIFTED",
              name: "大壺春（另一家分店）",
              address: "上海市",
              location: `${shanghaiGcj.longitude},${shanghaiGcj.latitude}`,
              photos: [{ url: "https://store.is.autonavi.com/showpic/shifted_wrong_branch" }],
            },
          ],
        }),
    },
  );
  assert.equal(
    amapShiftedReject.statusCode,
    404,
    "explicit WGS84 request must reject a known WGS84 international AMap branch ~480m away",
  );

  // INV-05: Cross-datum Mainland China consolidation across 200 random Mainland venues:
  // WGS84 and GCJ-02 representations of the exact same venue MUST consolidate into 1 canonical place,
  // while two distinct venues with identical raw numbers (~480m apart across datums) MUST stay separate.
  for (let trial = 0; trial < 200; trial += 1) {
    const lat = 27.0 + rng() * 13.0;
    const lon = 103.0 + rng() * 18.0;
    const gcj = forwardWgs84ToGcj02(lat, lon);
    const wgsRow: SavedPlaceIdentity = {
      id: `wgs-${trial}`,
      name: `蘭心餐廳 ${trial}`,
      latitude: lat,
      longitude: lon,
      coordinate_system: "WGS84",
      created_at: "2026-01-01T00:00:00Z",
    };
    const gcjRow: SavedPlaceIdentity = {
      id: `gcj-${trial}`,
      name: `蘭心餐廳 ${trial}`,
      latitude: gcj.latitude,
      longitude: gcj.longitude,
      coordinate_system: trial % 2 === 0 ? "GCJ-02" : "GCJ02",
      created_at: "2026-01-02T00:00:00Z",
    };
    assert.equal(savedPlacesMatch(wgsRow, gcjRow), true, `INV-05: same Mainland venue across WGS84/GCJ-02 must match on trial ${trial}`);
    assert.equal(consolidatedSavedPlaceGroups([wgsRow, gcjRow]).length, 1);

    // Same raw numbers in different datums inside Mainland China are ~480m apart -> must NOT merge.
    const rawMismatchGcj: SavedPlaceIdentity = {
      ...gcjRow,
      id: `raw-mismatch-${trial}`,
      latitude: lat,
      longitude: lon,
    };
    assert.equal(savedPlacesMatch(wgsRow, rawMismatchGcj), false, "raw same numbers across WGS84/GCJ-02 in Mainland (~480m apart) must not match");
  }

  // INV-14: upsertEditorialDiscoveryBatch executes atomically inside BEGIN ... COMMIT on pool.connect(),
  // and issues ROLLBACK + releases client on mid-batch failure.
  const executedSql: string[] = [];
  let released = false;
  const mockPool = {
    query: async () => {
      throw new Error("pool.query must not be called directly when pool.connect is available");
    },
    connect: async () => ({
      query: async (sql: string) => {
        const trimmed = sql.trim().toLowerCase();
        executedSql.push(trimmed.split(/\s+/)[0] ?? trimmed);
        if (trimmed.startsWith("insert into canonical_places")) {
          return { rows: [{ id: "11111111-1111-4111-8111-111111111111" }] };
        }
        return { rows: [] };
      },
      release: () => {
        released = true;
      },
    }),
  };
  const batchRes = await upsertEditorialDiscoveryBatch(mockPool, {
    places: [
      {
        provider: "amap",
        providerPlaceID: "B00155TX1",
        name: "大壺春",
        address: "上海市黃浦區四川中路136號",
        city: "上海",
        category: "food",
        latitude: 31.2359,
        longitude: 121.4867,
        coordinateSystem: "GCJ02",
      },
    ],
    links: [
      {
        placeProvider: "amap",
        placeProviderID: "B00155TX1",
        platform: "threads",
        externalPostID: "PostTx1",
        sourceURL: "https://www.threads.com/@savvysave_/post/PostTx1",
        title: "上海生煎",
      },
    ],
  });
  assert.equal(batchRes.placesUpserted, 1);
  assert.equal(batchRes.linksUpserted, 1);
  assert.equal(released, true);
  assert.equal(executedSql[0], "begin");
  assert.equal(executedSql.at(-1), "commit");

  // Mid-batch failure must ROLLBACK and release client.
  const failSql: string[] = [];
  let failReleased = false;
  await assert.rejects(
    () =>
      upsertEditorialDiscoveryBatch(
        {
          query: async () => ({ rows: [] }),
          connect: async () => ({
            query: async (sql: string) => {
              const first = sql.trim().toLowerCase().split(/\s+/)[0] ?? "";
              failSql.push(first);
              if (sql.includes("insert into place_social_links")) {
                throw new Error("simulated link failure");
              }
              if (sql.includes("insert into canonical_places")) {
                return { rows: [{ id: "11111111-1111-4111-8111-111111111111" }] };
              }
              return { rows: [] };
            },
            release: () => {
              failReleased = true;
            },
          }),
        },
        {
          places: [
            {
              provider: "amap",
              providerPlaceID: "B00155TX2",
              name: "大壺春",
              address: "上海市",
              city: "上海",
              category: "food",
              latitude: 31.2359,
              longitude: 121.4867,
              coordinateSystem: "GCJ02",
            },
          ],
          links: [
            {
              placeProvider: "amap",
              placeProviderID: "B00155TX2",
              platform: "threads",
              externalPostID: "PostTx2",
              sourceURL: "https://www.threads.com/@savvysave_/post/PostTx2",
              title: "上海生煎",
            },
          ],
        },
      ),
    /simulated link failure/,
  );
  assert.equal(failReleased, true);
  assert.equal(failSql[0], "begin");
  assert.equal(failSql.at(-1), "rollback");
});

// ============================================================================
// 9. Map-Safe Pin Photo G6 & SSRF Property Invariant (200+ Seeded Trials)
// ============================================================================

test("property: mapSafeOnly URL validators and resolver NEVER emit Google/proxy/SSRF/private URLs across 200+ adversarial trials", async () => {
  const rng = mulberry32(202612049);
  const forbiddenUrls = [
    "https://lh3.googleusercontent.com/p/photo.jpg",
    "https://lh3.googleusercontent.com./p/photo.jpg",
    "https://places.googleapis.com/v1/places/ChIJ123/photos/p1/media",
    "https://maps.googleapis.com/maps/api/place/photo?photo_reference=abc",
    "https://maps.googleapis.com./maps/api/place/photo?photo_reference=abc",
    "https://maps.google.com/?cid=123",
    "https://maps.google.com./?cid=123",
    "https://maps.app.goo.gl/short1",
    "https://g.co/kgs/12345",
    "https://g.co./kgs/12345",
    "https://encrypted-tbn0.gstatic.com/images?q=tbn:123",
    "https://geo0.ggpht.com/cbk?panoid=123",
    "https://api.savvy.example/v0/places/photo?ref=places/a/photos/b",
    "https://api.savvy.example//v0/places/photo?ref=places/a/photos/b",
    "https://api.savvy.example//v0//places//photo?ref=places/a/photos/b",
    "https://api.savvy.example/%76%30/places/photo?ref=places/a/photos/b",
    "https://api.savvy.example/v0%2Fplaces%2Fphoto?ref=places/a/photos/b",
    "http://cdn.example/insecure.jpg",
    "https://user:pass@cdn.example/a.jpg",
    "https://cdn.example:8443/a.jpg",
    "https://127.0.0.1/a.jpg",
    "https://127.0.0.1./a.jpg",
    "https://169.254.169.254/latest/meta-data",
    "https://169.254.169.254./latest/meta-data",
    "https://10.0.0.5/internal.jpg",
    "https://[::1]/a.jpg",
    "https://[::ffff:127.0.0.1]/a.jpg",
    "https://localhost/a.jpg",
    "https://localhost./a.jpg",
    "https://printer.local/a.jpg",
    "https://printer.local./a.jpg",
    "https://metadata.internal/a.jpg",
    "https://metadata.internal./a.jpg",
    "https://intranet/a.jpg",
    "https://cdn.example/a.jpg\r\nX-Injected: 1",
    "javascript:alert(1)",
  ];
  for (let i = 0; i < 200; i += 1) {
    const candidate = forbiddenUrls[i % forbiddenUrls.length]!;
    assert.equal(
      normalizeMapSafePublicHttpsUrl(candidate, "https://api.savvy.example"),
      null,
      `normalizeMapSafePublicHttpsUrl must reject ${candidate}`,
    );
    assert.equal(
      normalizeWikimediaThumbnailUrl(candidate),
      null,
      `normalizeWikimediaThumbnailUrl must reject ${candidate}`,
    );
  }

  // Non-upload.wikimedia.org or generic SVG/flag Wikimedia URLs must always be rejected.
  const badWikiUrls = [
    "https://en.wikipedia.org/wiki/File:Taipei_101.jpg",
    "https://upload.wikimedia.org/wikipedia/commons/a/ab/Flag_of_Taiwan.svg",
    "https://upload.wikimedia.org/wikipedia/commons/a/ab/Map_locator.png",
    "https://upload.wikimedia.org/wikipedia/commons/a/ab/Logo.svg",
    "https://evil.example/upload.wikimedia.org/a.jpg",
  ];
  for (const bad of badWikiUrls) {
    assert.equal(normalizeWikimediaThumbnailUrl(bad), null, `bad Wikimedia URL must be rejected: ${bad}`);
  }

  // Randomized 50-trial resolver sweep confirming mapSafeOnly=true NEVER returns requiresGoogleAttribution=true
  // or any Google/proxy URL, even when GOOGLE_PLACES_API_KEY is configured and upstream returns adversarial og:image/wiki URLs.
  for (let trial = 0; trial < 50; trial += 1) {
    const injectBad = rng() < 0.5;
    const ogImg = injectBad
      ? forbiddenUrls[trial % forbiddenUrls.length]!
      : `https://blog.example/photos/spot_${trial}.jpg`;
    const res = await executePlacePhotoResolve(
      {
        name: `Taipei Spot ${trial}`,
        latitude: 25.03 + (trial % 5) * 0.002,
        longitude: 121.56 + (trial % 5) * 0.002,
        mapSafeOnly: true,
        sourceUrl: `https://blog.example/post/${trial}`,
      },
      {
        publicOrigin: "https://api.savvy.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: async (input) => {
          const url = String(input);
          assert.ok(!url.includes("googleapis.com"), "mapSafeOnly must never hit Google Places");
          if (url.includes("blog.example")) {
            return new Response(`<meta property="og:image" content="${ogImg}">`, {
              status: 200,
              headers: { "content-type": "text/html" },
            });
          }
          return Response.json({
            query: {
              pages: {
                "1": {
                  title: `Taipei Spot ${trial}`,
                  thumbnail: {
                    source: injectBad
                      ? badWikiUrls[trial % badWikiUrls.length]
                      : `https://upload.wikimedia.org/wikipedia/commons/thumb/spot_${trial}.jpg`,
                  },
                },
              },
            },
          });
        },
      },
    );
    if (res.statusCode === 200) {
      assert.equal(res.body.requiresGoogleAttribution, false);
      assert.notEqual(res.body.provider, "google_places");
      for (const u of res.body.photoUrls) {
        assert.ok(normalizeMapSafePublicHttpsUrl(u, "https://api.savvy.example") !== null);
      }
    } else {
      assert.equal(res.statusCode, 404);
    }
  }
});
