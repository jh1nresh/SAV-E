import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  buildEntityListUrl,
  createGoogleMapsListImportRateLimiter,
  executeGoogleMapsListImport,
  extractGoogleMapsListId,
  GOOGLE_MAPS_LIST_MAX_ENTRIES,
  parseGoogleMapsEntityListPayload,
  parseTrustedGoogleMapsUrl,
} from "./googleMapsListImport.js";

function makeEntityListPayload(
  listId: string,
  title: string,
  entries: Array<{ name: string; address: string; lat: number; lng: number; ids?: [string, string] }>,
  totalOverride?: number,
): string {
  const rows = entries.map((e) => [
    null,
    [null, null, null, null, e.address, [null, null, e.lat, e.lng], e.ids ?? []],
    e.name,
  ]);
  const list = new Array(13).fill(null);
  list[0] = [listId];
  list[4] = title;
  list[8] = rows;
  list[12] = totalOverride ?? entries.length;
  return `)]}'\n${JSON.stringify([list])}`;
}

test("short-link redirect (maps.app.goo.gl) expands safely, fetches entitylist/getlist without cookies, and parses places", async () => {
  const listId = "abcDEF1234567890_list";
  const seenRequests: Array<{ url: string; headers: HeadersInit | undefined; redirect: RequestRedirect | undefined }> = [];

  const res = await executeGoogleMapsListImport(
    { url: "https://maps.app.goo.gl/ShortListCode123" },
    {
      fetchImpl: async (input, init) => {
        const url = String(input);
        seenRequests.push({ url, headers: init?.headers, redirect: init?.redirect });
        if (url === "https://maps.app.goo.gl/ShortListCode123") {
          return new Response(null, {
            status: 302,
            headers: { location: `https://www.google.com/maps/placelists/list/${listId}?g_st=ic` },
          });
        }
        if (url === buildEntityListUrl(listId).toString()) {
          return new Response(
            makeEntityListPayload(listId, "台北必吃清單", [
              {
                name: "興波咖啡",
                address: "台北市中正區忠孝東路二段27號",
                lat: 25.0439,
                lng: 121.5294,
                ids: ["0x3442a97", "0x123456"],
              },
              {
                name: "阿仁炒飯",
                address: "台北市大安區復興南路二段",
                lat: 25.0261,
                lng: 121.5433,
              },
            ]),
            { status: 200, headers: { "content-type": "application/json; charset=utf-8" } },
          );
        }
        return new Response("unexpected", { status: 404 });
      },
    },
  );

  assert.equal(res.statusCode, 200);
  assert.equal(seenRequests.length, 2);
  assert.equal(seenRequests[0]!.redirect, "manual");
  assert.equal(seenRequests[1]!.redirect, "error");
  // Ensure no Cookie header is ever forwarded
  for (const req of seenRequests) {
    const hdrs = new Headers(req.headers);
    assert.equal(hdrs.get("cookie"), null);
  }

  if (res.statusCode === 200) {
    assert.equal(res.body.title, "台北必吃清單");
    assert.equal(res.body.totalCount, 2);
    assert.equal(res.body.places.length, 2);
    assert.equal(res.body.places[0]!.name, "興波咖啡");
    assert.equal(res.body.places[0]!.placeKey, "0x3442a97:0x123456");
    assert.equal(res.body.places[1]!.latitude, 25.0261);
  }
});

test("full list URLs (placelists & /maps/@/data=...!11m1!2s) skip redirect hops and parse up to 500 entries", async () => {
  const listId = "DataListID_9876543210";
  const fullUrl = `https://www.google.com/maps/@/data=!3m1!4b1!4m3!11m2!1sfoo!2s${listId}!5e0`;
  const dataUrl = `https://www.google.com/maps/@/data=!4m2!11m1!2s${listId}`;
  assert.equal(extractGoogleMapsListId(parseTrustedGoogleMapsUrl(dataUrl)), listId);
  assert.equal(
    extractGoogleMapsListId(parseTrustedGoogleMapsUrl(`https://maps.google.com/maps/placelists/list/${listId}/`)),
    listId,
  );
  assert.equal(extractGoogleMapsListId(parseTrustedGoogleMapsUrl(fullUrl)), null);

  const entries = Array.from({ length: 505 }, (_, i) => ({
    name: `Venue ${i + 1}`,
    address: `Road ${i + 1}, Taipei`,
    lat: 25.0 + i * 0.0001,
    lng: 121.5 + i * 0.0001,
    ids: [`0x1`, `0x${i + 1}`] as [string, string],
  }));

  let fetchCount = 0;
  const res = await executeGoogleMapsListImport(
    { url: dataUrl },
    {
      fetchImpl: async () => {
        fetchCount += 1;
        return new Response(makeEntityListPayload(listId, "Big Taipei List", entries, 505), { status: 200 });
      },
    },
  );
  assert.equal(fetchCount, 1);
  assert.equal(res.statusCode, 200);
  if (res.statusCode === 200) {
    assert.equal(res.body.places.length, GOOGLE_MAPS_LIST_MAX_ENTRIES);
    assert.equal(res.body.totalCount, 505);
  }
});

test("SSRF guard rejects non-Google hosts, http://, credentials, custom ports, and untrusted redirect targets", async () => {
  for (const badUrl of [
    "http://www.google.com/maps/placelists/list/abcDEF1234567890",
    "https://evil.example.com/maps/placelists/list/abcDEF1234567890",
    "https://169.254.169.254/latest/meta-data/",
    "https://127.0.0.1/maps/placelists/list/abcDEF1234567890",
    "https://google.com.evil.com/maps/placelists/list/abcDEF1234567890",
    "https://user:pass@www.google.com/maps/placelists/list/abcDEF1234567890",
    "https://www.google.com:8443/maps/placelists/list/abcDEF1234567890",
    "not-a-url",
  ]) {
    const res = await executeGoogleMapsListImport(
      { url: badUrl },
      { fetchImpl: async () => assert.fail(`fetch must NOT be called for ${badUrl}`) },
    );
    assert.equal(res.statusCode, 400, `Expected 400 for ${badUrl}`);
  }

  // Redirect from trusted maps.app.goo.gl -> untrusted internal/external host MUST be blocked (400)!
  const ssrfRedirect = await executeGoogleMapsListImport(
    { url: "https://maps.app.goo.gl/EvilRedirect123" },
    {
      fetchImpl: async () =>
        new Response(null, {
          status: 302,
          headers: { location: "http://169.254.169.254/latest/meta-data/" },
        }),
    },
  );
  assert.equal(ssrfRedirect.statusCode, 400);
});

test("private, empty, mismatched-ID, or malformed Google Maps list payloads fail closed with 422 and enforce rate limits", async () => {
  const listId = "PrivateList_1234567890";
  const url = `https://www.google.com/maps/placelists/list/${listId}`;

  for (const [label, handler] of [
    ["upstream 403/private", async () => new Response("Forbidden", { status: 403 })],
    ["malformed JSON", async () => new Response(")]}'\n<html>login</html>", { status: 200 })],
    ["mismatched list ID", async () => new Response(makeEntityListPayload("OtherList_9999999999", "Wrong", [{ name: "A", address: "B", lat: 25, lng: 121 }]), { status: 200 })],
    ["empty places", async () => new Response(makeEntityListPayload(listId, "Empty", []), { status: 200 })],
  ] as const) {
    const res = await executeGoogleMapsListImport({ url }, { fetchImpl: handler });
    assert.equal(res.statusCode, 422, `${label}: expected 422`);
  }

  assert.throws(
    () => parseGoogleMapsEntityListPayload(Buffer.from("not-json"), listId),
    /Could not read this Google Maps list/,
  );

  // Rate limiter returns 429 + Retry-After
  const limiter = createGoogleMapsListImportRateLimiter(1, 60_000, () => 1_000_000);
  const ok = await executeGoogleMapsListImport(
    { url },
    {
      consumeQuota: () => limiter.consume("owner-1"),
      fetchImpl: async () =>
        new Response(makeEntityListPayload(listId, "T", [{ name: "Spot", address: "Addr", lat: 25, lng: 121 }]), { status: 200 }),
    },
  );
  const limited = await executeGoogleMapsListImport(
    { url },
    {
      consumeQuota: () => limiter.consume("owner-1"),
      fetchImpl: async () => assert.fail("fetch must not run when rate-limited"),
    },
  );
  assert.equal(ok.statusCode, 200);
  assert.equal(limited.statusCode, 429);
});

test("server.ts registers POST /v0/import/google-maps-list behind resolveUserId, rate limiter, and private no-store headers", async () => {
  const source = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const authIdx = source.indexOf("const userId = await resolveUserId(request)");
  const routeIdx = source.indexOf('resource === "import" && id === "google-maps-list"');
  assert.ok(authIdx > 0 && routeIdx > authIdx, "POST /v0/import/google-maps-list must be behind resolveUserId");
  assert.match(source, /handleGoogleMapsListImport\(request, response, userId\)/);
  const handlerStart = source.indexOf("async function handleGoogleMapsListImport");
  assert.ok(handlerStart > 0);
  const handler = source.slice(handlerStart, handlerStart + 900);
  assert.match(handler, /request\.method !== "POST"/);
  assert.match(handler, /Cache-Control", "private, no-store"/);
  assert.match(handler, /Referrer-Policy", "no-referrer"/);
  assert.match(handler, /GOOGLE_MAPS_LIST_IMPORT_MAX_BODY_BYTES/);
  assert.match(handler, /googleMapsListImportRateLimiter\.consume\(userId\)/);
  assert.match(handler, /Retry-After/);
});
