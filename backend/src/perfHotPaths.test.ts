import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import {
  duplicateCandidateGroups,
  normalizedCaptureURL,
  sameCandidateIdentity,
  supersededCandidateID,
} from "./memoryStorage.js";
import { uniqueClipListItems } from "./clipListSave.js";
import {
  servePublicDiscoveryIndex,
  type PublicDiscoveryIndex,
  type PublicDiscoveryPost,
} from "./publicDiscovery.js";

type Row = Record<string, any>;

function makeRng(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

function bruteForceDuplicateCandidateGroups(rows: Row[], places: Row[] = []): Row[] {
  const pending = new Set(["review", "needs_more_evidence", "source_only"]);
  const identityText = (value: unknown): string =>
    typeof value === "string" ? value.normalize("NFKC").trim().replace(/\s+/g, " ").toLowerCase() : "";
  const sourceURLKey = (row: Row): string | undefined =>
    row.status === "source_only" && !row.place_id && !identityText(row.address)
    && row.latitude == null && row.longitude == null ? normalizedCaptureURL(row.source_url) : undefined;
  const groups: Row[][] = [];
  for (const original of rows) {
    if (supersededCandidateID(original)) continue;
    let row = original;
    if ((row.status === "saved" || row.status === "confirmed") && row.place_id) {
      const place = places.find((item) => item.id === row.place_id);
      if (!place) continue;
      row = { ...row, name: place.name, address: place.address, latitude: place.latitude, longitude: place.longitude };
    }
    const group = groups.find((members) => members.every((other) => sameCandidateIdentity(other, row)
      || (other.status === "source_only" && row.status === "source_only"
        && sourceURLKey(row) !== undefined && sourceURLKey(other) === sourceURLKey(row))));
    if (group) group.push(row);
    else groups.push([row]);
  }
  const matchedPlaces = (group: Row[]) =>
    places.filter((place) => group.every((row) => sameCandidateIdentity(row, { ...place, place_id: place.id })));
  return groups
    .filter((group) => group.some((row) => pending.has(row.status)) && (group.length > 1 || matchedPlaces(group).length === 1))
    .map((group) => ({
      candidate_ids: group.map((row) => row.id),
      pending_candidate_ids: group.filter((row) => pending.has(row.status)).map((row) => row.id),
      saved_place_ids: [...new Set([
        ...group.filter((row) => row.status === "saved" && row.place_id).map((row) => row.place_id),
        ...matchedPlaces(group).map((place) => place.id),
      ])],
      reason: group.some((row) => row.status === "source_only") ? "same_source_clue" : "same_place_identity",
    }));
}

test("duplicateCandidateGroups matches O(N^2) oracle across 100 randomized adversarial trials", () => {
  const rng = makeRng(0x5a771e01);
  const statuses = ["review", "needs_more_evidence", "source_only", "saved", "confirmed", "rejected"];
  const names = ["Din Tai Fung", "  din tai fung  ", "Simple Kaffa", "Instagram Reel", "Onibus Coffee", ""];
  const addrs = ["194 Xinyi Rd, Taipei", "194  xinyi rd, taipei", "27 Zhongxiao E Rd", null];
  const urls = [
    "https://www.instagram.com/reel/abc123/?utm_source=ig_web",
    "https://www.instagram.com/reel/abc123/?igshid=xyz",
    "https://www.threads.net/@chef/post/p99?fbclid=1",
    "not-a-url",
    null,
  ];
  const providerPool = ["ChIJ_A", "ChIJ_B", null];

  for (let trial = 0; trial < 100; trial += 1) {
    const placeCount = 4 + Math.floor(rng() * 8);
    const places: Row[] = Array.from({ length: placeCount }, (_, idx) => ({
      id: `00000000-0000-4000-8000-${String(idx).padStart(12, "0")}`,
      name: names[Math.floor(rng() * 4)]!,
      address: addrs[Math.floor(rng() * 3)]!,
      latitude: 25.03 + Math.floor(rng() * 3) * 0.0005,
      longitude: 121.56 + Math.floor(rng() * 3) * 0.0005,
    }));

    const rowCount = 12 + Math.floor(rng() * 24);
    const rows: Row[] = Array.from({ length: rowCount }, (_, idx) => {
      const status = statuses[Math.floor(rng() * statuses.length)]!;
      const captureIdx = Math.floor(rng() * 6);
      const hasPlaceId = rng() < 0.35;
      const placeId = hasPlaceId
        ? rng() < 0.85
          ? places[Math.floor(rng() * places.length)]!.id
          : "00000000-0000-4000-8000-999999999999"
        : null;
      const hasCoords = status !== "source_only" && rng() < 0.6;
      const providerId = providerPool[Math.floor(rng() * providerPool.length)];
      const evidence: Row[] = [];
      if (providerId) evidence.push({ google_place_id: providerId });
      if (rng() < 0.2) {
        evidence.push({
          semantic_source: {
            name: names[Math.floor(rng() * 3)],
            branch: rng() < 0.5 ? "Xinyi" : null,
            address: addrs[Math.floor(rng() * 2)],
          },
        });
      }
      if (rng() < 0.08) {
        evidence.push({ superseded_by_candidate_id: "11111111-1111-4111-8111-111111111111" });
      }
      return {
        id: `10000000-0000-4000-8000-${String(idx).padStart(12, "0")}`,
        capture_id: rng() < 0.9 ? `20000000-0000-4000-8000-${String(captureIdx).padStart(12, "0")}` : null,
        status,
        place_id: status === "source_only" && rng() < 0.8 ? null : placeId,
        name: names[Math.floor(rng() * names.length)],
        address: status === "source_only" && rng() < 0.8 ? null : addrs[Math.floor(rng() * addrs.length)],
        latitude: hasCoords ? 25.03 + Math.floor(rng() * 4) * 0.0008 : null,
        longitude: hasCoords ? 121.56 + Math.floor(rng() * 4) * 0.0008 : null,
        source_url: urls[Math.floor(rng() * urls.length)],
        evidence,
      };
    });

    const actual = duplicateCandidateGroups(rows, places);
    const expected = bruteForceDuplicateCandidateGroups(rows, places);
    assert.deepStrictEqual(actual, expected, `diverged on trial ${trial}`);
  }
});

test("duplicateCandidateGroups stays linear at 1,000 rows x 500 places", () => {
  const places = Array.from({ length: 500 }, (_, i) => ({
    id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
    name: `Saved Venue ${i}`,
    address: `${i} Zhongxiao E Rd, Taipei`,
    latitude: 25.03 + (i % 50) * 0.001,
    longitude: 121.52 + Math.floor(i / 50) * 0.001,
  }));
  const rows: Row[] = [];
  for (let i = 0; i < 800; i += 1) {
    const base = i % 8 === 0 ? i - 1 : i;
    rows.push({
      id: `10000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
      capture_id: `20000000-0000-4000-8000-${String(i % 200).padStart(12, "0")}`,
      status: i % 3 === 0 ? "review" : "saved",
      place_id: i % 3 !== 0 && i < 450 ? places[i]!.id : null,
      name: `Candidate Venue ${base}`,
      address: `${base} Civic Blvd, Taipei`,
      latitude: 25.04 + (base % 40) * 0.001,
      longitude: 121.53 + Math.floor(base / 40) * 0.001,
      evidence: [],
    });
  }
  for (let i = 0; i < 200; i += 1) {
    rows.push({
      id: `30000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
      capture_id: `40000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
      status: "source_only",
      place_id: null,
      name: "Instagram Reel",
      address: null,
      latitude: null,
      longitude: null,
      source_url: `https://www.instagram.com/reel/code_${i % 100}/?utm_source=ig_web`,
      evidence: [],
    });
  }
  const t0 = performance.now();
  const result = duplicateCandidateGroups(rows, places);
  const elapsed = performance.now() - t0;
  assert.ok(result.length > 100);
  assert.ok(elapsed < 500, `expected <500ms at 1000x500 scale, took ${elapsed.toFixed(2)}ms`);
});

test("uniqueClipListItems handles 500 transitive bridge merges in linear time", () => {
  const items: Record<string, unknown>[] = [];
  for (let i = 0; i < 500; i += 1) {
    items.push({ provider_place_id: `a_${i}`, name: `Shop ${i}`, latitude: 25.0 + i * 0.002, longitude: 121.5 });
    items.push({ provider_place_id: `b_${i}`, name: `Shop ${i} Alt`, latitude: 25.0 + i * 0.002 + 0.0005, longitude: 121.5 });
  }
  for (let i = 0; i < 500; i += 1) {
    items.push({ provider_place_id: `a_${i}`, extra_place_ids: [`b_${i}`], name: `Shop ${i}`, latitude: 25.0 + i * 0.002, longitude: 121.5 });
  }
  const t0 = performance.now();
  const unique = uniqueClipListItems(items);
  const elapsed = performance.now() - t0;
  assert.equal(unique.length, 500);
  assert.deepEqual(unique[0]!.extra_place_ids, ["b_0"]);
  assert.deepEqual(unique[499]!.extra_place_ids, ["b_499"]);
  assert.ok(elapsed < 500, `expected <500ms for 1500 items / 500 bridges, took ${elapsed.toFixed(2)}ms`);
});

test("servePublicDiscoveryIndex preserves exact venue, pagination, duplicate-post, and alias semantics with indexes", () => {
  const now = new Date("2026-12-06T12:00:00.000Z");
  const posts: PublicDiscoveryPost[] = Array.from({ length: 120 }, (_, i) => ({
    id: i === 5 ? "post-4" : `post-${i}`, // deliberate duplicate post ID to exercise hasDuplicatePostIds
    platform: i % 3 === 0 ? "instagram" : i % 3 === 1 ? "threads" : "xiaohongshu",
    sourceURL: `https://www.threads.net/@u${i}/post/p${i}`,
    authorHandle: `@u${i}`,
    authorName: `User ${i}`,
    title: `Spot ${i}`,
    publishedAt: "2026-12-05T10:00:00.000Z",
    verifiedAt: "2026-12-06T10:00:00.000Z",
    visibility: "public",
    locationEvidence: "reviewed_match",
    cover: null,
    place: {
      provider: i % 10 === 0 ? "taipei_catalog" : "google_places",
      providerPlaceID: i % 10 === 0 ? `taipei-${i % 20}` : `ChIJvenue${String(i % 20).padStart(4, "0")}`,
      name: `Venue ${i % 20}`,
      address: `Addr ${i % 20}`,
      category: "food",
      latitude: 25.01 + (i % 10) * 0.001,
      longitude: 121.51 + Math.floor((i % 20) / 10) * 0.001,
      coordinateSystem: "WGS84",
    },
  }));
  const index: PublicDiscoveryIndex = {
    schemaVersion: 1,
    generatedAt: "2026-12-06T10:00:00.000Z",
    expiresAt: "2026-12-07T10:00:00.000Z",
    coverage: [
      { platform: "instagram", status: "connected", indexedPostCount: 40 },
      { platform: "threads", status: "connected", indexedPostCount: 40 },
      { platform: "xiaohongshu", status: "connected", indexedPostCount: 40 },
    ],
    posts,
  };

  // Paginate through all google_places posts (catalogVenues=false, multiVenue=false)
  const collectedIds: string[] = [];
  let cursor: string | null = null;
  for (let page = 0; page < 10; page += 1) {
    const queryUrl = new URL("https://api.example/v0/discovery?bbox=121.45,24.95,121.65,25.15&limit=25");
    if (cursor) queryUrl.searchParams.set("cursor", cursor);
    const res = servePublicDiscoveryIndex(index, queryUrl, now, { googleVenues: true, catalogVenues: false, multiVenue: false });
    collectedIds.push(...res.posts.map((p) => p.id));
    cursor = res.nextCursor;
    if (!cursor) break;
  }
  assert.equal(cursor, null);
  // 120 total - 12 taipei_catalog = 108 google_places - 1 duplicate post-4 = 107 unique posts
  assert.equal(collectedIds.length, 107);
  assert.equal(new Set(collectedIds).size, 107);

  // Venue-specific lookup hits postsByVenue O(1) path
  const venueUrl = new URL("https://api.example/v0/discovery?bbox=121.45,24.95,121.65,25.15&provider=google_places&placeID=ChIJvenue0004&limit=30");
  const venueRes = servePublicDiscoveryIndex(index, venueUrl, now, { googleVenues: true, catalogVenues: false, multiVenue: false });
  assert.equal(venueRes.posts.length, 6);
  assert.ok(venueRes.posts.every((p) => p.place.providerPlaceID === "ChIJvenue0004"));
});

test("server.ts batches recommendation ownership checks with ANY($2::uuid[]) instead of N+1 loops", () => {
  const server = readFileSync(new URL("../src/server.ts", import.meta.url), "utf8");
  const outcomesHandler = server.slice(
    server.indexOf("async function handleRecommendationOutcomes"),
    server.indexOf("async function handleShareExtension"),
  );
  assert.match(outcomesHandler, /await ensureOwnedPlaceReferences\(/);
  assert.match(outcomesHandler, /await ensureOwnedCandidateReferences\(/);
  assert.doesNotMatch(outcomesHandler, /for \(const .+ of normalized\.place_ids/);
  assert.doesNotMatch(outcomesHandler, /for \(const .+ of normalized\.candidate_ids/);

  const recsHandler = server.slice(
    server.indexOf("async function handleMemoryRecommendations"),
    server.indexOf("async function handleAgents"),
  );
  assert.match(recsHandler, /await ensureOwnedCandidateReferences\(/);
  assert.match(recsHandler, /await ensureOwnedPlaceReferences\(/);
  assert.doesNotMatch(recsHandler, /for \(const item of items\) await ensureRecommendationItemReferences/);

  assert.match(server, /async function ensureOwnedPlaceReferences[\s\S]*id = any\(\$2::uuid\[\]\)/);
  assert.match(server, /async function ensureOwnedCandidateReferences[\s\S]*pc\.id = any\(\$2::uuid\[\]\)/);
});
