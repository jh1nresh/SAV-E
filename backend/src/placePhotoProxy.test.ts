import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { readFile } from "node:fs/promises";
import type { ClientRequest, IncomingMessage } from "node:http";
import test from "node:test";
import {
  buildAddressQualifiedQuery,
  clampPhotoMaxWidth,
  classifyCandidateNameMatch,
  createPlacePhotoProxyRateLimiter,
  createPlacePhotoResolveRateLimiter,
  executePlaceMediaProxy,
  executePlacePhotoProxy,
  executePlacePhotoResolve,
  extractOpenGraphImageCandidates,
  isInsideMainlandChinaCoords,
  isValidGooglePhotoRef,
  normalizeMapSafePublicHttpsUrl,
  normalizeWikimediaThumbnailUrl,
  PLACE_MEDIA_PROXY_MAX_BYTES,
  PLACE_PHOTO_MAX_WIDTH,
  PLACE_PHOTO_MIN_WIDTH,
  PlacePhotoResolveCache,
  resolvePublicApiOrigin,
  validateMediaProxyTargetUrl,
} from "./placePhotoProxy.js";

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

test("property: isValidGooglePhotoRef accepts widened v1 (<=1200) and legacy:<token> refs while rejecting path traversal, query injection, SSRF URLs across 100+ adversarial inputs", () => {
  const validRefs = [
    "places/ChIJN1t_tDeuEmsRUsoyG83frY4/photos/AUGGfZk123_abc-DEF",
    "places/abc123/photos/photo_01-AZ",
    "places/ChIJ123/photos/" + "a".repeat(520),
    "places/ChIJ123/photos/" + "a".repeat(1200),
    "legacy:AZose0_1234567890-abcdef",
    "legacy:" + "B".repeat(1200),
  ];
  for (const ref of validRefs) {
    assert.equal(isValidGooglePhotoRef(ref), true, `expected valid ref: ${ref.slice(0, 64)}`);
  }

  const adversarial = [
    "",
    "https://169.254.169.254/latest/meta-data",
    "places/../etc/passwd",
    "places/ChIJ123/photos/abc?key=stolen",
    "places/ChIJ123/photos/abc#frag",
    "places/ChIJ123/photos/abc/../../other",
    "places/ChIJ123/photos/abc%2F..%2F",
    "places/ChIJ123/photos/a b",
    "places//photos/abc",
    "places/ChIJ123/photos/",
    "http://localhost:8080/admin",
    "places/ChIJ123/photos/" + "a".repeat(1201),
    "legacy:",
    "legacy:short",
    "legacy:" + "a".repeat(1201),
    "legacy:abc123456789&key=evil",
    "legacy:abc123456789/../../etc/passwd",
    "legacy:abc:def123456789",
    "legacy:http://169.254.169.254",
  ];
  for (const bad of adversarial) {
    assert.equal(isValidGooglePhotoRef(bad), false, `must reject adversarial ref: ${bad.slice(0, 64)}`);
  }

  const rng = mulberry32(20261203);
  const badChars = ["/", ".", "?", "#", "&", "@", ":", "%", " ", "\\", "\n"];
  for (let i = 0; i < 100; i += 1) {
    const ch = badChars[Math.floor(rng() * badChars.length)]!;
    const injectedV1 = `places/ChIJ${i}/photos/abc${ch}def`;
    const injectedLegacy = `legacy:token12345${ch}67890`;
    assert.equal(isValidGooglePhotoRef(injectedV1), false, `must reject injected v1 char ${JSON.stringify(ch)}`);
    assert.equal(isValidGooglePhotoRef(injectedLegacy), false, `must reject injected legacy char ${JSON.stringify(ch)}`);
  }
});

test("property: clampPhotoMaxWidth always clamps valid numeric widths into [200, 1200] and rejects non-numeric strings", () => {
  assert.equal(clampPhotoMaxWidth(null), 800);
  assert.equal(clampPhotoMaxWidth(undefined), 800);
  assert.equal(clampPhotoMaxWidth(""), 800);
  assert.equal(clampPhotoMaxWidth("50"), PLACE_PHOTO_MIN_WIDTH);
  assert.equal(clampPhotoMaxWidth("-100"), PLACE_PHOTO_MIN_WIDTH);
  assert.equal(clampPhotoMaxWidth("99999"), PLACE_PHOTO_MAX_WIDTH);
  assert.equal(clampPhotoMaxWidth("640"), 640);

  const rng = mulberry32(99123);
  for (let i = 0; i < 100; i += 1) {
    const input = Math.floor(rng() * 5_000) - 1_000;
    const clamped = clampPhotoMaxWidth(String(input));
    assert.ok(
      clamped >= PLACE_PHOTO_MIN_WIDTH && clamped <= PLACE_PHOTO_MAX_WIDTH,
      `out of bounds for ${input}: ${clamped}`,
    );
  }

  for (const bad of ["abc", "800px", "800&foo=1", "NaN", "Infinity"]) {
    assert.throws(() => clampPhotoMaxWidth(bad), /maxWidth/);
  }
});

test("isInsideMainlandChinaCoords boundary table separates Mainland China from TW/HK/MO/KR/JP", () => {
  const cases: Array<{ label: string; lat: number; lng: number; expected: boolean }> = [
    { label: "Shanghai", lat: 31.2359, lng: 121.4867, expected: true },
    { label: "Beijing", lat: 39.9042, lng: 116.4074, expected: true },
    { label: "Chongqing", lat: 29.563, lng: 106.5516, expected: true },
    { label: "Chengdu", lat: 30.5728, lng: 104.0668, expected: true },
    { label: "Guangzhou", lat: 23.1291, lng: 113.2644, expected: true },
    { label: "Hangzhou", lat: 30.2741, lng: 120.1551, expected: true },
    { label: "Shenzhen Futian CBD", lat: 22.54, lng: 114.05, expected: true },
    { label: "Shenzhen (North)", lat: 22.65, lng: 114.03, expected: true },
    { label: "Yanji", lat: 42.9, lng: 129.5, expected: true },
    { label: "Qingdao", lat: 36.1, lng: 120.4, expected: true },
    { label: "Dalian", lat: 38.9, lng: 121.6, expected: true },
    { label: "Harbin", lat: 45.8038, lng: 126.535, expected: true },
    { label: "Dandong", lat: 40.0005, lng: 124.3544, expected: true },
    { label: "Taipei", lat: 25.0442, lng: 121.5248, expected: false },
    { label: "Kaohsiung", lat: 22.6273, lng: 120.3014, expected: false },
    { label: "Hong Kong", lat: 22.28, lng: 114.16, expected: false },
    { label: "Hong Kong NE (Sha Tau Kok)", lat: 22.55, lng: 114.22, expected: false },
    { label: "Macau", lat: 22.2, lng: 113.54, expected: false },
    { label: "Seoul", lat: 37.5665, lng: 126.978, expected: false },
    { label: "Busan", lat: 35.1796, lng: 129.0756, expected: false },
    { label: "Jeju", lat: 33.4996, lng: 126.5312, expected: false },
    { label: "Fukuoka", lat: 33.5902, lng: 130.4017, expected: false },
    { label: "Okinawa Naha", lat: 26.2124, lng: 127.6809, expected: false },
    { label: "Ishigaki", lat: 24.3407, lng: 124.1556, expected: false },
    { label: "Hiroshima", lat: 34.3853, lng: 132.4553, expected: false },
    { label: "Osaka", lat: 34.6937, lng: 135.5023, expected: false },
    { label: "Tokyo", lat: 35.6762, lng: 139.6503, expected: false },
  ];
  for (const tc of cases) {
    assert.equal(isInsideMainlandChinaCoords(tc.lat, tc.lng), tc.expected, `${tc.label} (${tc.lat}, ${tc.lng})`);
  }
});

test("executePlacePhotoResolve routes Mainland China places to AMap first, upgrades http to https, and caches hits", async () => {
  const fetchCalls: string[] = [];
  const cache = new PlacePhotoResolveCache();
  const fetchImpl: typeof fetch = async (input) => {
    const url = String(input);
    fetchCalls.push(url);
    return Response.json({
      status: "1",
      info: "OK",
      pois: [
        {
          id: "B00155LY3Z",
          name: "大壺春（四川中路店）",
          address: "上海市黄浦区四川中路136号",
          location: "121.4867,31.2359",
          type: "餐饮服务;中餐厅",
          photos: [
            { url: "http://evil.example/bad.jpg" },
            { url: "http://store.is.autonavi.com/showpic/abc123.jpg" },
          ],
        },
      ],
    });
  };

  const req = {
    name: "大壺春（四川中路店）",
    address: "上海市黄浦区四川中路136号",
    latitude: 31.2359,
    longitude: 121.4867,
    locationProvider: "amap",
    providerPlaceId: "B00155LY3Z",
  };
  const env = {
    AMAP_USAGE_AUTHORIZED: "true",
    AMAP_WEB_SERVICE_KEY: "amap-key",
    GOOGLE_PLACES_API_KEY: "google-key",
  };

  const first = await executePlacePhotoResolve(req, {
    publicOrigin: "https://api.savvy.example",
    env,
    fetchImpl,
    cache,
  });
  const second = await executePlacePhotoResolve(req, {
    publicOrigin: "https://api.savvy.example",
    env,
    fetchImpl,
    cache,
  });

  assert.equal(first.statusCode, 200);
  assert.deepEqual(first.body, {
    provider: "amap",
    url: "https://store.is.autonavi.com/showpic/abc123.jpg",
    photoUrls: ["https://store.is.autonavi.com/showpic/abc123.jpg"],
    photos: [{ url: "https://store.is.autonavi.com/showpic/abc123.jpg" }],
    requiresGoogleAttribution: false,
    attribution: "AMap",
  });
  assert.deepEqual(second, first);
  assert.equal(fetchCalls.length, 1, "second resolve call must hit LRU cache with 0 upstream calls");
  assert.match(fetchCalls[0] ?? "", /restapi\.amap\.com\/v5\/place\/text/);
  assert.match(fetchCalls[0] ?? "", /show_fields=photos/);
});

test("executePlacePhotoResolve routes Taipei/global places to Google Places v1 and returns proxied URL with attribution", async () => {
  const calls: Array<{ url: string; method?: string }> = [];
  const cache = new PlacePhotoResolveCache();
  const fetchImpl: typeof fetch = async (input, init) => {
    const url = String(input);
    calls.push({ url, method: init?.method });
    return Response.json({
      photos: [
        {
          name: "places/ChIJ_taipei_fuhang/photos/AUGGfZphoto01",
          authorAttributions: [{ displayName: "Taipei Diner" }],
        },
      ],
    });
  };

  const result = await executePlacePhotoResolve(
    {
      name: "阜杭豆漿",
      address: "台北市中正區忠孝東路一段108號",
      latitude: 25.0442,
      longitude: 121.5248,
      googlePlaceId: "ChIJ_taipei_fuhang",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key", AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl,
      cache,
    },
  );

  assert.equal(result.statusCode, 200);
  assert.deepEqual(result.body, {
    provider: "google_places",
    url: "https://api.savvy.example/v0/places/photo?ref=places%2FChIJ_taipei_fuhang%2Fphotos%2FAUGGfZphoto01&maxWidth=800",
    photoUrls: [
      "https://api.savvy.example/v0/places/photo?ref=places%2FChIJ_taipei_fuhang%2Fphotos%2FAUGGfZphoto01&maxWidth=800",
    ],
    photos: [
      {
        url: "https://api.savvy.example/v0/places/photo?ref=places%2FChIJ_taipei_fuhang%2Fphotos%2FAUGGfZphoto01&maxWidth=800",
        authorName: "Taipei Diner",
      },
    ],
    requiresGoogleAttribution: true,
    attribution: "Google Maps",
    authorName: "Taipei Diner",
  });
  assert.equal(calls.length, 1);
  assert.equal(calls[0]?.url, "https://places.googleapis.com/v1/places/ChIJ_taipei_fuhang");
});

test("executePlacePhotoResolve falls back from AMap (no photo) to Google searchText and evicts LRU cache cleanly", async () => {
  const fetchImpl: typeof fetch = async (input) => {
    const url = String(input);
    if (url.includes("amap.com")) {
      return Response.json({ status: "1", pois: [{ id: "B1", name: "蘭心", location: "121.46,31.22", photos: [] }] });
    }
    return Response.json({
      places: [
        {
          id: "ChIJ_shanghai_lanxin",
          photos: [{ name: "places/ChIJ_shanghai_lanxin/photos/photo_99" }],
        },
      ],
    });
  };

  const tinyCache = new PlacePhotoResolveCache(2);
  const res = await executePlacePhotoResolve(
    { name: "蘭心餐廳", latitude: 31.22, longitude: 121.46 },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key", GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl,
      cache: tinyCache,
    },
  );
  assert.equal(res.statusCode, 200);
  if (res.statusCode === 200) {
    assert.equal(res.body.provider, "google_places");
    assert.equal(res.body.requiresGoogleAttribution, true);
  }
  tinyCache.set("k2", null);
  tinyCache.set("k3", null);
  assert.equal(tinyCache.size, 2, "LRU cache must never exceed maxEntries");
});

test("executePlacePhotoResolve never substitutes another branch photo when providerPlaceId has no photo, and retries domestic AMap when international returns empty photos", async () => {
  // 1. Exact providerPlaceId has empty photos while another branch has a photo -> must NOT borrow other branch's photo.
  const branchRes = await executePlacePhotoResolve(
    {
      name: "大壺春",
      latitude: 31.2359,
      longitude: 121.4867,
      locationProvider: "amap",
      providerPlaceId: "B_TARGET_BRANCH",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "domestic-key" },
      fetchImpl: async () =>
        Response.json({
          status: "1",
          pois: [
            { id: "B_TARGET_BRANCH", name: "大壺春(目標分店)", location: "121.4867,31.2359", photos: [] },
            {
              id: "B_OTHER_BRANCH",
              name: "大壺春(其他分店)",
              location: "121.48,31.23",
              photos: [{ url: "http://store.is.autonavi.com/showpic/wrong-branch.jpg" }],
            },
          ],
        }),
    },
  );
  assert.equal(branchRes.statusCode, 404, "must not substitute another branch's photo when exact providerPlaceId has none");

  // 2. International AMap returns matches with empty photos -> must retry domestic AMap (v5 show_fields=photos).
  const hosts: string[] = [];
  const retryRes = await executePlacePhotoResolve(
    {
      name: "大壺春（四川中路店）",
      latitude: 31.2359,
      longitude: 121.4867,
      locationProvider: "amap",
      providerPlaceId: "B00155LY3Z",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {
        AMAP_USAGE_AUTHORIZED: "true",
        AMAP_INTERNATIONAL_WEB_SERVICE_KEY: "intl-key",
        AMAP_WEB_SERVICE_KEY: "domestic-key",
      },
      fetchImpl: async (input) => {
        const url = new URL(String(input));
        hosts.push(url.hostname);
        if (url.hostname === "sg-restapi.opnavi.com") {
          return Response.json({
            status: "1",
            pois: [{ id: "B00155LY3Z", name: "大壺春", location: "121.4867,31.2359", photos: [] }],
          });
        }
        return Response.json({
          status: "1",
          pois: [
            {
              id: "B00155LY3Z",
              name: "大壺春",
              location: "121.4867,31.2359",
              photos: [{ url: "http://store.is.autonavi.com/showpic/domestic-photo.jpg" }],
            },
          ],
        });
      },
    },
  );
  assert.deepEqual(hosts, ["sg-restapi.opnavi.com", "restapi.amap.com"]);
  assert.equal(retryRes.statusCode, 200);
  if (retryRes.statusCode === 200) {
    assert.equal(retryRes.body.provider, "amap");
    assert.equal(retryRes.body.url, "https://store.is.autonavi.com/showpic/domestic-photo.jpg");
  }
});

test("executePlacePhotoProxy follows validated googleusercontent redirect without leaking API key, blocks SSRF redirects and non-images", async () => {
  const seenRequests: Array<{ url: string; hasApiKey: boolean }> = [];
  const fakeJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);

  const happyFetch: typeof fetch = async (input, init) => {
    const url = String(input);
    const headers = new Headers(init?.headers);
    seenRequests.push({ url, hasApiKey: headers.has("x-goog-api-key") });
    if (url.startsWith("https://places.googleapis.com/")) {
      return new Response(null, {
        status: 302,
        headers: { location: "https://lh3.googleusercontent.com/places/fake-image-id=s800" },
      });
    }
    return new Response(fakeJpeg, {
      status: 200,
      headers: { "content-type": "image/jpeg; charset=binary" },
    });
  };

  const ok = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1&maxWidth=9999"),
    { env: { GOOGLE_PLACES_API_KEY: "secret-key" }, fetchImpl: happyFetch },
  );
  assert.equal(ok.statusCode, 200);
  if (ok.statusCode === 200) {
    assert.equal(ok.contentType, "image/jpeg");
    assert.deepEqual(ok.bytes, fakeJpeg);
  }
  assert.deepEqual(seenRequests, [
    { url: "https://places.googleapis.com/v1/places/ChIJ123/photos/P1/media?maxWidthPx=1200", hasApiKey: true },
    { url: "https://lh3.googleusercontent.com/places/fake-image-id=s800", hasApiKey: false },
  ]);

  // Reject SSRF redirect to arbitrary/metadata host
  const ssrfRedirect = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1"),
    {
      env: { GOOGLE_PLACES_API_KEY: "secret-key" },
      fetchImpl: async () => new Response(null, { status: 302, headers: { location: "http://169.254.169.254/latest" } }),
    },
  );
  assert.equal(ssrfRedirect.statusCode, 502);

  // Reject non-image content-type (e.g. text/html or image/svg+xml)
  const badMime = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1"),
    {
      env: { GOOGLE_PLACES_API_KEY: "secret-key" },
      fetchImpl: async () => new Response("<svg/>", { status: 200, headers: { "content-type": "image/svg+xml" } }),
    },
  );
  assert.equal(badMime.statusCode, 502);

  // Reject oversized image (> maxBytes)
  const oversized = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1"),
    {
      env: { GOOGLE_PLACES_API_KEY: "secret-key" },
      maxBytes: 4,
      fetchImpl: async () => new Response(fakeJpeg, { status: 200, headers: { "content-type": "image/jpeg" } }),
    },
  );
  assert.equal(oversized.statusCode, 502);

  // Rate limit check
  const limiter = createPlacePhotoProxyRateLimiter(1, 60_000, () => 10_000);
  assert.equal(
    (await executePlacePhotoProxy(
      new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1"),
      { env: { GOOGLE_PLACES_API_KEY: "secret-key" }, fetchImpl: happyFetch, consumeQuota: () => limiter.consume("u1") },
    )).statusCode,
    200,
  );
  assert.equal(
    (await executePlacePhotoProxy(
      new URL("https://api.savvy.example/v0/places/photo?ref=places/ChIJ123/photos/P1"),
      { env: { GOOGLE_PLACES_API_KEY: "secret-key" }, fetchImpl: happyFetch, consumeQuota: () => limiter.consume("u1") },
    )).statusCode,
    429,
  );

  // Resolve rate limit check
  const resolveLimiter = createPlacePhotoResolveRateLimiter(1, 60_000, () => 10_000);
  await executePlacePhotoResolve(
    { name: "Cafe" },
    { publicOrigin: "https://api.savvy.example", env: {}, consumeQuota: () => resolveLimiter.consume("u1") },
  );
  assert.equal(
    (await executePlacePhotoResolve(
      { name: "Cafe" },
      { publicOrigin: "https://api.savvy.example", env: {}, consumeQuota: () => resolveLimiter.consume("u1") },
    )).statusCode,
    429,
  );
});

test("resolvePublicApiOrigin sanitizes host headers, defaults to save-backend-production, and server.ts wires both photo routes behind auth", async () => {
  assert.equal(
    resolvePublicApiOrigin({ host: "save-backend-production.up.railway.app", "x-forwarded-proto": "https" }, {}),
    "https://save-backend-production.up.railway.app",
  );
  assert.equal(resolvePublicApiOrigin({ host: "localhost:3000" }, {}), "http://localhost:3000");
  assert.equal(
    resolvePublicApiOrigin({ host: "evil.com/path@hack" }, {}),
    "https://save-backend-production.up.railway.app",
  );

  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIndex = serverSource.indexOf("const userId = await resolveUserId(request);");
  const resolveRoute = serverSource.indexOf('id === "photos" && segments[2] === "resolve"');
  const proxyRoute = serverSource.indexOf('id === "photo" && segments.length === 2');
  const placesFallback = serverSource.indexOf('if (resource === "places")');
  assert.ok(authIndex > 0 && resolveRoute > authIndex && proxyRoute > authIndex);
  assert.ok(placesFallback < 0 || (resolveRoute < placesFallback && proxyRoute < placesFallback));
});

test("executePlacePhotoResolve falls back to Legacy Google Places API when Places API v1 returns 403 and returns up to 6 gallery photos", async () => {
  const calls: string[] = [];
  const fetchImpl: typeof fetch = async (input) => {
    const url = String(input);
    calls.push(url);
    if (url.startsWith("https://places.googleapis.com/v1/")) {
      return Response.json({ error: { code: 403, message: "Places API (New) has not been used" } }, { status: 403 });
    }
    if (url.startsWith("https://maps.googleapis.com/maps/api/place/details/json")) {
      return Response.json({
        status: "OK",
        result: {
          photos: Array.from({ length: 8 }, (_, idx) => ({
            photo_reference: `AZose0LegacyToken0000${idx + 1}`,
            html_attributions: [`<a href="https://maps.google.com/contrib/${idx}">Photographer ${idx + 1}</a>`],
          })),
        },
      });
    }
    throw new Error(`Unexpected URL: ${url}`);
  };

  const res = await executePlacePhotoResolve(
    {
      name: "阜杭豆漿",
      address: "台北市中正區忠孝東路一段108號",
      latitude: 25.0442,
      longitude: 121.5248,
      googlePlaceId: "ChIJ_taipei_fuhang",
    },
    {
      publicOrigin: "https://save-backend-production.up.railway.app",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl,
    },
  );

  assert.equal(res.statusCode, 200);
  if (res.statusCode === 200) {
    assert.equal(res.body.provider, "google_places");
    assert.equal(res.body.photoUrls.length, 6, "gallery must cap at 6 photos");
    assert.equal(res.body.photos.length, 6);
    assert.equal(res.body.url, res.body.photoUrls[0]);
    assert.equal(res.body.authorName, "Photographer 1");
    assert.equal(res.body.photos[5]?.authorName, "Photographer 6");
    assert.match(
      res.body.url,
      /^https:\/\/save-backend-production\.up\.railway\.app\/v0\/places\/photo\?ref=legacy%3AAZose0LegacyToken00001&maxWidth=800$/,
    );
  }
  assert.equal(calls.length, 2, "must short-circuit v1 searchText after v1 403 and hit legacy details");
  assert.match(calls[0] ?? "", /^https:\/\/places\.googleapis\.com\/v1\/places\/ChIJ_taipei_fuhang$/);
  assert.match(calls[1] ?? "", /^https:\/\/maps\.googleapis\.com\/maps\/api\/place\/details\/json\?/);
});

test("executePlacePhotoResolve selects nearest candidate within 300m across pageSize=10 and retries name-only with DISTANCE ranking when address query misses", async () => {
  const seenQueries: Array<{ url: string; body?: Record<string, unknown> }> = [];
  const fetchImpl: typeof fetch = async (input, init) => {
    const url = String(input);
    const parsedBody = typeof init?.body === "string" ? (JSON.parse(init.body) as Record<string, unknown>) : undefined;
    seenQueries.push({ url, body: parsedBody });

    // First query includes verbose Apple MapKit address -> returns only a far-away candidate (>300m).
    if (url.includes("places:searchText") && String(parsedBody?.textQuery ?? "").includes("Verbose District")) {
      return Response.json({
        places: [
          {
            id: "ChIJ_far",
            location: { latitude: 25.06, longitude: 121.55 },
            photos: [{ name: "places/ChIJ_far/photos/too_far_photo" }],
          },
        ],
      });
    }
    // Second query is name-only with tight 500m bias -> returns 3 candidates; candidate #2 is nearest within 300m with photos.
    if (url.includes("places:searchText")) {
      return Response.json({
        places: [
          {
            id: "ChIJ_no_photos",
            location: { latitude: 25.04421, longitude: 121.52481 },
            photos: [],
          },
          {
            id: "ChIJ_250m",
            location: { latitude: 25.0462, longitude: 121.5248 },
            photos: [{ name: "places/ChIJ_250m/photos/farther_photo" }],
          },
          {
            id: "ChIJ_50m",
            location: { latitude: 25.0445, longitude: 121.5248 },
            photos: [
              { name: "places/ChIJ_50m/photos/closest_photo_1" },
              { name: "places/ChIJ_50m/photos/closest_photo_2" },
            ],
          },
        ],
      });
    }
    throw new Error(`Unexpected URL: ${url}`);
  };

  const res = await executePlacePhotoResolve(
    {
      name: "阜杭豆漿",
      address: "Verbose District, 108 Sec 1 Zhongxiao E Rd, Taipei",
      latitude: 25.0442,
      longitude: 121.5248,
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl,
    },
  );

  assert.equal(res.statusCode, 200);
  if (res.statusCode === 200) {
    assert.equal(res.body.photoUrls.length, 2);
    assert.match(res.body.url, /closest_photo_1/);
    assert.match(res.body.photoUrls[1] ?? "", /closest_photo_2/);
  }
  assert.equal(seenQueries.length, 2);
  assert.equal(seenQueries[0]?.body?.pageSize, 10);
  assert.equal(seenQueries[1]?.body?.pageSize, 10);
  assert.equal(seenQueries[1]?.body?.textQuery, "阜杭豆漿");
  assert.equal(seenQueries[1]?.body?.rankPreference, "DISTANCE");
  assert.equal((seenQueries[1]?.body?.locationBias as { circle?: { radius?: number } })?.circle?.radius, 500);
});

test("executePlacePhotoResolve does not block AMap lookup when Apple MapKit providerPlaceId is supplied, and returns up to 6 AMap photos", async () => {
  const seenQueries: string[] = [];
  const fetchImpl: typeof fetch = async (input) => {
    const url = new URL(String(input));
    seenQueries.push(url.searchParams.get("keywords") ?? "");
    // First pass with verbose Apple address misses; second pass (name-only) succeeds with 7 AMap photos.
    if ((url.searchParams.get("keywords") ?? "").includes("Huangpu")) {
      return Response.json({ status: "1", info: "OK", pois: [] });
    }
    return Response.json({
      status: "1",
      info: "OK",
      pois: [
        {
          id: "B00155LY3Z",
          name: "大壺春",
          address: "上海市黄浦区四川中路136号",
          location: "121.4867,31.2359",
          photos: Array.from({ length: 7 }, (_, i) => ({
            url: `http://store.is.autonavi.com/showpic/amap_${i + 1}.jpg`,
          })),
        },
      ],
    });
  };

  const res = await executePlacePhotoResolve(
    {
      name: "大壺春",
      address: "136 Sichuan Middle Rd, Huangpu, Shanghai",
      latitude: 31.2359,
      longitude: 121.4867,
      locationProvider: "apple_maps",
      providerPlaceId: "I_APPLE_MAPKIT_ID_999",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl,
    },
  );

  assert.equal(res.statusCode, 200);
  if (res.statusCode === 200) {
    assert.equal(res.body.provider, "amap");
    assert.equal(res.body.photoUrls.length, 6);
    assert.equal(res.body.url, "https://store.is.autonavi.com/showpic/amap_1.jpg");
    assert.equal(res.body.photos.length, 6);
  }
  assert.equal(seenQueries.length, 2, "must retry AMap with name-only when address query misses");
  assert.equal(seenQueries[1], "大壺春");
});

test("executePlacePhotoResolve never negative-caches upstream errors (403/5xx/timeout) while caching confirmed no_photo", async () => {
  const cache = new PlacePhotoResolveCache();
  let attempt = 0;

  // 1. First request encounters upstream 500 -> must NOT be negative-cached; second request succeeds.
  const transientFetch: typeof fetch = async (input) => {
    attempt += 1;
    const url = String(input);
    if (attempt <= 2) {
      return new Response("upstream error", { status: 500 });
    }
    if (url.includes("places:searchText")) {
      return Response.json({
        places: [{ id: "ChIJ_recovered", photos: [{ name: "places/ChIJ_recovered/photos/recovered_01" }] }],
      });
    }
    return Response.json({ status: "ZERO_RESULTS", results: [] });
  };

  const firstErr = await executePlacePhotoResolve(
    { name: "Transient Cafe", latitude: 25.04, longitude: 121.52 },
    { publicOrigin: "https://api.savvy.example", env: { GOOGLE_PLACES_API_KEY: "k" }, fetchImpl: transientFetch, cache },
  );
  assert.equal(firstErr.statusCode, 404);
  assert.equal(cache.size, 0, "upstream errors must NEVER be negative-cached");

  const recovered = await executePlacePhotoResolve(
    { name: "Transient Cafe", latitude: 25.04, longitude: 121.52 },
    { publicOrigin: "https://api.savvy.example", env: { GOOGLE_PLACES_API_KEY: "k" }, fetchImpl: transientFetch, cache },
  );
  assert.equal(recovered.statusCode, 200);
  assert.equal(cache.size, 1);

  // 2. Confirmed no_photo (clean 200 empty results from v1 + ZERO_RESULTS from legacy) IS negative-cached.
  let emptyCalls = 0;
  const emptyFetch: typeof fetch = async (input) => {
    emptyCalls += 1;
    const url = String(input);
    if (url.includes("places:searchText")) {
      return Response.json({ places: [] });
    }
    return Response.json({ status: "ZERO_RESULTS", results: [] });
  };
  const empty1 = await executePlacePhotoResolve(
    { name: "Photo-Free Alley", latitude: 25.05, longitude: 121.53 },
    { publicOrigin: "https://api.savvy.example", env: { GOOGLE_PLACES_API_KEY: "k" }, fetchImpl: emptyFetch, cache },
  );
  const callsAfterFirst = emptyCalls;
  const empty2 = await executePlacePhotoResolve(
    { name: "Photo-Free Alley", latitude: 25.05, longitude: 121.53 },
    { publicOrigin: "https://api.savvy.example", env: { GOOGLE_PLACES_API_KEY: "k" }, fetchImpl: emptyFetch, cache },
  );
  assert.equal(empty1.statusCode, 404);
  assert.equal(empty2.statusCode, 404);
  assert.equal(emptyCalls, callsAfterFirst, "confirmed no_photo must be negative-cached");
});

test("executePlacePhotoProxy proxies legacy:<token> refs via maps.googleapis.com and strips API keys on CDN redirect", async () => {
  const seenRequests: Array<{ url: string; hasApiKeyHeader: boolean }> = [];
  const fakePng = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

  const legacyFetch: typeof fetch = async (input, init) => {
    const url = String(input);
    const headers = new Headers(init?.headers);
    seenRequests.push({ url, hasApiKeyHeader: headers.has("x-goog-api-key") });
    if (url.startsWith("https://maps.googleapis.com/maps/api/place/photo")) {
      return new Response(null, {
        status: 302,
        headers: {
          // Include a defensive key param to prove the proxy strips it before hitting CDN.
          location: "https://lh3.googleusercontent.com/places/legacy-img=s800?key=leaked-key&s=1",
        },
      });
    }
    return new Response(fakePng, {
      status: 200,
      headers: { "content-type": "image/png" },
    });
  };

  const ok = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=legacy:AZose0LegacyToken12345&maxWidth=720"),
    { env: { GOOGLE_PLACES_API_KEY: "secret-key" }, fetchImpl: legacyFetch },
  );
  assert.equal(ok.statusCode, 200);
  if (ok.statusCode === 200) {
    assert.equal(ok.contentType, "image/png");
    assert.deepEqual(ok.bytes, fakePng);
  }
  assert.deepEqual(seenRequests, [
    {
      url: "https://maps.googleapis.com/maps/api/place/photo?maxwidth=720&photo_reference=AZose0LegacyToken12345&key=secret-key",
      hasApiKeyHeader: false,
    },
    {
      url: "https://lh3.googleusercontent.com/places/legacy-img=s800?s=1",
      hasApiKeyHeader: false,
    },
  ]);

  // SSRF redirect from legacy endpoint must still be blocked
  const ssrf = await executePlacePhotoProxy(
    new URL("https://api.savvy.example/v0/places/photo?ref=legacy:AZose0LegacyToken12345"),
    {
      env: { GOOGLE_PLACES_API_KEY: "secret-key" },
      fetchImpl: async () => new Response(null, { status: 302, headers: { location: "https://evil.example/steal" } }),
    },
  );
  assert.equal(ssrf.statusCode, 502);
});

test("executePlacePhotoResolve hydrates multi-photo gallery via Legacy details/json after Legacy textsearch returns 1 photo for a map-saved place (googlePlaceId omitted), and gracefully falls back on Details failure", async () => {
  // 1. Happy path: v1 403 -> Legacy textsearch (1 photo + place_id) -> Legacy details/json (5 photos)
  const calls: string[] = [];
  const fetchImpl: typeof fetch = async (input) => {
    const url = String(input);
    calls.push(url);
    if (url.startsWith("https://places.googleapis.com/v1/")) {
      return Response.json({ error: { code: 403, message: "Places API (New) disabled" } }, { status: 403 });
    }
    if (url.startsWith("https://maps.googleapis.com/maps/api/place/textsearch/json")) {
      return Response.json({
        status: "OK",
        results: [
          {
            place_id: "ChIJ_taipei_map_saved_1",
            geometry: { location: { lat: 25.0443, lng: 121.5249 } },
            photos: [{ photo_reference: "AZose0TextSearchPhoto01" }],
          },
        ],
      });
    }
    if (url.startsWith("https://maps.googleapis.com/maps/api/place/details/json")) {
      return Response.json({
        status: "OK",
        result: {
          photos: Array.from({ length: 5 }, (_, i) => ({
            photo_reference: `AZose0DetailsPhoto0000${i + 1}`,
            html_attributions: [`<a href="https://maps.google.com/contrib/${i}">Reviewer ${i + 1}</a>`],
          })),
        },
      });
    }
    throw new Error(`Unexpected URL: ${url}`);
  };

  const hydrated = await executePlacePhotoResolve(
    {
      name: "興波咖啡 Simple Kaffa",
      address: "台北市中正區忠孝東路二段27號",
      latitude: 25.0442,
      longitude: 121.5248,
      locationProvider: "apple_maps",
      providerPlaceId: "I_APPLE_TAIPEI_01",
    },
    {
      publicOrigin: "https://save-backend-production.up.railway.app",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl,
    },
  );

  assert.equal(hydrated.statusCode, 200);
  if (hydrated.statusCode === 200) {
    assert.equal(hydrated.body.provider, "google_places");
    assert.equal(hydrated.body.photoUrls.length, 5, "must hydrate all 5 gallery photos from Legacy details/json");
    assert.equal(hydrated.body.photos.length, 5);
    assert.equal(hydrated.body.url, hydrated.body.photoUrls[0]);
    assert.equal(hydrated.body.authorName, "Reviewer 1");
    assert.match(hydrated.body.photoUrls[0] ?? "", /ref=legacy%3AAZose0DetailsPhoto00001/);
    assert.match(hydrated.body.photoUrls[4] ?? "", /ref=legacy%3AAZose0DetailsPhoto00005/);
  }
  assert.equal(calls.length, 3);
  assert.match(calls[0] ?? "", /^https:\/\/places\.googleapis\.com\/v1\/places:searchText$/);
  assert.match(calls[1] ?? "", /^https:\/\/maps\.googleapis\.com\/maps\/api\/place\/textsearch\/json\?/);
  assert.match(calls[2] ?? "", /^https:\/\/maps\.googleapis\.com\/maps\/api\/place\/details\/json\?place_id=ChIJ_taipei_map_saved_1&fields=photos&/);

  // 2. Graceful fallback: Legacy details/json returns 500 -> still returns 200 with the 1 textsearch photo
  const fallbackRes = await executePlacePhotoResolve(
    {
      name: "興波咖啡 Simple Kaffa",
      latitude: 25.0442,
      longitude: 121.5248,
    },
    {
      publicOrigin: "https://save-backend-production.up.railway.app",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.startsWith("https://places.googleapis.com/v1/")) {
          return new Response("forbidden", { status: 403 });
        }
        if (url.startsWith("https://maps.googleapis.com/maps/api/place/textsearch/json")) {
          return Response.json({
            status: "OK",
            results: [
              {
                place_id: "ChIJ_taipei_map_saved_2",
                geometry: { location: { lat: 25.04425, lng: 121.52485 } },
                photos: [{ photo_reference: "AZose0FallbackSinglePhoto" }],
              },
            ],
          });
        }
        return new Response("upstream error", { status: 500 });
      },
    },
  );
  assert.equal(fallbackRes.statusCode, 200);
  if (fallbackRes.statusCode === 200) {
    assert.equal(fallbackRes.body.photoUrls.length, 1);
    assert.match(fallbackRes.body.url, /ref=legacy%3AAZose0FallbackSinglePhoto/);
  }
});

test("executePlacePhotoResolve normalizes Mainland China GCJ-02 coordinates to WGS-84 before 300m Google candidate cutoff and locationBias, while still rejecting distant branches", async () => {
  // Shanghai GCJ-02 (31.2359, 121.4867) maps to WGS-84 ~(31.237863, 121.482205) (~480m raw shift).
  let capturedBiasCenter: { latitude?: number; longitude?: number } | undefined;
  const fetchMatch: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url.includes("amap.com")) {
      return Response.json({ status: "1", info: "OK", pois: [{ id: "B00155LY3Z", name: "大壺春", location: "121.4867,31.2359", photos: [] }] });
    }
    if (url.includes("places:searchText")) {
      const body = JSON.parse(String(init?.body ?? "{}")) as {
        locationBias?: { circle?: { center?: { latitude?: number; longitude?: number } } };
      };
      capturedBiasCenter = body.locationBias?.circle?.center;
      return Response.json({
        places: [
          {
            id: "ChIJ_shanghai_exact_wgs84",
            location: { latitude: 31.237863, longitude: 121.482205 },
            photos: [{ name: "places/ChIJ_shanghai_exact_wgs84/photos/wgs84_exact_match" }],
          },
        ],
      });
    }
    throw new Error(`Unexpected URL: ${url}`);
  };

  // 1. AMap place with explicit GCJ-02 coords falling back to Google -> must convert bias & match WGS-84 venue within 300m
  const amapGcjFallback = await executePlacePhotoResolve(
    {
      name: "大壺春（四川中路店）",
      latitude: 31.2359,
      longitude: 121.4867,
      coordinateSystem: "GCJ02",
      locationProvider: "amap",
      providerPlaceId: "B00155LY3Z",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key", GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: fetchMatch,
    },
  );
  assert.equal(amapGcjFallback.statusCode, 200);
  if (amapGcjFallback.statusCode === 200) {
    assert.equal(amapGcjFallback.body.provider, "google_places");
    assert.match(amapGcjFallback.body.url, /wgs84_exact_match/);
  }
  assert.ok(capturedBiasCenter?.latitude && capturedBiasCenter?.longitude);
  assert.ok(
    Math.abs(capturedBiasCenter.latitude - 31.237863) < 0.001
    && Math.abs(capturedBiasCenter.longitude - 121.482205) < 0.001,
    `expected WGS-84 converted locationBias for declared GCJ-02 coords, got ${JSON.stringify(capturedBiasCenter)}`,
  );

  // 2. International AMap place with WGS-84 coords (both explicit coordinateSystem="WGS84" and omitted)
  // must NOT be double-shifted and must still match Google WGS-84 within 300m.
  for (const coordinateSystem of ["WGS84", undefined] as const) {
    const amapWgsRes = await executePlacePhotoResolve(
      {
        name: "大壺春（四川中路店）",
        latitude: 31.237863,
        longitude: 121.482205,
        locationProvider: "amap",
        ...(coordinateSystem ? { coordinateSystem } : {}),
      },
      {
        publicOrigin: "https://api.savvy.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: fetchMatch,
      },
    );
    assert.equal(amapWgsRes.statusCode, 200, `International AMap WGS-84 (${coordinateSystem ?? "omitted"}) must match`);
  }

  // 3. Unlabelled Mainland China GCJ-02 coords (with or without locationProvider="amap") still match WGS-84 venue via min(raw, converted)
  for (const locationProvider of ["amap", undefined] as const) {
    const unlabelledRes = await executePlacePhotoResolve(
      {
        name: "大壺春（四川中路店）",
        latitude: 31.2359,
        longitude: 121.4867,
        ...(locationProvider ? { locationProvider } : {}),
      },
      {
        publicOrigin: "https://api.savvy.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: fetchMatch,
      },
    );
    assert.equal(unlabelledRes.statusCode, 200, `Unlabelled Mainland GCJ-02 (${locationProvider ?? "none"}) must match`);
  }

  // 3. Distant wrong branch (>300m from BOTH raw GCJ-02 and converted WGS-84) must STILL be rejected
  const distantReject = await executePlacePhotoResolve(
    {
      name: "大壺春",
      latitude: 31.2359,
      longitude: 121.4867,
      locationProvider: "amap",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("places:searchText")) {
          return Response.json({
            places: [
              {
                id: "ChIJ_shanghai_wrong_branch",
                location: { latitude: 31.255, longitude: 121.505 },
                photos: [{ name: "places/ChIJ_shanghai_wrong_branch/photos/wrong_branch" }],
              },
            ],
          });
        }
        return Response.json({ status: "ZERO_RESULTS", results: [] });
      },
    },
  );
  assert.equal(distantReject.statusCode, 404, "distant wrong branch >300m from both GCJ-02 and WGS-84 must be rejected");
});

test("executePlacePhotoResolve bounds optional Legacy Details hydration by client deadline and returns the 1 textsearch photo promptly on stall or tight remaining budget", async () => {
  // 1. Stalled Details call with 950ms total timeout -> hydration gets ~450ms (<= remaining - 500ms),
  // aborts promptly inside deadline, and returns the 1 already-matched textsearch photo.
  let detailsCalled = 0;
  const start = Date.now();
  const stalledRes = await executePlacePhotoResolve(
    {
      name: "Stalled Details Cafe",
      latitude: 25.0442,
      longitude: 121.5248,
    },
    {
      publicOrigin: "https://save-backend-production.up.railway.app",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      timeoutMs: 950,
      fetchImpl: async (input, init) => {
        const url = String(input);
        if (url.startsWith("https://places.googleapis.com/v1/")) {
          return new Response("forbidden", { status: 403 });
        }
        if (url.startsWith("https://maps.googleapis.com/maps/api/place/textsearch/json")) {
          return Response.json({
            status: "OK",
            results: [
              {
                place_id: "ChIJ_stalled_details_1",
                geometry: { location: { lat: 25.0442, lng: 121.5248 } },
                photos: [{ photo_reference: "AZose0MatchedTextSearch1" }],
              },
            ],
          });
        }
        if (url.startsWith("https://maps.googleapis.com/maps/api/place/details/json")) {
          detailsCalled += 1;
          return await new Promise<Response>((resolve, reject) => {
            // Keep a ref'd timer simulating a 5s-stalled upstream socket; AbortSignal.timeout must fire first.
            const stallTimer = setTimeout(() => {
              resolve(Response.json({ status: "OK", result: { photos: [] } }));
            }, 5_000);
            init?.signal?.addEventListener("abort", () => {
              clearTimeout(stallTimer);
              reject(new Error("aborted"));
            }, { once: true });
          });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  const elapsedMs = Date.now() - start;
  assert.equal(detailsCalled, 1, "should attempt bounded optional hydration when >=400ms budget remains");
  assert.equal(stalledRes.statusCode, 200);
  if (stalledRes.statusCode === 200) {
    assert.equal(stalledRes.body.photoUrls.length, 1);
    assert.match(stalledRes.body.url, /AZose0MatchedTextSearch1/);
  }
  assert.ok(elapsedMs < 850, `stalled optional hydration must abort well inside 950ms deadline (took ${elapsedMs}ms)`);

  // 2. Tight remaining budget (<400ms after 500ms reserve, e.g., timeoutMs: 700) -> skips Details completely
  let skippedDetailsCalls = 0;
  const skippedRes = await executePlacePhotoResolve(
    {
      name: "Tight Budget Cafe",
      latitude: 25.0442,
      longitude: 121.5248,
    },
    {
      publicOrigin: "https://save-backend-production.up.railway.app",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      timeoutMs: 700,
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.startsWith("https://places.googleapis.com/v1/")) {
          return new Response("forbidden", { status: 403 });
        }
        if (url.startsWith("https://maps.googleapis.com/maps/api/place/textsearch/json")) {
          return Response.json({
            status: "OK",
            results: [
              {
                place_id: "ChIJ_tight_budget_1",
                geometry: { location: { lat: 25.0442, lng: 121.5248 } },
                photos: [{ photo_reference: "AZose0TightBudgetPhoto1" }],
              },
            ],
          });
        }
        if (url.startsWith("https://maps.googleapis.com/maps/api/place/details/json")) {
          skippedDetailsCalls += 1;
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(skippedDetailsCalls, 0, "optional hydration must be skipped when <400ms remains after 500ms reserve");
  assert.equal(skippedRes.statusCode, 200);
  if (skippedRes.statusCode === 200) {
    assert.equal(skippedRes.body.photoUrls.length, 1);
    assert.match(skippedRes.body.url, /AZose0TightBudgetPhoto1/);
  }
});

test("executePlacePhotoResolve never drops address for name-only retry when coordinates are omitted (Google v1, Google Legacy, and AMap)", async () => {
  // 1. Google v1 + Legacy without coordinates: address-qualified query misses -> must NOT issue name-only query
  const seenGoogleQueries: string[] = [];
  const googleNoCoordRes = await executePlacePhotoResolve(
    {
      name: "Blue Bottle Coffee",
      address: "No. 108 Zhongxiao E Rd, Taipei",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input, init) => {
        const url = String(input);
        if (url.includes("places:searchText")) {
          const body = JSON.parse(String(init?.body ?? "{}")) as { textQuery?: string };
          const q = body.textQuery ?? "";
          seenGoogleQueries.push(`v1:${q}`);
          // Simulate an unrelated namesake in another city that WOULD match if address were dropped
          if (!q.includes("Taipei")) {
            return Response.json({
              places: [{ id: "ChIJ_london", photos: [{ name: "places/ChIJ_london/photos/wrong_city" }] }],
            });
          }
          return Response.json({ places: [] });
        }
        if (url.includes("textsearch/json")) {
          const q = new URL(url).searchParams.get("query") ?? "";
          seenGoogleQueries.push(`legacy:${q}`);
          if (!q.includes("Taipei")) {
            return Response.json({
              status: "OK",
              results: [{ place_id: "ChIJ_london", photos: [{ photo_reference: "AZose0WrongCityPhoto123" }] }],
            });
          }
          return Response.json({ status: "ZERO_RESULTS", results: [] });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(googleNoCoordRes.statusCode, 404, "must return 404 instead of matching unrelated city when coords are omitted");
  assert.deepEqual(seenGoogleQueries, [
    "v1:Blue Bottle Coffee No. 108 Zhongxiao E Rd, Taipei",
    "legacy:Blue Bottle Coffee No. 108 Zhongxiao E Rd, Taipei",
  ]);

  // 2. AMap without coordinates: address-qualified query misses -> must NOT issue name-only query
  const seenAmapQueries: string[] = [];
  const amapNoCoordRes = await executePlacePhotoResolve(
    {
      name: "大壺春",
      address: "上海市黄浦区四川中路136号",
      locationProvider: "amap",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl: async (input) => {
        const q = new URL(String(input)).searchParams.get("keywords") ?? "";
        seenAmapQueries.push(q);
        if (!q.includes("四川中路")) {
          return Response.json({
            status: "1",
            info: "OK",
            pois: [
              {
                id: "B_WRONG_CITY",
                name: "大壺春",
                location: "116.40,39.90",
                photos: [{ url: "http://store.is.autonavi.com/showpic/wrong-city.jpg" }],
              },
            ],
          });
        }
        return Response.json({ status: "1", info: "OK", pois: [] });
      },
    },
  );
  assert.equal(amapNoCoordRes.statusCode, 404, "AMap without coords must not drop address on retry");
  assert.deepEqual(seenAmapQueries, ["大壺春 上海市黄浦区四川中路136号"]);
});

test("executePlacePhotoResolve rejects distant AMap branches (>300m) on name-only retry while accepting local Shanghai matches in GCJ-02 or WGS-84", async () => {
  // 1. Shanghai Apple Maps place (WGS-84 ~(31.237863, 121.482205)) whose AMap name-only retry returns a Beijing branch -> must REJECT (>300m) and return 404.
  const remoteReject = await executePlacePhotoResolve(
    {
      name: "大壺春",
      address: "136 Sichuan Middle Rd, Huangpu, Shanghai",
      latitude: 31.237863,
      longitude: 121.482205,
      coordinateSystem: "WGS84",
      locationProvider: "apple_maps",
      providerPlaceId: "I_APPLE_SHANGHAI_01",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl: async (input) => {
        const keywords = new URL(String(input)).searchParams.get("keywords") ?? "";
        if (keywords.includes("Sichuan")) {
          return Response.json({ status: "1", info: "OK", pois: [] });
        }
        return Response.json({
          status: "1",
          info: "OK",
          pois: [
            {
              id: "B_BEIJING_BRANCH",
              name: "大壺春（北京店）",
              location: "116.4074,39.9042",
              photos: [{ url: "http://store.is.autonavi.com/showpic/beijing-wrong-city.jpg" }],
            },
          ],
        });
      },
    },
  );
  assert.equal(remoteReject.statusCode, 404, "must reject Beijing AMap branch >300m from Shanghai coordinates");

  // 2. Local Shanghai Domestic AMap match (GCJ-02 31.2359, 121.4867 -> WGS-84 ~31.237863, 121.482205) within 300m of Shanghai Apple Maps WGS-84 succeeds, picking nearest over a distant branch.
  const localMatch = await executePlacePhotoResolve(
    {
      name: "大壺春",
      address: "136 Sichuan Middle Rd, Huangpu, Shanghai",
      latitude: 31.237863,
      longitude: 121.482205,
      coordinateSystem: "WGS84",
      locationProvider: "apple_maps",
      providerPlaceId: "I_APPLE_SHANGHAI_01",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl: async (input) => {
        const keywords = new URL(String(input)).searchParams.get("keywords") ?? "";
        if (keywords.includes("Sichuan")) {
          return Response.json({ status: "1", info: "OK", pois: [] });
        }
        return Response.json({
          status: "1",
          info: "OK",
          pois: [
            {
              id: "B_BEIJING_BRANCH",
              name: "大壺春（北京店）",
              location: "116.4074,39.9042",
              photos: [{ url: "http://store.is.autonavi.com/showpic/beijing-wrong-city.jpg" }],
            },
            {
              id: "B00155LY3Z",
              name: "大壺春（四川中路店）",
              location: "121.4867,31.2359",
              photos: [{ url: "http://store.is.autonavi.com/showpic/shanghai-local.jpg" }],
            },
          ],
        });
      },
    },
  );
  assert.equal(localMatch.statusCode, 200);
  if (localMatch.statusCode === 200) {
    assert.equal(localMatch.body.provider, "amap");
    assert.equal(localMatch.body.url, "https://store.is.autonavi.com/showpic/shanghai-local.jpg");
  }
});

test("executePlacePhotoResolve mapSafeOnly=true enforces G6 (never calls Google), isolates cache, extracts safe source_og, and resolves Wikimedia thumbnails", async () => {
  // 0. Validation: non-boolean mapSafeOnly returns 400.
  const invalidFlag = await executePlacePhotoResolve(
    { name: "台北101", mapSafeOnly: "yes" },
    { publicOrigin: "https://api.savvy.example", env: {} },
  );
  assert.equal(invalidFlag.statusCode, 400);

  // 1. STRICT G6 + Cache Isolation: mapSafeOnly=true NEVER calls Google even when GOOGLE_PLACES_API_KEY is set,
  // and shares cache safely with mapSafeOnly=false (Place Detail still gets Google Places photos).
  const sharedCache = new PlacePhotoResolveCache();
  let googleCallsDuringMapSafe = 0;
  let googleCallsDuringFull = 0;

  const mapSafeMiss = await executePlacePhotoResolve(
    {
      name: "Simple Kaffa",
      address: "Zhongxiao East Rd, Taipei",
      latitude: 25.0439,
      longitude: 121.5293,
      mapSafeOnly: true,
    },
    {
      publicOrigin: "https://api.savvy.example",
      cache: sharedCache,
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("googleapis.com")) {
          googleCallsDuringMapSafe += 1;
          return Response.json({
            places: [{ id: "ChIJ_sk", location: { latitude: 25.0439, longitude: 121.5293 }, photos: [{ name: "places/ChIJ_sk/photos/p1" }] }],
          });
        }
        // Wikipedia returns empty pages
        return Response.json({ query: { pages: { "-1": { missing: "" } } } });
      },
    },
  );
  assert.equal(googleCallsDuringMapSafe, 0, "mapSafeOnly=true must NEVER call Google Places");
  assert.equal(mapSafeMiss.statusCode, 404, "mapSafeOnly=true returns 404 cleanly on miss (never 503)");

  // Same place with mapSafeOnly=false (Place Detail) MUST NOT hit the negative mapSafeOnly cache and MUST return Google photo.
  const fullDetailHit = await executePlacePhotoResolve(
    {
      name: "Simple Kaffa",
      address: "Zhongxiao East Rd, Taipei",
      latitude: 25.0439,
      longitude: 121.5293,
      mapSafeOnly: false,
    },
    {
      publicOrigin: "https://api.savvy.example",
      cache: sharedCache,
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("places:searchText")) {
          googleCallsDuringFull += 1;
          return Response.json({
            places: [{ id: "ChIJ_sk", location: { latitude: 25.0439, longitude: 121.5293 }, photos: [{ name: "places/ChIJ_sk/photos/p1" }] }],
          });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(googleCallsDuringFull, 1);
  assert.equal(fullDetailHit.statusCode, 200);
  if (fullDetailHit.statusCode === 200) {
    assert.equal(fullDetailHit.body.provider, "google_places");
    assert.equal(fullDetailHit.body.requiresGoogleAttribution, true);
  }

  // 2. source_og: extracts safe public HTTPS og:image (resolving relative URL + decoding &amp;),
  // cancels stream after 64 KiB cap, and rejects Google CDN / private IP / DNS-private og:image URLs.
  let overshotStreamCancelled = false;
  let sawManualRedirect = false;
  const ogSuccess = await executePlacePhotoResolve(
    {
      name: "興波咖啡",
      latitude: 25.0439,
      longitude: 121.5293,
      mapSafeOnly: true,
      sourceUrl: "https://foodblog.example/posts/simple-kaffa",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      lookupImpl: async () => [{ address: "93.184.216.34" }],
      fetchImpl: async (input, init) => {
        const url = String(input);
        assert.ok(!url.includes("googleapis.com"), "mapSafeOnly must never hit Google APIs");
        sawManualRedirect = init?.redirect === "manual";
        const headHtml =
          '<html><head>'
          + '<meta property="og:image" content="https://lh3.googleusercontent.com/blocked-google.jpg" />'
          + '<meta name="twitter:image" content="/media/kaffa.jpg?w=640&amp;q=80" />'
          + "</head><body>";
        let sent = 0;
        const stream = new ReadableStream({
          pull(controller) {
            if (sent === 0) {
              sent += 1;
              controller.enqueue(new TextEncoder().encode(headHtml));
            } else {
              sent += 1;
              controller.enqueue(new Uint8Array(32 * 1024).fill(65));
            }
          },
          cancel() {
            overshotStreamCancelled = true;
          },
        });
        return new Response(stream, { status: 200, headers: { "content-type": "text/html; charset=utf-8" } });
      },
    },
  );
  assert.equal(sawManualRedirect, true);
  assert.equal(overshotStreamCancelled, true, "source_og must cancel HTML stream after 64 KiB prefix");
  assert.equal(ogSuccess.statusCode, 200);
  if (ogSuccess.statusCode === 200) {
    assert.equal(ogSuccess.body.provider, "source_og");
    assert.equal(ogSuccess.body.requiresGoogleAttribution, false);
    assert.equal(ogSuccess.body.url, "https://foodblog.example/media/kaffa.jpg?w=640&q=80");
  }

  // source_og MUST block DNS resolution to private/loopback IP BEFORE fetchImpl is ever called.
  let fetchedBlockedSource = false;
  const ssrfBlocked = await executePlacePhotoResolve(
    {
      name: "Secret Spot",
      mapSafeOnly: true,
      sourceUrl: "https://rebind.example/post",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {},
      lookupImpl: async () => [{ address: "169.254.169.254" }],
      fetchImpl: async (input) => {
        if (String(input).includes("rebind.example")) {
          fetchedBlockedSource = true;
        }
        return Response.json({ query: { pages: { "-1": { missing: "" } } } });
      },
    },
  );
  assert.equal(fetchedBlockedSource, false, "source_og must never fetch host resolving to private/metadata IP");
  assert.equal(ssrfBlocked.statusCode, 404);

  // 3. Wikimedia: geosearch rejects unrelated nearby page, matches similar title, and resolves upload.wikimedia.org thumbnail.
  const wikiCalls: string[] = [];
  const wikiSuccess = await executePlacePhotoResolve(
    {
      name: "台北101",
      latitude: 25.033964,
      longitude: 121.564468,
      mapSafeOnly: true,
      sourceUrl: "https://maps.google.com/?cid=12345", // Google sourceUrl must be skipped in mapSafeOnly
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        wikiCalls.push(url);
        assert.ok(!url.includes("maps.google.com") && !url.includes("googleapis.com"), "must never fetch Google URLs in mapSafeOnly");
        if (url.includes("zh.wikipedia.org") && url.includes("generator=geosearch")) {
          return Response.json({
            query: {
              pages: {
                "10": {
                  title: "信義計畫區", // unrelated title -> must NOT match 台北101
                  thumbnail: { source: "https://upload.wikimedia.org/wikipedia/commons/thumb/xinyi.jpg" },
                },
                "20": {
                  title: "台北101",
                  thumbnail: { source: "https://upload.wikimedia.org/wikipedia/commons/thumb/taipei101.jpg/320px-taipei101.jpg" },
                },
              },
            },
          });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(wikiSuccess.statusCode, 200);
  if (wikiSuccess.statusCode === 200) {
    assert.equal(wikiSuccess.body.provider, "wikimedia");
    assert.equal(wikiSuccess.body.requiresGoogleAttribution, false);
    assert.equal(wikiSuccess.body.attribution, "Wikimedia Commons");
    assert.equal(
      wikiSuccess.body.url,
      "https://upload.wikimedia.org/wikipedia/commons/thumb/taipei101.jpg/320px-taipei101.jpg",
    );
  }
  assert.equal(wikiCalls.length, 1);

  // Helper sanity checks
  assert.equal(normalizeMapSafePublicHttpsUrl("https://api.savvy.example/v0/places/photo?ref=abc", "https://api.savvy.example"), null);
  assert.equal(normalizeMapSafePublicHttpsUrl("https://api.savvy.example//v0//places//photo?ref=abc", "https://api.savvy.example"), null);
  assert.equal(normalizeMapSafePublicHttpsUrl("https://lh3.googleusercontent.com./photo.jpg"), null);
  assert.equal(normalizeMapSafePublicHttpsUrl("https://g.co/kgs/abc"), null);
  assert.equal(normalizeMapSafePublicHttpsUrl("https://localhost./a.jpg"), null);
  assert.equal(normalizeWikimediaThumbnailUrl("https://upload.wikimedia.org/wikipedia/commons/Flag_of_Taiwan.svg"), null);
  assert.deepEqual(
    extractOpenGraphImageCandidates('<meta content="https://cdn.example/a.jpg" property="og:image">'),
    ["https://cdn.example/a.jpg"],
  );
});

test("executePlacePhotoResolve pins validated DNS IP on source_og HTTPS connection (blocks DNS rebinding) and validates Wikimedia title-lookup coordinates", async () => {
  // 1. DNS rebinding defense: lookupImpl returns public IP once, then 127.0.0.1 on any second lookup for rebind.example.
  // The pinned httpsRequestImpl path MUST connect using the pre-validated IP (93.184.216.34) with TLS servername=rebind.example
  // without issuing a second DNS lookup for rebind.example, and destroy the stream at the 64 KiB cap.
  let rebindLookups = 0;
  let capturedServername: string | undefined;
  let capturedHostHeader: string | string[] | undefined;
  let capturedSingleIp: string | undefined;
  let capturedSingleFamily: number | undefined;
  let capturedAllIps: Array<{ address: string; family: number }> | undefined;
  let streamDestroyedAtCap = false;

  const pinnedRes = await executePlacePhotoResolve(
    {
      name: "Rebind Guarded Cafe",
      mapSafeOnly: true,
      sourceUrl: "https://rebind.example/posts/cafe",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {},
      lookupImpl: async (hostname) => {
        if (hostname === "rebind.example") {
          rebindLookups += 1;
          return rebindLookups === 1 ? [{ address: "93.184.216.34" }] : [{ address: "127.0.0.1" }];
        }
        if (hostname === "cdn.public.example") {
          return [{ address: "93.184.216.35" }];
        }
        return [];
      },
      httpsRequestImpl: (reqOptions, callback) => {
        capturedServername = reqOptions.servername;
        capturedHostHeader = reqOptions.headers && !Array.isArray(reqOptions.headers)
          ? ((reqOptions.headers as Record<string, string | string[] | number | undefined>).Host as string | string[] | undefined)
          : undefined;
        assert.equal(reqOptions.agent, false, "pinned source_og request must not reuse pooled sockets");
        assert.equal(typeof reqOptions.lookup, "function", "pinned source_og request must inject pinned lookup");
        reqOptions.lookup!("rebind.example", { all: false }, (_err, address, family) => {
          capturedSingleIp = typeof address === "string" ? address : undefined;
          capturedSingleFamily = family;
        });
        reqOptions.lookup!("rebind.example", { all: true }, (_err, addresses) => {
          capturedAllIps = Array.isArray(addresses) ? addresses : undefined;
        });

        const req = new EventEmitter() as ClientRequest;
        req.destroy = () => req;
        req.end = (() => {
          queueMicrotask(() => {
            const res = new EventEmitter() as IncomingMessage;
            res.statusCode = 200;
            res.headers = { "content-type": "text/html; charset=utf-8" };
            res.destroy = () => {
              streamDestroyedAtCap = true;
              return res;
            };
            callback(res);
            res.emit(
              "data",
              Buffer.from('<html><head><meta property="og:image" content="https://cdn.public.example/safe.jpg" /></head>'),
            );
            res.emit("data", Buffer.alloc(70 * 1_024, 65));
          });
          return req;
        }) as ClientRequest["end"];
        return req;
      },
    },
  );

  assert.equal(pinnedRes.statusCode, 200);
  if (pinnedRes.statusCode === 200) {
    assert.equal(pinnedRes.body.provider, "source_og");
    assert.equal(pinnedRes.body.url, "https://cdn.public.example/safe.jpg");
  }
  assert.equal(rebindLookups, 1, "source host must be resolved only once and pinned to the connection");
  assert.equal(capturedServername, "rebind.example", "TLS SNI/cert verification must stay on original hostname");
  assert.equal(capturedHostHeader, "rebind.example");
  assert.equal(capturedSingleIp, "93.184.216.34");
  assert.equal(capturedSingleFamily, 4);
  assert.deepEqual(capturedAllIps, [{ address: "93.184.216.34", family: 4 }]);
  assert.equal(streamDestroyedAtCap, true, "pinned HTTPS stream must be destroyed at 64 KiB cap");

  // 2. Wikimedia title-lookup coordinate validation:
  // "Central Park" requested in Sydney (-33.8845, 151.2005) MUST reject the New York Central Park article (40.7829, -73.9654),
  // AND reject articles lacking coordinates when request supplies coordinates.
  const seenTitleUrls: string[] = [];
  const wrongCityWiki = await executePlacePhotoResolve(
    {
      name: "Central Park",
      latitude: -33.8845,
      longitude: 151.2005,
      mapSafeOnly: true,
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {},
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("generator=geosearch")) {
          return Response.json({ query: { pages: {} } });
        }
        seenTitleUrls.push(url);
        if (url.includes("en.wikipedia.org")) {
          return Response.json({
            query: {
              pages: {
                "1": {
                  title: "Central Park",
                  coordinates: [{ lat: 40.7829, lon: -73.9654, globe: "earth" }],
                  thumbnail: { source: "https://upload.wikimedia.org/wikipedia/commons/thumb/nyc_central_park.jpg" },
                },
              },
            },
          });
        }
        // zh.wikipedia.org returns an unlocated article (no coordinates)
        return Response.json({
          query: {
            pages: {
              "2": {
                title: "Central Park",
                thumbnail: { source: "https://upload.wikimedia.org/wikipedia/commons/thumb/unlocated.jpg" },
              },
            },
          },
        });
      },
    },
  );
  assert.equal(wrongCityWiki.statusCode, 404, "title-lookup must reject distant-city and unlocated Wikipedia articles when coords are provided");
  assert.ok(seenTitleUrls.length >= 2);
  assert.ok(
    seenTitleUrls.every((u) => u.includes("prop=pageimages%7Ccoordinates") && u.includes("colimit=1")),
    "title-lookup must request coordinates when request has coordinates",
  );

  // 3. Wikimedia title-lookup ACCEPTS an article whose coordinates are within 1,500m (~400m away when 250m geosearch missed).
  const nearbyTitleWiki = await executePlacePhotoResolve(
    {
      name: "Central Park",
      latitude: -33.8845,
      longitude: 151.2005,
      mapSafeOnly: true,
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {},
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("generator=geosearch")) {
          return Response.json({ query: { pages: {} } });
        }
        if (url.includes("en.wikipedia.org")) {
          return Response.json({
            query: {
              pages: {
                "3": {
                  title: "Central Park, Sydney",
                  coordinates: [{ lat: -33.8881, lon: 151.2005, globe: "earth" }], // ~400m south
                  thumbnail: { source: "https://upload.wikimedia.org/wikipedia/commons/thumb/sydney_central_park.jpg" },
                },
              },
            },
          });
        }
        return Response.json({ query: { pages: { "-1": { missing: "" } } } });
      },
    },
  );
  assert.equal(nearbyTitleWiki.statusCode, 200);
  if (nearbyTitleWiki.statusCode === 200) {
    assert.equal(nearbyTitleWiki.body.provider, "wikimedia");
    assert.equal(
      nearbyTitleWiki.body.url,
      "https://upload.wikimedia.org/wikipedia/commons/thumb/sydney_central_park.jpg",
    );
  }

  // 4. Live Wikimedia format: accepts thumb.wikimedia.org thumbnails (e.g. Huashan 1914),
  // rejects rendered .svg.png logos, uses 500m geosearch radius, and sends compliant Wikimedia User-Agent.
  let capturedGeoUrl = "";
  let capturedWikiUA = "";
  const huashanRes = await executePlacePhotoResolve(
    {
      name: "華山1914文化創意產業園區",
      latitude: 25.0441,
      longitude: 121.5293,
      mapSafeOnly: true,
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: {},
      fetchImpl: async (input, init) => {
        capturedGeoUrl = String(input);
        const headers = new Headers(init?.headers);
        capturedWikiUA = headers.get("user-agent") ?? "";
        return Response.json({
          query: {
            pages: {
              "4474507": {
                title: "華山1914文化創意產業園區",
                thumbnail: {
                  source: "https://thumb.wikimedia.org/wikipedia/zh/thumb/6/6e/Huashan_logo.svg/330px-Huashan_logo.svg.png?utm_source=zh.wikipedia.org",
                },
              },
              "268005": {
                title: "華山1914文化創意產業園區",
                thumbnail: {
                  source: "https://thumb.wikimedia.org/wikipedia/commons/thumb/5/55/Huashan_1914%2C_Syntrend_and_Jinshan_e01_20150701.jpg/330px-Huashan_1914%2C_Syntrend_and_Jinshan_e01_20150701.jpg?utm_source=zh.wikipedia.org&utm_campaign=api&utm_content=thumbnail",
                },
              },
            },
          },
        });
      },
    },
  );
  assert.equal(huashanRes.statusCode, 200);
  if (huashanRes.statusCode === 200) {
    assert.equal(huashanRes.body.provider, "wikimedia");
    assert.equal(huashanRes.body.requiresGoogleAttribution, false);
    assert.match(huashanRes.body.url, /^https:\/\/thumb\.wikimedia\.org\/wikipedia\/commons\/thumb\/5\/55\/Huashan_1914/);
  }
  assert.match(capturedGeoUrl, /ggsradius=500/);
  assert.match(capturedWikiUA, /^SavvyApp\/1\.0 \(https:\/\/savvy\.app;/);
  assert.equal(
    normalizeWikimediaThumbnailUrl(
      "https://thumb.wikimedia.org/wikipedia/zh/thumb/6/6e/Syntrend_logo.svg/330px-Syntrend_logo.svg.png",
    ),
    null,
    "rendered .svg.png Wikimedia logo thumbnails must be rejected",
  );
});

test("executePlaceMediaProxy proxies allowed HTTPS images with pinned-IP DNS rebinding defense, re-validates up to 2 redirects, and enforces SSRF/MIME/8MiB/rate-limit/auth contracts", async () => {
  assert.equal(PLACE_MEDIA_PROXY_MAX_BYTES, 8 * 1_024 * 1_024);

  // 1. URL syntax & scheme/port/credential rejection -> 400
  const badSyntaxUrls = [
    null,
    "",
    "not-a-url",
    "http://cdninstagram.com/photo.jpg",
    "https://user:pass@cdninstagram.com/photo.jpg",
    "https://cdninstagram.com:8443/photo.jpg",
    "https://cdninstagram.com/photo.jpg\r\nX-Injected: 1",
    `https://cdninstagram.com/${"a".repeat(2_050)}.jpg`,
  ];
  for (const raw of badSyntaxUrls) {
    const res = validateMediaProxyTargetUrl(raw, "https://save-backend-production.up.railway.app");
    assert.equal(res.ok, false, `must reject invalid syntax ${String(raw)}`);
    if (!res.ok) assert.equal(res.statusCode, 400);
  }

  // 2. SSRF host rejection (localhost, trailing dots, private suffixes, IP literals, proxy loops) -> 403
  const forbiddenHosts = [
    "https://localhost/a.jpg",
    "https://localhost./a.jpg",
    "https://printer.local/a.jpg",
    "https://printer.local./a.jpg",
    "https://metadata.internal./a.jpg",
    "https://intranet/a.jpg",
    "https://127.0.0.1/a.jpg",
    "https://127.0.0.1./a.jpg",
    "https://169.254.169.254/latest/meta-data",
    "https://10.0.0.5/internal.jpg",
    "https://8.8.8.8/ip-literal.jpg",
    "https://[::1]/a.jpg",
    "https://[::ffff:127.0.0.1]/a.jpg",
    "https://save-backend-production.up.railway.app/v0/places/media?url=https://cdn.example/a.jpg",
    "https://save-backend-production.up.railway.app//v0//places//media?url=https://cdn.example/a.jpg",
    "https://save-backend-production.up.railway.app/v0/places/photo?ref=places/a/photos/b",
    "https://save-backend-production.up.railway.app/%76%30/places/media?url=https://cdn.example/a.jpg",
  ];
  for (const bad of forbiddenHosts) {
    const reqUrl = new URL(`https://api.savvy.example/v0/places/media?url=${encodeURIComponent(bad)}`);
    const res = await executePlaceMediaProxy(reqUrl, {
      publicOrigin: "https://save-backend-production.up.railway.app",
      fetchImpl: async () => {
        throw new Error(`SSRF target must never be fetched: ${bad}`);
      },
    });
    assert.equal(res.statusCode, 403, `SSRF host must return 403: ${bad}`);
  }

  // 3. DNS lookup resolving to private/CGNAT/metadata IP -> 403 before connection
  for (const privateIp of ["127.0.0.1", "10.0.0.1", "169.254.169.254", "100.64.0.1", "::1"]) {
    let attempted = false;
    const res = await executePlaceMediaProxy(
      new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.blocked.example%2Fimg.jpg"),
      {
        lookupImpl: async () => [{ address: privateIp }],
        httpsRequestImpl: () => {
          attempted = true;
          throw new Error("must not dial private IP");
        },
      },
    );
    assert.equal(res.statusCode, 403, `private DNS result ${privateIp} must return 403`);
    assert.equal(attempted, false);
  }

  // 4. Pinned-IP HTTPS fetch + 2 valid redirects (each hop pinned, DNS rebinding blocked, Wikimedia/social headers sent)
  const fakeJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0xff, 0xd9]);
  const lookupsByHost = new Map<string, number>();
  const dialedHops: Array<{
    host: string;
    servername: string | undefined;
    pinnedIp: string | undefined;
    allPinned: Array<{ address: string; family: number }> | undefined;
    userAgent: string | undefined;
    accept: string | undefined;
  }> = [];

  const pinnedRes = await executePlaceMediaProxy(
    new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdninstagram.com%2Fp%2F1.jpg"),
    {
      lookupImpl: async (hostname) => {
        const count = (lookupsByHost.get(hostname) ?? 0) + 1;
        lookupsByHost.set(hostname, count);
        // Simulate DNS rebinding on any second lookup for the same host.
        if (count > 1) return [{ address: "127.0.0.1" }];
        if (hostname === "cdninstagram.com") return [{ address: "157.240.1.1" }];
        if (hostname === "scontent.fbcdn.net") return [{ address: "157.240.1.2" }];
        if (hostname === "thumb.wikimedia.org") return [{ address: "208.80.154.240" }];
        return [];
      },
      httpsRequestImpl: (reqOptions, callback) => {
        let singleIp: string | undefined;
        let allIps: Array<{ address: string; family: number }> | undefined;
        assert.equal(reqOptions.agent, false);
        reqOptions.lookup!(String(reqOptions.hostname), { all: false }, (_err, address) => {
          singleIp = typeof address === "string" ? address : undefined;
        });
        reqOptions.lookup!(String(reqOptions.hostname), { all: true }, (_err, addresses) => {
          allIps = Array.isArray(addresses) ? addresses : undefined;
        });
        const hdrs = (reqOptions.headers ?? {}) as Record<string, string | undefined>;
        dialedHops.push({
          host: String(reqOptions.hostname),
          servername: reqOptions.servername,
          pinnedIp: singleIp,
          allPinned: allIps,
          userAgent: hdrs["User-Agent"],
          accept: hdrs.Accept,
        });

        const req = new EventEmitter() as ClientRequest;
        req.destroy = () => req;
        req.end = (() => {
          queueMicrotask(() => {
            const res = new EventEmitter() as IncomingMessage;
            res.destroy = () => res;
            if (reqOptions.hostname === "cdninstagram.com") {
              res.statusCode = 302;
              res.headers = { location: "https://scontent.fbcdn.net/v/photo.jpg" };
              callback(res);
              return;
            }
            if (reqOptions.hostname === "scontent.fbcdn.net") {
              res.statusCode = 307;
              res.headers = { location: "https://thumb.wikimedia.org/wikipedia/commons/spot.jpg" };
              callback(res);
              return;
            }
            res.statusCode = 200;
            res.headers = { "content-type": "image/jpeg; charset=binary", "content-length": String(fakeJpeg.byteLength) };
            callback(res);
            res.emit("data", fakeJpeg);
            res.emit("end");
          });
          return req;
        }) as ClientRequest["end"];
        return req;
      },
    },
  );

  assert.equal(pinnedRes.statusCode, 200);
  if (pinnedRes.statusCode === 200) {
    assert.equal(pinnedRes.contentType, "image/jpeg");
    assert.deepEqual(pinnedRes.bytes, fakeJpeg);
  }
  assert.equal(dialedHops.length, 3);
  assert.deepEqual(
    dialedHops.map((h) => [h.host, h.servername, h.pinnedIp]),
    [
      ["cdninstagram.com", "cdninstagram.com", "157.240.1.1"],
      ["scontent.fbcdn.net", "scontent.fbcdn.net", "157.240.1.2"],
      ["thumb.wikimedia.org", "thumb.wikimedia.org", "208.80.154.240"],
    ],
  );
  assert.equal(lookupsByHost.get("cdninstagram.com"), 1);
  assert.equal(lookupsByHost.get("scontent.fbcdn.net"), 1);
  assert.equal(lookupsByHost.get("thumb.wikimedia.org"), 1);
  assert.match(dialedHops[0]!.userAgent ?? "", /^SavvyApp\/1\.0 \(https:\/\/savvy\.app;/);
  assert.equal(dialedHops[0]!.accept, "image/avif,image/webp,image/jpeg,image/png,image/*;q=0.8");

  // 5. Redirect to private IP / localhost / 3rd redirect -> rejected (403 for SSRF redirect, 502 for >2 redirects)
  for (const badRedirect of [
    "https://127.0.0.1/secret.jpg",
    "https://localhost./secret.jpg",
    "http://cdninstagram.com/downgrade.jpg",
    "https://rebind-hop.example/secret.jpg",
  ]) {
    const res = await executePlaceMediaProxy(
      new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Flh3.googleusercontent.com%2Fp%2F1"),
      {
        lookupImpl: async (host) => (host === "rebind-hop.example" ? [{ address: "169.254.169.254" }] : [{ address: "142.250.1.1" }]),
        fetchImpl: async () => new Response(null, { status: 302, headers: { location: badRedirect } }),
      },
    );
    assert.equal(res.statusCode, 403, `SSRF redirect ${badRedirect} must return 403`);
  }

  const tooManyRedirects = await executePlaceMediaProxy(
    new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.example%2Fhop0"),
    {
      lookupImpl: async () => [{ address: "93.184.216.34" }],
      fetchImpl: async (input) => {
        const idx = Number(String(input).slice(-1)) + 1;
        return new Response(null, { status: 302, headers: { location: `https://cdn.example/hop${idx}` } });
      },
    },
  );
  assert.equal(tooManyRedirects.statusCode, 502, "more than 2 redirects must fail with 502");

  // 6. Strict image-only Content-Type: reject image/svg+xml, text/html, application/json -> 415 (and cancel stream)
  for (const disallowedMime of ["image/svg+xml", "text/html; charset=utf-8", "application/json", ""]) {
    let bodyCancelled = false;
    const res = await executePlaceMediaProxy(
      new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.example%2Ffile"),
      {
        lookupImpl: async () => [{ address: "93.184.216.34" }],
        fetchImpl: async () => {
          const stream = new ReadableStream({
            start(controller) {
              controller.enqueue(new TextEncoder().encode("<svg></svg>"));
            },
            cancel() {
              bodyCancelled = true;
            },
          });
          return new Response(stream, {
            status: 200,
            headers: disallowedMime ? { "content-type": disallowedMime } : {},
          });
        },
      },
    );
    assert.equal(res.statusCode, 415, `non-image MIME "${disallowedMime}" must return 415`);
    assert.equal(bodyCancelled, true, `stream for disallowed MIME "${disallowedMime}" must be cancelled`);
  }

  // 7. Streaming > 8 MiB cap (and declared Content-Length > cap) -> 413 and abort stream immediately
  let oversizedDestroyed = false;
  const oversizedPinned = await executePlaceMediaProxy(
    new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.example%2Fhuge.png"),
    {
      maxBytes: 1_024,
      lookupImpl: async () => [{ address: "93.184.216.34" }],
      httpsRequestImpl: (_opts, callback) => {
        const req = new EventEmitter() as ClientRequest;
        req.destroy = () => req;
        req.end = (() => {
          queueMicrotask(() => {
            const res = new EventEmitter() as IncomingMessage;
            res.statusCode = 200;
            res.headers = { "content-type": "image/png" };
            res.destroy = () => {
              oversizedDestroyed = true;
              return res;
            };
            callback(res);
            res.emit("data", Buffer.alloc(600, 1));
            res.emit("data", Buffer.alloc(600, 2));
          });
          return req;
        }) as ClientRequest["end"];
        return req;
      },
    },
  );
  assert.equal(oversizedPinned.statusCode, 413);
  assert.equal(oversizedDestroyed, true, "oversized pinned media stream must be destroyed immediately");

  // 8. Rate limiter 429
  const limiter = createPlacePhotoProxyRateLimiter(1, 60_000, () => 10_000);
  const firstOk = await executePlaceMediaProxy(
    new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.example%2Fok.webp"),
    {
      lookupImpl: async () => [{ address: "93.184.216.34" }],
      consumeQuota: () => limiter.consume("user-cn"),
      fetchImpl: async () => new Response(fakeJpeg, { status: 200, headers: { "content-type": "image/webp" } }),
    },
  );
  assert.equal(firstOk.statusCode, 200);
  const secondLimited = await executePlaceMediaProxy(
    new URL("https://api.savvy.example/v0/places/media?url=https%3A%2F%2Fcdn.example%2Fok.webp"),
    {
      lookupImpl: async () => [{ address: "93.184.216.34" }],
      consumeQuota: () => limiter.consume("user-cn"),
      fetchImpl: async () => new Response(fakeJpeg, { status: 200, headers: { "content-type": "image/webp" } }),
    },
  );
  assert.equal(secondLimited.statusCode, 429);

  // 9. server.ts wiring contract: /v0/places/media runs strictly after resolveUserId(request)
  // and emits Cache-Control: public, max-age=86400, stale-while-revalidate=604800 + X-Content-Type-Options: nosniff.
  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIndex = serverSource.indexOf("const userId = await resolveUserId(request);");
  const mediaRouteIndex = serverSource.indexOf('resource === "places" && id === "media"');
  assert.ok(authIndex > 0 && mediaRouteIndex > authIndex, "/v0/places/media must be gated behind resolveUserId(request)");
  assert.match(serverSource, /handlePlaceMediaProxy\(request, response, url, userId\)/);
  assert.match(serverSource, /"Cache-Control": "public, max-age=86400, stale-while-revalidate=604800"/);
  assert.match(serverSource, /"X-Content-Type-Options": "nosniff"/);
});

test("Apple Maps native POI: deduplicates address prefix, sends pageSize=10 + displayName + DISTANCE ranking, and recovers legacy match at index >= 3", async () => {
  assert.equal(
    buildAddressQualifiedQuery("阜杭豆漿", "阜杭豆漿, 100台灣台北市中正區忠孝東路一段108號"),
    "阜杭豆漿 100台灣台北市中正區忠孝東路一段108號",
  );
  assert.equal(buildAddressQualifiedQuery("Starbucks", "Starbucks"), "Starbucks");
  assert.equal(classifyCandidateNameMatch("鼎泰豐 信義本店", "鼎泰豐"), "strong");
  assert.equal(classifyCandidateNameMatch("一蘭台北本店", "一蘭拉麵"), "weak");
  assert.equal(classifyCandidateNameMatch("臺北101", "台北101"), "strong");
  assert.equal(classifyCandidateNameMatch("台北101觀景台", "臺北101"), "strong");
  assert.equal(classifyCandidateNameMatch("Shop B", "Shop A"), "none");
  assert.equal(classifyCandidateNameMatch("星巴克咖啡", "藍瓶咖啡"), "none");
  assert.equal(classifyCandidateNameMatch("屯京拉麵", "一蘭拉麵"), "none");
  assert.equal(classifyCandidateNameMatch("藍瓶台北店", "星巴克台北店"), "none");
  assert.equal(classifyCandidateNameMatch("Random Rooftop Bar", "Bar"), "none");
  assert.equal(classifyCandidateNameMatch("Starbucks Cafe", "Cafe"), "none");
  assert.equal(classifyCandidateNameMatch("藍瓶咖啡", "咖啡"), "none");
  assert.equal(classifyCandidateNameMatch("Starbucks (West Branch)", "Starbucks (East Branch)"), "weak");
  assert.equal(classifyCandidateNameMatch("鼎泰豐 (板橋店)", "鼎泰豐 (信義店)"), "weak");
  assert.equal(classifyCandidateNameMatch("Starbucks (Xinyi)", "Starbucks"), "strong");
  assert.equal(classifyCandidateNameMatch("Starbucks (Xinyi Branch)", "Starbucks (Xinyi)"), "strong");

  // 1. Apple Maps POI with duplicated name prefix in MKPlacemark.title -> clean pass 1, DISTANCE-ranked pass 2.
  const seenV1: Array<{ body: Record<string, unknown>; fieldMask: string | null }> = [];
  const applePoiRes = await executePlacePhotoResolve(
    {
      name: "鼎泰豐",
      address: "鼎泰豐, 110台灣台北市信義區市府路45號",
      latitude: 25.0339,
      longitude: 121.5645,
      locationProvider: "apple_maps",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input, init) => {
        const url = String(input);
        if (url.includes("places:searchText")) {
          const body = JSON.parse(String(init?.body ?? "{}")) as Record<string, unknown>;
          const headers = new Headers(init?.headers);
          seenV1.push({ body, fieldMask: headers.get("x-goog-fieldmask") });
          if (seenV1.length === 1) {
            return Response.json({ places: [] });
          }
          return Response.json({
            places: [
              {
                id: "ChIJ_dtf_101",
                displayName: { text: "鼎泰豐 101店" },
                location: { latitude: 25.034, longitude: 121.5646 },
                photos: [{ name: "places/ChIJ_dtf_101/photos/dtf_photo_01" }],
              },
            ],
          });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(applePoiRes.statusCode, 200);
  assert.equal(seenV1.length, 2);
  assert.equal(seenV1[0]?.body.textQuery, "鼎泰豐 110台灣台北市信義區市府路45號");
  assert.equal(seenV1[0]?.body.pageSize, 10);
  assert.match(seenV1[0]?.fieldMask ?? "", /places\.displayName/);
  assert.equal(seenV1[1]?.body.textQuery, "鼎泰豐");
  assert.equal(seenV1[1]?.body.rankPreference, "DISTANCE");

  // 2. Legacy textsearch returns 7 results where indices 0..5 are distant/no-photo and index 6 is within 300m.
  const legacyDeepMatch = await executePlacePhotoResolve(
    {
      name: "Starbucks",
      latitude: 25.0418,
      longitude: 121.5435,
      locationProvider: "apple_maps",
    },
    {
      publicOrigin: "https://api.savvy.example",
      env: { GOOGLE_PLACES_API_KEY: "google-key" },
      fetchImpl: async (input) => {
        const url = String(input);
        if (url.includes("places:searchText")) {
          return new Response("forbidden", { status: 403 });
        }
        if (url.includes("textsearch/json")) {
          return Response.json({
            status: "OK",
            results: [
              ...Array.from({ length: 6 }, (_, i) => ({
                place_id: `ChIJ_far_${i}`,
                name: `Starbucks Far ${i}`,
                geometry: { location: { lat: 25.08 + i * 0.01, lng: 121.55 } },
                photos: [{ photo_reference: `AZose0FarPhotoToken000${i}` }],
              })),
              {
                place_id: "ChIJ_target_idx6",
                name: "Starbucks SOGO",
                geometry: { location: { lat: 25.0419, lng: 121.5436 } },
                photos: [{ photo_reference: "AZose0TargetIdx6Photo99" }],
              },
            ],
          });
        }
        if (url.includes("details/json")) {
          return Response.json({
            status: "OK",
            result: {
              photos: [
                { photo_reference: "AZose0TargetIdx6Photo99" },
                { photo_reference: "AZose0TargetIdx6Photo98" },
              ],
            },
          });
        }
        throw new Error(`Unexpected URL: ${url}`);
      },
    },
  );
  assert.equal(legacyDeepMatch.statusCode, 200);
  if (legacyDeepMatch.statusCode === 200) {
    assert.match(legacyDeepMatch.body.url, /AZose0TargetIdx6Photo99/);
    assert.equal(legacyDeepMatch.body.photoUrls.length, 2);
  }
});

test("name-aware selectBestCandidate: prefers matching name over closer unrelated shop, allows 300-600m only for strong match, rejects >300m mismatch and >600m branch", async () => {
  const cases: Array<{
    label: string;
    requestName: string;
    places: Array<{ id: string; displayName: string; lat: number; lng: number; photo: string }>;
    expectedStatus: 200 | 404;
    expectedPhotoSubstr?: string;
  }> = [
    {
      label: "prefers matching name at 120m over unrelated shop at 20m",
      requestName: "藍瓶咖啡",
      places: [
        { id: "ChIJ_unrelated", displayName: "全家便利商店", lat: 25.03395, lng: 121.56455, photo: "wrong_neighbor" },
        { id: "ChIJ_matched", displayName: "藍瓶咖啡 信義店", lat: 25.035, lng: 121.5645, photo: "blue_bottle_photo" },
      ],
      expectedStatus: 200,
      expectedPhotoSubstr: "blue_bottle_photo",
    },
    {
      label: "allows 450m large park/mall when displayName strongly matches",
      requestName: "松山文創園區",
      places: [
        { id: "ChIJ_songshan", displayName: "松山文創園區", lat: 25.0379, lng: 121.5645, photo: "songshan_park" },
      ],
      expectedStatus: 200,
      expectedPhotoSubstr: "songshan_park",
    },
    {
      label: "normalizes 臺->台 for 450m landmark strong match",
      requestName: "臺北101",
      places: [
        { id: "ChIJ_tp101", displayName: "台北101觀景台", lat: 25.0379, lng: 121.5645, photo: "taipei_101_obs" },
      ],
      expectedStatus: 200,
      expectedPhotoSubstr: "taipei_101_obs",
    },
    {
      label: "rejects generic Latin venue noun 'Bar' at 450m (>300m)",
      requestName: "Bar",
      places: [
        { id: "ChIJ_rooftop_bar", displayName: "Random Rooftop Bar", lat: 25.0379, lng: 121.5645, photo: "wrong_bar" },
      ],
      expectedStatus: 404,
    },
    {
      label: "rejects unrelated shop at 380m (>300m)",
      requestName: "松山文創園區",
      places: [
        { id: "ChIJ_other", displayName: "台北大巨蛋", lat: 25.0373, lng: 121.5645, photo: "wrong_venue" },
      ],
      expectedStatus: 404,
    },
    {
      label: "rejects even strong-matching distant branch at 850m (>600m)",
      requestName: "鼎泰豐",
      places: [
        { id: "ChIJ_far_branch", displayName: "鼎泰豐", lat: 25.0415, lng: 121.5645, photo: "distant_branch" },
      ],
      expectedStatus: 404,
    },
  ];

  for (const tc of cases) {
    const res = await executePlacePhotoResolve(
      { name: tc.requestName, latitude: 25.0339, longitude: 121.5645, locationProvider: "apple_maps" },
      {
        publicOrigin: "https://api.savvy.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: async (input) => {
          const url = String(input);
          if (url.includes("places:searchText")) {
            return Response.json({
              places: tc.places.map((p) => ({
                id: p.id,
                displayName: { text: p.displayName },
                location: { latitude: p.lat, longitude: p.lng },
                photos: [{ name: `places/${p.id}/photos/${p.photo}` }],
              })),
            });
          }
          if (url.includes("places:searchNearby")) {
            return Response.json({ places: [] });
          }
          return Response.json({ status: "ZERO_RESULTS", results: [] });
        },
      },
    );
    assert.equal(res.statusCode, tc.expectedStatus, tc.label);
    if (tc.expectedStatus === 200 && res.statusCode === 200 && tc.expectedPhotoSubstr) {
      assert.match(res.body.url, new RegExp(tc.expectedPhotoSubstr), tc.label);
    }
  }
});

test("places:searchNearby fallback invariant: recovers named/rooftop cross-script Apple POI while rejecting competing multi-tenant shops within 35m", async () => {
  const cases: Array<{
    label: string;
    requestName: string;
    nearbyPlaces: Array<{ id: string; displayName: string; lat: number; lng: number; photo?: string }>;
    expectedStatus: 200 | 404;
    expectedPhotoSubstr?: string;
  }> = [
    {
      label: "accepts name-matched POI within 60m",
      requestName: "一蘭拉麵",
      nearbyPlaces: [
        { id: "ChIJ_neighbor", displayName: "7-ELEVEN", lat: 25.03391, lng: 121.56451, photo: "seven_eleven" },
        { id: "ChIJ_ichiran", displayName: "一蘭 台灣台北本店", lat: 25.0343, lng: 121.5645, photo: "ichiran_ramen" },
      ],
      expectedStatus: 200,
      expectedPhotoSubstr: "ichiran_ramen",
    },
    {
      label: "accepts cross-script rooftop match (<=25m) when sole POI within 35m",
      requestName: "星巴克",
      nearbyPlaces: [
        { id: "ChIJ_sbux", displayName: "Starbucks", lat: 25.03398, lng: 121.56452, photo: "starbucks_rooftop" },
        { id: "ChIJ_farther", displayName: "Other Shop", lat: 25.03435, lng: 121.5645, photo: "other_50m" },
      ],
      expectedStatus: 200,
      expectedPhotoSubstr: "starbucks_rooftop",
    },
    {
      label: "REJECTS competing multi-tenant shop within 35m when names do not match",
      requestName: "星巴克",
      nearbyPlaces: [
        { id: "ChIJ_shopA", displayName: "Shop A", lat: 25.03392, lng: 121.56451, photo: "shop_a_photo" },
        { id: "ChIJ_shopB", displayName: "Shop B", lat: 25.03405, lng: 121.56455, photo: "shop_b_photo" },
      ],
      expectedStatus: 404,
    },
    {
      label: "REJECTS neighboring cafe sharing only generic CJK noun 咖啡 at 45m",
      requestName: "藍瓶咖啡",
      nearbyPlaces: [
        { id: "ChIJ_sbux_cafe", displayName: "星巴克咖啡", lat: 25.0343, lng: 121.5645, photo: "wrong_cafe" },
      ],
      expectedStatus: 404,
    },
    {
      label: "REJECTS sole mismatched POI at 30m (>25m rooftop limit)",
      requestName: "星巴克",
      nearbyPlaces: [
        { id: "ChIJ_30m", displayName: "Random Bakery", lat: 25.03417, lng: 121.5645, photo: "bakery_30m" },
      ],
      expectedStatus: 404,
    },
  ];

  for (const tc of cases) {
    let sawNearbyRestriction = false;
    const res = await executePlacePhotoResolve(
      { name: tc.requestName, latitude: 25.0339, longitude: 121.5645, locationProvider: "apple_maps" },
      {
        publicOrigin: "https://api.savvy.example",
        env: { GOOGLE_PLACES_API_KEY: "google-key" },
        fetchImpl: async (input, init) => {
          const url = String(input);
          if (url.includes("places:searchText")) {
            return Response.json({ places: [] });
          }
          if (url.includes("textsearch/json")) {
            return Response.json({ status: "ZERO_RESULTS", results: [] });
          }
          if (url.includes("places:searchNearby")) {
            const body = JSON.parse(String(init?.body ?? "{}")) as {
              rankPreference?: string;
              locationRestriction?: { circle?: { radius?: number } };
            };
            sawNearbyRestriction =
              body.rankPreference === "DISTANCE" && body.locationRestriction?.circle?.radius === 60;
            return Response.json({
              places: tc.nearbyPlaces.map((p) => ({
                id: p.id,
                displayName: { text: p.displayName },
                location: { latitude: p.lat, longitude: p.lng },
                photos: p.photo ? [{ name: `places/${p.id}/photos/${p.photo}` }] : [],
              })),
            });
          }
          throw new Error(`Unexpected URL: ${url}`);
        },
      },
    );
    assert.equal(sawNearbyRestriction, true, `${tc.label}: must send tight 60m DISTANCE searchNearby`);
    assert.equal(res.statusCode, tc.expectedStatus, tc.label);
    if (tc.expectedStatus === 200 && res.statusCode === 200 && tc.expectedPhotoSubstr) {
      assert.match(res.body.url, new RegExp(tc.expectedPhotoSubstr), tc.label);
    }
  }
});

test("AMap upstream errors do not negative-cache 404, and /v5/place/around converts WGS-84 near coords to GCJ-02 and recovers Mainland China POIs", async () => {
  const cache = new PlacePhotoResolveCache();
  let calls = 0;
  let capturedAroundLocation: string | null = null;

  // 1. First request hits AMap HTTP 500 -> must NOT negative-cache 404; retry recovers via /v5/place/around with GCJ-02 location.
  const fetchImpl: typeof fetch = async (input) => {
    calls += 1;
    const url = new URL(String(input));
    if (calls === 1) {
      return new Response("amap error", { status: 500 });
    }
    if (url.pathname.endsWith("/v5/place/text")) {
      return Response.json({ status: "1", info: "OK", pois: [] });
    }
    if (url.pathname.endsWith("/v5/place/around")) {
      capturedAroundLocation = url.searchParams.get("location");
      return Response.json({
        status: "1",
        info: "OK",
        pois: [
          {
            id: "B00155AROUND",
            name: "蘭心餐廳",
            location: "121.464405,31.219209",
            photos: [{ url: "http://store.is.autonavi.com/showpic/around-recovered.jpg" }],
          },
        ],
      });
    }
    throw new Error(`Unexpected URL: ${url.href}`);
  };

  const failed = await executePlacePhotoResolve(
    { name: "蘭心餐廳", latitude: 31.22112, longitude: 121.45984, coordinateSystem: "WGS84" },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl,
      cache,
    },
  );
  assert.equal(failed.statusCode, 404);
  assert.equal(cache.size, 0, "AMap upstream errors must NEVER be negative-cached");

  const recovered = await executePlacePhotoResolve(
    { name: "蘭心餐廳", latitude: 31.22112, longitude: 121.45984, coordinateSystem: "WGS84" },
    {
      publicOrigin: "https://api.savvy.example",
      env: { AMAP_USAGE_AUTHORIZED: "true", AMAP_WEB_SERVICE_KEY: "amap-key" },
      fetchImpl,
      cache,
    },
  );
  assert.equal(recovered.statusCode, 200);
  const aroundLocation = capturedAroundLocation as string | null;
  assert.ok(aroundLocation, "must pass location to /v5/place/around");
  const [aroundLng, aroundLat] = aroundLocation.split(",").map(Number);
  assert.ok(
    Math.abs((aroundLat ?? 0) - 31.219209) < 0.0005 && Math.abs((aroundLng ?? 0) - 121.464405) < 0.0005,
    `expected GCJ-02 location on domestic /v5/place/around, got ${capturedAroundLocation}`,
  );
  if (recovered.statusCode === 200) {
    assert.equal(recovered.body.provider, "amap");
    assert.equal(recovered.body.url, "https://store.is.autonavi.com/showpic/around-recovered.jpg");
  }
  assert.equal(cache.size, 1);
});
