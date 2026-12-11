import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, mkdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import pg from "pg";
import {
  EDITORIAL_SOCIAL_PLATFORMS,
  listDatabasePublicDiscoveryPosts,
  upsertEditorialDiscoveryBatch,
  validateCanonicalPlaceUpsert,
  type CanonicalPlaceUpsert,
  type PlaceSocialLinkUpsert,
} from "./editorialDiscoveryStore.js";
import {
  gcj02ToWgs84,
  PublicDiscoveryError,
  servePublicDiscoveryIndex,
  validatePublicDiscoveryManifest,
  validatePublicDiscoveryPlace,
} from "./publicDiscovery.js";
import { evaluatePublicDiscoveryRequest } from "./publicDiscoveryEndpoint.js";

test("validatePublicDiscoveryPlace accepts amap GCJ02/GCJ-02 and rejects GCJ02 on non-amap providers", () => {
  const amapPlace = validatePublicDiscoveryPlace({
    provider: "amap",
    providerPlaceID: "B00155LY3Z",
    name: "大壺春（四川中路店）",
    address: "上海市黄浦区四川中路136号",
    latitude: 31.2359,
    longitude: 121.4867,
    coordinateSystem: "GCJ02",
    category: "food",
  });
  assert.equal(amapPlace.coordinateSystem, "GCJ02");
  assert.equal(amapPlace.provider, "amap");

  const normalizedDash = validatePublicDiscoveryPlace({
    provider: "amap",
    providerPlaceID: "B00155LY3Z",
    name: "大壺春（四川中路店）",
    address: "上海市黄浦区四川中路136号",
    latitude: 31.2359,
    longitude: 121.4867,
    coordinateSystem: "GCJ-02",
    category: "food",
  });
  assert.equal(normalizedDash.coordinateSystem, "GCJ02");

  for (const provider of ["google_places", "apple_maps", "taipei_catalog"] as const) {
    assert.throws(() =>
      validatePublicDiscoveryPlace({
        provider,
        providerPlaceID: "ChIJ_test_123",
        name: "Invalid GCJ02",
        address: "Taipei",
        latitude: 25.03,
        longitude: 121.54,
        coordinateSystem: "GCJ02",
        category: "food",
      }),
    );
  }
});

test("property: gcj02ToWgs84 shifts Mainland China coordinates and preserves Taiwan/global coordinates verbatim", () => {
  // Shanghai Huangpu (inside Mainland China) -> shifted by ~200-600m
  const shanghaiGcj = { lat: 31.2359, lng: 121.4867 };
  const shanghaiWgs = gcj02ToWgs84(shanghaiGcj.lat, shanghaiGcj.lng);
  const deltaLat = Math.abs(shanghaiWgs.latitude - shanghaiGcj.lat);
  const deltaLng = Math.abs(shanghaiWgs.longitude - shanghaiGcj.lng);
  assert.ok(deltaLat > 0.0005 && deltaLat < 0.01, `expected Shanghai lat offset, got ${deltaLat}`);
  assert.ok(deltaLng > 0.001 && deltaLng < 0.01, `expected Shanghai lng offset, got ${deltaLng}`);

  // Taipei, Hong Kong, Macau, Tokyo & SF (outside Mainland China GCJ-02 domain) -> exact passthrough
  for (const point of [
    { lat: 25.033964, lng: 121.564468 },
    { lat: 22.28, lng: 114.16 },
    { lat: 22.2, lng: 113.54 },
    { lat: 35.6762, lng: 139.6503 },
    { lat: 37.7749, lng: -122.4194 },
  ]) {
    const out = gcj02ToWgs84(point.lat, point.lng);
    assert.equal(out.latitude, point.lat);
    assert.equal(out.longitude, point.lng);
  }
});

test("listDatabasePublicDiscoveryPosts degrades safely when duplicate post.id has explicit_geotag", async () => {
  const now = new Date("2026-12-03T12:00:00.000Z");
  const mockDb = {
    async query() {
      return {
        rows: [
          {
            platform: "instagram",
            external_post_id: "DupGeo1",
            source_url: "https://www.instagram.com/p/DupGeo1/",
            author_name: "Author",
            author_handle: "author",
            title: "First geotagged venue",
            published_at: null,
            published_on: null,
            verified_at: now.toISOString(),
            location_evidence: "explicit_geotag",
            highlight_rank: 1,
            provider: "amap",
            provider_place_id: "B00155LY3Z",
            name: "大壺春",
            address: "上海市黄浦区四川中路136号",
            latitude: 31.2359,
            longitude: 121.4867,
            coordinate_system: "GCJ02",
            category: "food",
          },
          {
            platform: "instagram",
            external_post_id: "DupGeo1",
            source_url: "https://www.instagram.com/p/DupGeo1/",
            author_name: "Author",
            author_handle: "author",
            title: "Conflicting duplicate geotag",
            published_at: null,
            published_on: null,
            verified_at: now.toISOString(),
            location_evidence: "explicit_geotag",
            highlight_rank: 1,
            provider: "google_places",
            provider_place_id: "ChIJ_taipei_dup_001",
            name: "阜杭豆漿",
            address: "台北市中正區忠孝東路一段108號",
            latitude: 25.0442,
            longitude: 121.5248,
            coordinate_system: "WGS84",
            category: "food",
          },
        ],
      };
    },
  };

  const page = await listDatabasePublicDiscoveryPosts(
    mockDb,
    new URL("https://api.example/v0/discovery/posts?bbox=121.0,24.5,122.0,32.0&limit=20"),
    { googleVenues: true, multiVenue: true, now },
  );
  assert.equal(page.posts.length, 1);
  assert.equal(page.posts[0]?.id, "instagram:DupGeo1");
  assert.equal(page.posts[0]?.place.provider, "amap");
  assert.equal(page.posts[0]?.multiVenue, undefined);
});

test("listDatabasePublicDiscoveryPosts keeps indexRevision stable across paginated requests and excludes stale >24h rows", async () => {
  const verifiedRecent1 = "2026-12-03T11:30:00.000Z";
  const verifiedRecent2 = "2026-12-03T11:00:00.000Z";
  const verifiedStale48h = "2026-12-01T11:00:00.000Z";
  const verifiedFuture = "2026-12-03T13:00:00.000Z";
  const mockDb = {
    async query() {
      return {
        rows: [
          {
            platform: "threads",
            external_post_id: "FreshOne",
            source_url: "https://www.threads.com/@savvysave_/post/FreshOne",
            author_name: "Savvy",
            author_handle: "savvysave_",
            title: "Fresh Shanghai spot",
            published_at: null,
            published_on: null,
            verified_at: verifiedRecent1,
            location_evidence: "reviewed_match",
            highlight_rank: null,
            provider: "amap",
            provider_place_id: "B00155LY3Z",
            name: "大壺春",
            address: "上海市黄浦区四川中路136号",
            latitude: 31.2359,
            longitude: 121.4867,
            coordinate_system: "GCJ02",
            category: "food",
          },
          {
            platform: "threads",
            external_post_id: "FreshTwo",
            source_url: "https://www.threads.com/@savvysave_/post/FreshTwo",
            author_name: "Savvy",
            author_handle: "savvysave_",
            title: "Fresh Taipei spot",
            published_at: null,
            published_on: null,
            verified_at: verifiedRecent2,
            location_evidence: "reviewed_match",
            highlight_rank: null,
            provider: "google_places",
            provider_place_id: "ChIJ_taipei_fresh_002",
            name: "阜杭豆漿",
            address: "台北市中正區忠孝東路一段108號",
            latitude: 25.0442,
            longitude: 121.5248,
            coordinate_system: "WGS84",
            category: "food",
          },
          {
            platform: "threads",
            external_post_id: "Stale48h",
            source_url: "https://www.threads.com/@savvysave_/post/Stale48h",
            author_name: "Savvy",
            author_handle: "savvysave_",
            title: "Expired 48h row must not be refreshed",
            published_at: null,
            published_on: null,
            verified_at: verifiedStale48h,
            location_evidence: "reviewed_match",
            highlight_rank: null,
            provider: "google_places",
            provider_place_id: "ChIJ_taipei_stale_003",
            name: "過期店家",
            address: "台北市",
            latitude: 25.04,
            longitude: 121.53,
            coordinate_system: "WGS84",
            category: "food",
          },
          {
            platform: "threads",
            external_post_id: "FutureRow",
            source_url: "https://www.threads.com/@savvysave_/post/FutureRow",
            author_name: "Savvy",
            author_handle: "savvysave_",
            title: "Future verified_at must be excluded",
            published_at: null,
            published_on: null,
            verified_at: verifiedFuture,
            location_evidence: "reviewed_match",
            highlight_rank: null,
            provider: "google_places",
            provider_place_id: "ChIJ_taipei_future_004",
            name: "未來店家",
            address: "台北市",
            latitude: 25.04,
            longitude: 121.53,
            coordinate_system: "WGS84",
            category: "food",
          },
        ],
      };
    },
  };

  const t1 = new Date("2026-12-03T12:00:00.000Z");
  const t2 = new Date("2026-12-03T12:00:05.000Z"); // +5s later
  const page1 = await listDatabasePublicDiscoveryPosts(
    mockDb,
    new URL("https://api.example/v0/discovery/posts?bbox=121.0,24.5,122.0,32.0&limit=1"),
    { googleVenues: true, multiVenue: true, now: t1 },
  );
  assert.equal(page1.posts.length, 1);
  assert.equal(page1.posts[0]?.id, "threads:FreshOne");
  assert.equal(page1.posts[0]?.verifiedAt, verifiedRecent1);
  assert.equal(page1.generatedAt, verifiedRecent1);
  assert.ok(page1.nextCursor, "page 1 must emit a pagination cursor");

  const page2 = await listDatabasePublicDiscoveryPosts(
    mockDb,
    new URL(`https://api.example/v0/discovery/posts?bbox=121.0,24.5,122.0,32.0&limit=1&cursor=${page1.nextCursor}`),
    { googleVenues: true, multiVenue: true, now: t2 },
  );
  assert.equal(page2.indexRevision, page1.indexRevision, "indexRevision must remain invariant across page requests");
  assert.equal(page2.posts.length, 1);
  assert.equal(page2.posts[0]?.id, "threads:FreshTwo");
  assert.equal(page2.posts[0]?.verifiedAt, verifiedRecent2);
  assert.equal(page2.nextCursor, null, "stale 48h and future rows must be excluded");
});

test("servePublicDiscoveryIndex serves both Shanghai amap GCJ02 and Taipei google_places WGS84 venues", () => {
  const now = new Date("2026-12-03T12:00:00.000Z");
  const expiresAt = new Date(now.getTime() + 6 * 3_600_000).toISOString();
  const manifest = validatePublicDiscoveryManifest(
    {
      schemaVersion: 1,
      generatedAt: now.toISOString(),
      expiresAt,
      coverage: [
        { platform: "instagram", status: "not_connected" },
        { platform: "threads", status: "connected" },
        { platform: "xiaohongshu", status: "connected" },
      ],
      posts: [
        {
          id: "xiaohongshu:66f0a1b2c3d4e5f60718293a",
          platform: "xiaohongshu",
          sourceURL: "https://www.xiaohongshu.com/explore/66f0a1b2c3d4e5f60718293a",
          authorName: "Savvy",
          authorHandle: "savvysave",
          title: "上海必比登生煎包",
          publishedAt: null,
          verifiedAt: now.toISOString(),
          visibility: "public",
          locationEvidence: "reviewed_match",
          cover: null,
          place: {
            provider: "amap",
            providerPlaceID: "B00155LY3Z",
            name: "大壺春（四川中路店）",
            address: "上海市黄浦区四川中路136号",
            latitude: 31.2359,
            longitude: 121.4867,
            coordinateSystem: "GCJ02",
            category: "food",
          },
        },
        {
          id: "threads:Dgbt9Luj4xB",
          platform: "threads",
          sourceURL: "https://www.threads.com/@savvysave_/post/Dgbt9Luj4xB",
          authorName: "Savvy",
          authorHandle: "savvysave_",
          title: "台北傳統早餐",
          publishedAt: null,
          verifiedAt: now.toISOString(),
          visibility: "public",
          locationEvidence: "reviewed_match",
          cover: null,
          place: {
            provider: "google_places",
            providerPlaceID: "ChIJ_taipei_fuhang_001",
            name: "阜杭豆漿",
            address: "台北市中正區忠孝東路一段108號2樓",
            latitude: 25.0442,
            longitude: 121.5248,
            coordinateSystem: "WGS84",
            category: "food",
          },
        },
      ],
    },
    now,
  );

  const shanghaiPage = servePublicDiscoveryIndex(
    manifest,
    new URL("https://api.example/v0/discovery/posts?bbox=121.40,31.18,121.55,31.28&limit=20"),
    now,
    { googleVenues: true, multiVenue: true },
  );
  assert.equal(shanghaiPage.posts.length, 1);
  assert.equal(shanghaiPage.posts[0]?.place.provider, "amap");
  assert.equal(shanghaiPage.posts[0]?.place.coordinateSystem, "GCJ02");

  const taipeiPage = servePublicDiscoveryIndex(
    manifest,
    new URL("https://api.example/v0/discovery/posts?bbox=121.45,25.00,121.60,25.10&limit=20"),
    now,
    { googleVenues: true, multiVenue: true },
  );
  assert.equal(taipeiPage.posts.length, 1);
  assert.equal(taipeiPage.posts[0]?.place.provider, "google_places");
  assert.equal(taipeiPage.posts[0]?.place.coordinateSystem, "WGS84");
});

test("validateCanonicalPlaceUpsert rejects fabricated (0,0) coordinates and permits null unverified coordinates", () => {
  const unverified = validateCanonicalPlaceUpsert({
    provider: "amap",
    providerPlaceID: "editorial_amap_test_1",
    name: "蘭心餐廳",
    address: "上海市黄浦区进贤路130号",
    city: "上海",
    category: "food",
    latitude: null,
    longitude: null,
    coordinateSystem: "GCJ02",
  });
  assert.equal(unverified.latitude, null);
  assert.equal(unverified.longitude, null);

  assert.throws(() =>
    validateCanonicalPlaceUpsert({
      provider: "amap",
      providerPlaceID: "bad-zero",
      name: "Zero",
      address: "Zero",
      city: "上海",
      category: "food",
      latitude: 0,
      longitude: 0,
      coordinateSystem: "GCJ02",
    }),
  );
  assert.throws(() =>
    validateCanonicalPlaceUpsert({
      provider: "google_places",
      providerPlaceID: "ChIJ_bad_cs",
      name: "Bad CS",
      address: "Taipei",
      city: "台北",
      category: "food",
      latitude: 25.03,
      longitude: 121.54,
      coordinateSystem: "GCJ02",
    }),
  );
});

test("sync-editorial-discovery.mjs NEVER fabricates coordinates and parses threads + travel guides cleanly", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "savvy-editorial-sync-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  await mkdir(join(dir, "content/threads"), { recursive: true });
  await mkdir(join(dir, "content/travel"), { recursive: true });

  await writeFile(
    join(dir, "content/threads/DgTest123.json"),
    JSON.stringify({
      code: "DgTest123",
      slug: "shanghai-food-note",
      region: "中國大陸",
      city: "上海",
      title: "上海進賢路蘭心餐廳必吃",
      url: "https://www.threads.com/@savvysave_/post/DgTest123",
      date: "2026-12-01T08:00:00.000Z",
      text: "這趟去上海一定要吃蘭心餐廳的紅燒肉！",
    }),
  );
  await writeFile(
    join(dir, "content/travel/shanghai-bib-gourmand.json"),
    JSON.stringify({
      slug: "shanghai-bib-gourmand",
      city: "上海",
      title: "上海必比登美食地圖",
      places: [
        {
          name: "蘭心餐廳",
          nameEn: "Lan Xin Restaurant",
          localName: "兰心餐厅（进贤路店）",
          localAddress: "上海市黄浦区进贤路130号",
          category: "上海本幫菜",
          categoryEn: "Benbang Cuisine",
          mapHref: "https://uri.amap.com/search?keyword=%E5%85%B0%E5%BF%83%E9%A4%90%E5%8E%85",
        },
      ],
    }),
  );

  const outFile = join(dir, "payload.json");
  const scriptPath = fileURLToPath(new URL("../scripts/sync-editorial-discovery.mjs", import.meta.url));
  const stdout = execFileSync(
    process.execPath,
    [scriptPath, "--dry-run", "--web-dir", dir, "--out", outFile],
    { encoding: "utf8" },
  );
  const summary = JSON.parse(stdout) as { mode: string; stats: Record<string, number> };
  assert.equal(summary.mode, "dry-run");
  const { readFile } = await import("node:fs/promises");
  const payload = JSON.parse(await readFile(outFile, "utf8")) as {
    stats: Record<string, number>;
    canonicalPlaces: Array<Record<string, unknown>>;
    placeSocialLinks: Array<Record<string, unknown>>;
  };
  assert.equal(payload.stats.threadsFilesParsed, 1);
  assert.equal(payload.stats.canonicalPlacesCount, 1);
  assert.equal(payload.stats.amapPlacesCount, 1);
  assert.equal(payload.stats.verifiedCoordinatesCount, 0);
  assert.equal(payload.stats.unverifiedPendingGeocodeCount, 1);
  assert.equal(payload.stats.placeSocialLinksCount, 1);
  assert.equal(payload.canonicalPlaces[0]?.latitude, null);
  assert.equal(payload.canonicalPlaces[0]?.longitude, null);
  assert.equal(payload.canonicalPlaces[0]?.provider, "amap");
  assert.equal(payload.canonicalPlaces[0]?.coordinateSystem, "GCJ02");
  assert.equal(payload.placeSocialLinks[0]?.externalPostID, "DgTest123");
  assert.equal(
    payload.placeSocialLinks[0]?.verifiedAt,
    null,
    "sync-editorial-discovery must not copy publishedAt into verifiedAt",
  );
});

test("listDatabasePublicDiscoveryPosts pushes bbox (with GCJ02 margin) and exact venue filters into SQL before LIMIT", async () => {
  const seenQueries: Array<{ sql: string; values: unknown[] | undefined }> = [];
  const now = new Date("2026-12-03T12:00:00.000Z");
  const mockDb = {
    async query(sql: string, values?: unknown[]) {
      seenQueries.push({ sql, values });
      return {
        rows: [
          {
            platform: "threads",
            external_post_id: "ScopedPost1",
            source_url: "https://www.threads.com/@savvysave_/post/ScopedPost1",
            author_name: "Savvy",
            author_handle: "savvysave_",
            title: "Scoped AMap spot",
            published_at: null,
            published_on: null,
            verified_at: "2026-12-03T11:45:00.000Z",
            location_evidence: "reviewed_match",
            highlight_rank: null,
            provider: "amap",
            provider_place_id: "B00155LY3Z",
            name: "大壺春",
            address: "上海市黄浦区四川中路136号",
            latitude: 31.2359,
            longitude: 121.4867,
            coordinate_system: "GCJ02",
            category: "food",
          },
        ],
      };
    },
  };

  await listDatabasePublicDiscoveryPosts(
    mockDb,
    new URL("https://api.example/v0/discovery/posts?bbox=121.40,31.18,121.55,31.28&provider=amap&placeID=B00155LY3Z"),
    { googleVenues: true, multiVenue: true, now },
  );
  assert.equal(seenQueries.length, 1);
  const { sql, values } = seenQueries[0]!;
  assert.match(sql, /p\.latitude between \$2 and \$3/i);
  assert.match(sql, /p\.longitude between \$4 and \$5/i);
  assert.match(sql, /p\.provider = \$6 and p\.provider_place_id = \$7/i);
  assert.ok(Math.abs(Number(values?.[1]) - 31.16) < 1e-9);
  assert.ok(Math.abs(Number(values?.[2]) - 31.3) < 1e-9);
  assert.ok(Math.abs(Number(values?.[3]) - 121.38) < 1e-9);
  assert.ok(Math.abs(Number(values?.[4]) - 121.57) < 1e-9);
  assert.equal(values?.[5], "amap");
  assert.equal(values?.[6], "B00155LY3Z");
});

test("listDatabasePublicDiscoveryPosts returns valid 200 empty response on empty rows, filtered-out rows, or unmigrated 42P01 table, while keeping 400 for invalid cursor and 503 for real DB outages", async () => {
  const now = new Date("2026-12-03T12:00:00.000Z");
  const baseUrl = new URL("https://api.example/v0/discovery/posts?bbox=121.40,31.18,121.55,31.28&limit=20");

  const assertValidEmptyPage = (page: Awaited<ReturnType<typeof listDatabasePublicDiscoveryPosts>>) => {
    assert.equal(page.schemaVersion, 1);
    assert.match(page.indexRevision, /^[a-f0-9]{64}$/);
    assert.equal(page.generatedAt, now.toISOString());
    const expiresDeltaMs = Date.parse(page.expiresAt) - now.getTime();
    assert.ok(expiresDeltaMs > 0 && expiresDeltaMs <= 5 * 60 * 1_000, `expiresAt must be within 5m: ${expiresDeltaMs}`);
    assert.deepEqual(page.posts, []);
    assert.equal(page.nextCursor, null);
    assert.deepEqual(page.coverage, [
      { platform: "instagram", status: "not_connected", indexedPostCount: 0 },
      { platform: "threads", status: "not_connected", indexedPostCount: 0 },
      { platform: "xiaohongshu", status: "not_connected", indexedPostCount: 0 },
    ]);
  };

  // 1. Empty table -> 200 empty valid page
  const emptyPage = await listDatabasePublicDiscoveryPosts(
    { async query() { return { rows: [] }; } },
    baseUrl,
    { googleVenues: true, multiVenue: true, now },
  );
  assertValidEmptyPage(emptyPage);

  // 2. Unmigrated DB (Postgres 42P01 undefined_table) -> 200 empty valid page with identical deterministic indexRevision
  const unmigratedPage = await listDatabasePublicDiscoveryPosts(
    {
      async query() {
        const err = new Error('relation "editorial_place_social_links" does not exist') as Error & { code: string };
        err.code = "42P01";
        throw err;
      },
    },
    baseUrl,
    { googleVenues: true, multiVenue: true, now },
  );
  assertValidEmptyPage(unmigratedPage);
  assert.equal(unmigratedPage.indexRevision, emptyPage.indexRevision);

  // 3. Only stale/invalid rows -> 200 empty valid page
  const filteredEmptyPage = await listDatabasePublicDiscoveryPosts(
    {
      async query() {
        return {
          rows: [
            {
              platform: "threads",
              external_post_id: "StaleOnly",
              source_url: "https://www.threads.com/@savvysave_/post/StaleOnly",
              author_name: "Savvy",
              author_handle: "savvysave_",
              title: "Stale row",
              published_at: null,
              published_on: null,
              verified_at: "2026-12-01T11:00:00.000Z",
              location_evidence: "reviewed_match",
              highlight_rank: null,
              provider: "amap",
              provider_place_id: "B00155LY3Z",
              name: "大壺春",
              address: "上海市",
              latitude: 31.2359,
              longitude: 121.4867,
              coordinate_system: "GCJ02",
              category: "food",
            },
          ],
        };
      },
    },
    baseUrl,
    { googleVenues: true, multiVenue: true, now },
  );
  assertValidEmptyPage(filteredEmptyPage);

  // 4. Cursor passed against empty feed -> 400 PublicDiscoveryError
  const bogusCursor = "A".repeat(43);
  await assert.rejects(
    () =>
      listDatabasePublicDiscoveryPosts(
        { async query() { return { rows: [] }; } },
        new URL(`https://api.example/v0/discovery/posts?bbox=121.40,31.18,121.55,31.28&cursor=${bogusCursor}`),
        { googleVenues: true, multiVenue: true, now },
      ),
    (err: unknown) => err instanceof PublicDiscoveryError && err.statusCode === 400,
  );

  // 5. Genuine DB outage error -> still propagates and maps to 503 via evaluatePublicDiscoveryRequest
  const outageResponse = await evaluatePublicDiscoveryRequest({
    method: "GET",
    authorization: "Bearer test-token",
    url: baseUrl,
    verifySubject: async () => "user-123",
    readPosts: (requestUrl, caps) =>
      listDatabasePublicDiscoveryPosts(
        {
          async query() {
            const err = new Error("connect ECONNREFUSED 127.0.0.1:5432") as Error & { code: string };
            err.code = "ECONNREFUSED";
            throw err;
          },
        },
        requestUrl,
        { ...caps, now },
      ),
  });
  assert.equal(outageResponse.statusCode, 503);
  assert.deepEqual(outageResponse.body, { error: "public_discovery_unavailable" });
});

const testDbUrl = process.env.SAVE_TEST_DATABASE_URL?.trim();

test(
  "PostgreSQL: editorial_canonical_places + editorial_place_social_links support idempotent many-to-many upsert across all 7 platforms and live /v0/discovery/posts",
  { skip: !testDbUrl },
  async () => {
    const pool = new pg.Pool({ connectionString: testDbUrl, options: "-c search_path=public", max: 2 });
    try {
      const now = new Date("2026-12-03T12:00:00.000Z");
      const places: CanonicalPlaceUpsert[] = [
        {
          provider: "amap",
          providerPlaceID: "B00155TESTSH1",
          amapID: "B00155TESTSH1",
          name: "大壺春（四川中路店）",
          localName: "大壶春（四川中路店）",
          address: "上海市黄浦区四川中路136号",
          city: "上海",
          category: "food",
          latitude: 31.2359,
          longitude: 121.4867,
          coordinateSystem: "GCJ02",
          verifiedAt: now.toISOString(),
        },
        {
          provider: "google_places",
          providerPlaceID: "ChIJ_taipei_test_tp1",
          googlePlaceID: "ChIJ_taipei_test_tp1",
          name: "阜杭豆漿",
          address: "台北市中正區忠孝東路一段108號2樓",
          city: "台北",
          category: "food",
          latitude: 25.0442,
          longitude: 121.5248,
          coordinateSystem: "WGS84",
          verifiedAt: now.toISOString(),
        },
      ];

      // One multi-venue Threads post referencing BOTH venues + all 7 platforms linked to Shanghai venue.
      const links: PlaceSocialLinkUpsert[] = [
        {
          placeProvider: "amap",
          placeProviderID: "B00155TESTSH1",
          platform: "threads",
          externalPostID: "DgMultiVenue1",
          sourceURL: "https://www.threads.com/@savvysave_/post/DgMultiVenue1",
          authorName: "Savvy",
          authorHandle: "savvysave_",
          title: "台北到上海必吃清單",
          verifiedAt: now.toISOString(),
        },
        {
          placeProvider: "google_places",
          placeProviderID: "ChIJ_taipei_test_tp1",
          platform: "threads",
          externalPostID: "DgMultiVenue1",
          sourceURL: "https://www.threads.com/@savvysave_/post/DgMultiVenue1",
          authorName: "Savvy",
          authorHandle: "savvysave_",
          title: "台北到上海必吃清單",
          verifiedAt: now.toISOString(),
        },
        ...EDITORIAL_SOCIAL_PLATFORMS.filter((p) => p !== "threads").map((platform, idx) => ({
          placeProvider: "amap" as const,
          placeProviderID: "B00155TESTSH1",
          platform,
          externalPostID: platform === "xiaohongshu" ? "66f0a1b2c3d4e5f60718293b" : `ext_${platform}_${idx}`,
          sourceURL:
            platform === "xiaohongshu"
              ? "https://www.xiaohongshu.com/explore/66f0a1b2c3d4e5f60718293b"
              : platform === "instagram"
                ? `https://www.instagram.com/p/IGPOST${idx}/`
                : `https://example.com/${platform}/post/${idx}`,
          title: `Shanghai ${platform} guide`,
          verifiedAt: now.toISOString(),
        })),
      ];

      const first = await upsertEditorialDiscoveryBatch(pool, { places, links });
      const second = await upsertEditorialDiscoveryBatch(pool, { places, links });
      assert.equal(first.placesUpserted, 2);
      assert.equal(second.placesUpserted, 2);
      assert.equal(first.linksUpserted, links.length);
      assert.equal(second.linksUpserted, links.length);

      const totalLinks = (
        await pool.query(
          "select count(*)::int as c from editorial_place_social_links where canonical_place_id in (select id from editorial_canonical_places where provider_place_id in ('B00155TESTSH1', 'ChIJ_taipei_test_tp1'))",
        )
      ).rows[0]?.c;
      assert.equal(totalLinks, links.length, "re-running upsert must not create duplicate many-to-many rows");

      const page = await listDatabasePublicDiscoveryPosts(
        pool,
        new URL("https://api.example/v0/discovery/posts?bbox=121.0,24.5,122.0,32.0&limit=20"),
        { googleVenues: true, multiVenue: true, now },
      );
      assert.equal(page.schemaVersion, 1);
      assert.ok(page.posts.some((p) => p.place.provider === "amap" && p.place.coordinateSystem === "GCJ02"));
      assert.ok(page.posts.some((p) => p.place.provider === "google_places" && p.place.coordinateSystem === "WGS84"));
      const multi = page.posts.filter((p) => p.id === "threads:DgMultiVenue1");
      assert.equal(multi.length, 2);
      assert.ok(multi.every((p) => p.multiVenue === true));

      // Verify place_signal_state tracks Mainland China amap places without requiring google_place_id.
      await pool.query("insert into profiles(id, display_name) values($1, $2) on conflict (id) do nothing", [
        "amap-signal-owner",
        "Amap Owner",
      ]);
      await pool.query(
        `insert into places(id, user_id, name, latitude, longitude, coordinate_system, location_provider, provider_place_id, status)
         values (gen_random_uuid(), $1, $2, 31.2359, 121.4867, 'GCJ-02', 'amap', $3, 'wantToGo')`,
        ["amap-signal-owner", "大壺春（四川中路店）", "B00155LY3Z"],
      );
      const signalRows = (
        await pool.query(
          "select count(*)::int as c from place_signal_state where user_id = $1 and amap_id = $2 and google_place_id is null",
          ["amap-signal-owner", "B00155LY3Z"],
        )
      ).rows[0]?.c;
      assert.equal(signalRows, 1, "amap place insert must populate place_signal_state.amap_id");
    } finally {
      await pool.end();
    }
  },
);

test("upsertEditorialDiscoveryBatch batches 600 places and 1200 links into chunked unnest SQL queries with strict dedup", async () => {
  const queries: Array<{ sql: string; values: unknown[] }> = [];
  const mockDb = {
    async query(sql: string, values: unknown[] = []) {
      queries.push({ sql, values });
      if (sql.includes("insert into editorial_canonical_places")) {
        const providers = values[0] as string[];
        const providerPlaceIDs = values[1] as string[];
        // Invariant: zero duplicate (provider, provider_place_id) within a single unnest batch
        const keys = new Set<string>();
        const rows = providers.map((provider, i) => {
          const key = `${provider}:${providerPlaceIDs[i]}`;
          assert.ok(!keys.has(key), `duplicate place key inside single unnest batch: ${key}`);
          keys.add(key);
          return { id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`, provider, provider_place_id: providerPlaceIDs[i] };
        });
        return { rows };
      }
      if (sql.includes("insert into editorial_place_social_links")) {
        const placeIds = values[0] as string[];
        const platforms = values[1] as string[];
        const postIds = values[2] as string[];
        const keys = new Set<string>();
        for (let i = 0; i < placeIds.length; i++) {
          const key = `${placeIds[i]}|${platforms[i]}|${postIds[i]}`;
          assert.ok(!keys.has(key), `duplicate link key inside single unnest batch: ${key}`);
          keys.add(key);
        }
        return { rows: [] };
      }
      return { rows: [] };
    },
  };

  const places: CanonicalPlaceUpsert[] = [];
  for (let i = 0; i < 600; i++) {
    places.push({
      provider: "google_places",
      providerPlaceID: `ChIJ_batch_${i}`,
      name: `Venue ${i}`,
      address: `Taipei ${i}`,
      city: "taipei",
      category: "food",
      latitude: 25.03 + (i % 100) * 0.0001,
      longitude: 121.54 + Math.floor(i / 100) * 0.0001,
      coordinateSystem: "WGS84",
    });
  }
  // Inject 25 duplicate places to verify dedup before batching
  places.push(...places.slice(0, 25));

  const links: PlaceSocialLinkUpsert[] = [];
  for (let i = 0; i < 600; i++) {
    links.push({
      placeProvider: "google_places",
      placeProviderID: `ChIJ_batch_${i}`,
      platform: "threads",
      externalPostID: `post_a_${i}`,
      sourceURL: `https://www.threads.net/@savvy/post/post_a_${i}`,
      title: `Post A ${i}`,
    });
    links.push({
      placeProvider: "google_places",
      placeProviderID: `ChIJ_batch_${i}`,
      platform: "instagram",
      externalPostID: `post_b_${i}`,
      sourceURL: `https://www.instagram.com/p/post_b_${i}/`,
      title: `Post B ${i}`,
    });
  }
  // Inject duplicates + orphan links referencing non-existent place
  links.push(...links.slice(0, 40));
  links.push({
    placeProvider: "google_places",
    placeProviderID: "ChIJ_missing_orphan",
    platform: "threads",
    externalPostID: "orphan_1",
    sourceURL: "https://www.threads.net/@savvy/post/orphan_1",
    title: "Orphan",
  });

  const result = await upsertEditorialDiscoveryBatch(mockDb, { places, links });
  assert.equal(result.placesUpserted, 600);
  assert.equal(result.linksUpserted, 1200);
  // 600 places -> 2 unnest queries (500 + 100); 1200 links -> 3 unnest queries (500 + 500 + 200) + begin/commit = 7 total instead of 1,802!
  const unnestQueries = queries.filter((q) => q.sql.includes("unnest("));
  assert.equal(unnestQueries.length, 5, `expected 5 batched unnest queries instead of 1800 N+1 queries, got ${unnestQueries.length}`);
  assert.equal(queries.length, 7);
});

test("property: validateCanonicalPlaceUpsert rejects non-finite, out-of-range, null-island, and datum-mismatched inputs", () => {
  const base: CanonicalPlaceUpsert = {
    provider: "google_places",
    providerPlaceID: "ChIJ_valid_001",
    name: "Valid Shop",
    address: "Taipei",
    city: "taipei",
    category: "food",
    latitude: 25.033,
    longitude: 121.565,
    coordinateSystem: "WGS84",
  };
  const badCoords: Array<[number | null, number | null]> = [
    [Number.NaN, 121.56],
    [25.03, Number.NaN],
    [Number.POSITIVE_INFINITY, 121.56],
    [25.03, Number.NEGATIVE_INFINITY],
    [0, 0],
    [90.0001, 121.56],
    [-90.0001, 121.56],
    [25.03, 180.0001],
    [25.03, -180.0001],
    [25.03, null],
    [null, 121.56],
  ];
  for (const [latitude, longitude] of badCoords) {
    assert.throws(() => validateCanonicalPlaceUpsert({ ...base, latitude, longitude }), `must reject (${latitude}, ${longitude})`);
  }
  assert.throws(() => validateCanonicalPlaceUpsert({ ...base, providerPlaceID: "   " }));
  assert.throws(() => validateCanonicalPlaceUpsert({ ...base, providerPlaceID: "x".repeat(201) }));
  assert.throws(() => validateCanonicalPlaceUpsert({ ...base, name: "   " }));
  assert.throws(() => validateCanonicalPlaceUpsert({ ...base, provider: "google_places", coordinateSystem: "GCJ02" }));

  // Valid boundary & null-pair acceptance
  assert.equal(validateCanonicalPlaceUpsert({ ...base, latitude: null, longitude: null }).latitude, null);
  assert.equal(validateCanonicalPlaceUpsert({ ...base, latitude: -90, longitude: 180 }).latitude, -90);
  assert.equal(validateCanonicalPlaceUpsert({ ...base, provider: "amap", coordinateSystem: "GCJ02" }).amapID, "ChIJ_valid_001");
});
