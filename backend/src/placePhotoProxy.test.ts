import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  clampPhotoMaxWidth,
  createPlacePhotoProxyRateLimiter,
  createPlacePhotoResolveRateLimiter,
  executePlacePhotoProxy,
  executePlacePhotoResolve,
  isInsideMainlandChinaCoords,
  isValidGooglePhotoRef,
  PLACE_PHOTO_MAX_WIDTH,
  PLACE_PHOTO_MIN_WIDTH,
  PlacePhotoResolveCache,
  resolvePublicApiOrigin,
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

test("property: isValidGooglePhotoRef rejects path traversal, query injection, SSRF URLs, and arbitrary strings across 100 adversarial inputs", () => {
  const validRefs = [
    "places/ChIJN1t_tDeuEmsRUsoyG83frY4/photos/AUGGfZk123_abc-DEF",
    "places/abc123/photos/photo_01-AZ",
  ];
  for (const ref of validRefs) {
    assert.equal(isValidGooglePhotoRef(ref), true, `expected valid ref: ${ref}`);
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
    "places/ChIJ123/photos/" + "a".repeat(401),
  ];
  for (const bad of adversarial) {
    assert.equal(isValidGooglePhotoRef(bad), false, `must reject adversarial ref: ${bad}`);
  }

  const rng = mulberry32(20261203);
  const badChars = ["/", ".", "?", "#", "&", "@", ":", "%", " ", "\\", "\n"];
  for (let i = 0; i < 100; i += 1) {
    const ch = badChars[Math.floor(rng() * badChars.length)]!;
    const injected = `places/ChIJ${i}/photos/abc${ch}def`;
    assert.equal(isValidGooglePhotoRef(injected), false, `must reject injected char ${JSON.stringify(ch)}`);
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

test("isInsideMainlandChinaCoords separates Shanghai/Beijing from Taipei/Hong Kong/Macau/Tokyo", () => {
  assert.equal(isInsideMainlandChinaCoords(31.2359, 121.4867), true); // Shanghai
  assert.equal(isInsideMainlandChinaCoords(39.9042, 116.4074), true); // Beijing
  assert.equal(isInsideMainlandChinaCoords(25.0442, 121.5248), false); // Taipei
  assert.equal(isInsideMainlandChinaCoords(22.28, 114.16), false); // Hong Kong
  assert.equal(isInsideMainlandChinaCoords(22.2, 113.54), false); // Macau
  assert.equal(isInsideMainlandChinaCoords(35.6762, 139.6503), false); // Tokyo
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

test("resolvePublicApiOrigin sanitizes host headers and server.ts wires both photo routes behind auth", async () => {
  assert.equal(
    resolvePublicApiOrigin({ host: "wanderly-api-production.up.railway.app", "x-forwarded-proto": "https" }, {}),
    "https://wanderly-api-production.up.railway.app",
  );
  assert.equal(resolvePublicApiOrigin({ host: "localhost:3000" }, {}), "http://localhost:3000");
  assert.equal(
    resolvePublicApiOrigin({ host: "evil.com/path@hack" }, {}),
    "https://wanderly-api-production.up.railway.app",
  );

  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIndex = serverSource.indexOf("const userId = await resolveUserId(request);");
  const resolveRoute = serverSource.indexOf('id === "photos" && segments[2] === "resolve"');
  const proxyRoute = serverSource.indexOf('id === "photo" && segments.length === 2');
  const placesFallback = serverSource.indexOf('if (resource === "places")');
  assert.ok(authIndex > 0 && resolveRoute > authIndex && proxyRoute > authIndex);
  assert.ok(placesFallback < 0 || (resolveRoute < placesFallback && proxyRoute < placesFallback));
});
