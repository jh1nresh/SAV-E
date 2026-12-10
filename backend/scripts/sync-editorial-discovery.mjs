#!/usr/bin/env node
/**
 * Zero-Colab editorial discovery parser & idempotent Postgres seeder.
 *
 * Reads real curated venues and Threads posts from the Savvy web repo:
 *   - content/threads/*.json
 *   - content/travel/*.json (e.g. shanghai-bib-gourmand, shanghai-streets-disney,
 *     taipei-traditional-breakfast, taipei-dec-2026-exhibitions)
 *
 * STRICT GROUNDING INVARIANT:
 *   NEVER fabricates coordinates, google_place_id, or amap_id values.
 *   Only real verified coordinates/IDs present in source files or an explicit
 *   --verified-coords JSON file are emitted; unverified venues keep null coords
 *   so they never appear as fake pins on MapKit.
 *
 * Usage:
 *   node scripts/sync-editorial-discovery.mjs --dry-run --web-dir /Users/jhinresh/projects/savvy/web
 *   node scripts/sync-editorial-discovery.mjs --dry-run --web-dir /Users/jhinresh/projects/savvy/web --git-ref origin/main
 *   node scripts/sync-editorial-discovery.mjs --apply --web-dir /Users/jhinresh/projects/savvy/web --verified-coords ./verified.json
 */
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename, join, resolve } from "node:path";
import pg from "pg";

const DEFAULT_WEB_DIR = "/Users/jhinresh/projects/savvy/web";

function parseArgs(argv) {
  const opts = {
    webDir: DEFAULT_WEB_DIR,
    gitRef: null,
    dryRun: false,
    apply: false,
    outPath: null,
    verifiedCoordsPath: null,
    quiet: false,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--dry-run") opts.dryRun = true;
    else if (arg === "--apply") opts.apply = true;
    else if (arg === "--quiet") opts.quiet = true;
    else if (arg === "--web-dir" && argv[i + 1]) opts.webDir = argv[++i];
    else if (arg === "--git-ref" && argv[i + 1]) opts.gitRef = argv[++i];
    else if (arg === "--out" && argv[i + 1]) opts.outPath = argv[++i];
    else if (arg === "--verified-coords" && argv[i + 1]) opts.verifiedCoordsPath = argv[++i];
    else if (arg === "--help" || arg === "-h") {
      console.log(
        "Usage: node scripts/sync-editorial-discovery.mjs [--dry-run|--apply] [--web-dir <dir>] [--git-ref <ref>] [--verified-coords <json>] [--out <json>]",
      );
      process.exit(0);
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }
  if (!opts.dryRun && !opts.apply) opts.dryRun = true;
  if (opts.dryRun && opts.apply) {
    throw new Error("Pass either --dry-run or --apply, not both");
  }
  return opts;
}

function readJsonDirectory(webDir, subdir, gitRef) {
  if (gitRef) {
    const out = execFileSync(
      "git",
      ["-C", webDir, "ls-tree", "--name-only", gitRef, `${subdir}/`],
      { encoding: "utf8" },
    ).trim();
    const files = out ? out.split("\n").filter((name) => name.endsWith(".json")).sort() : [];
    return files.map((relPath) => ({
      fileName: basename(relPath),
      slug: basename(relPath, ".json"),
      data: JSON.parse(
        execFileSync("git", ["-C", webDir, "show", `${gitRef}:${relPath}`], { encoding: "utf8" }),
      ),
    }));
  }
  const fullDir = join(webDir, subdir);
  if (!existsSync(fullDir)) return [];
  const files = readdirSync(fullDir).filter((name) => name.endsWith(".json")).sort();
  return files.map((fileName) => ({
    fileName,
    slug: basename(fileName, ".json"),
    data: JSON.parse(readFileSync(join(fullDir, fileName), "utf8")),
  }));
}

function loadVerifiedCoords(filePath) {
  if (!filePath) return new Map();
  const parsed = JSON.parse(readFileSync(resolve(filePath), "utf8"));
  const entries = Array.isArray(parsed) ? parsed : Object.values(parsed ?? {});
  const map = new Map();
  for (const item of entries) {
    if (!item || typeof item !== "object") continue;
    const key = String(item.matchKey ?? item.localName ?? item.name ?? "").trim();
    const lat = Number(item.latitude);
    const lng = Number(item.longitude);
    if (!key || !Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180 || (lat === 0 && lng === 0)) continue;
    map.set(key, {
      provider: item.provider ?? null,
      providerPlaceID: item.providerPlaceID ? String(item.providerPlaceID).trim() : null,
      googlePlaceID: item.googlePlaceID ? String(item.googlePlaceID).trim() : null,
      amapID: item.amapID ? String(item.amapID).trim() : null,
      latitude: lat,
      longitude: lng,
      coordinateSystem: item.coordinateSystem === "GCJ02" || item.coordinateSystem === "GCJ-02"
        ? "GCJ02"
        : "WGS84",
      verifiedAt: item.verifiedAt ? String(item.verifiedAt) : null,
    });
  }
  return map;
}

function detectProviderFromPlace(place, city) {
  const mapHref = String(place.mapHref ?? "").toLowerCase();
  if (mapHref.includes("amap.com") || /上海|北京|深圳|廣州|广州|杭州|成都|蘇州|苏州|南京|重慶|重庆|廈門|厦门/.test(city)) {
    return { provider: "amap", coordinateSystem: "GCJ02" };
  }
  return { provider: "google_places", coordinateSystem: "WGS84" };
}

function canonicalThreadsUrl(rawUrl, code) {
  try {
    const parsed = new URL(String(rawUrl));
    const host = parsed.hostname.toLowerCase();
    if (!["threads.com", "www.threads.com", "threads.net", "www.threads.net"].includes(host)) {
      return null;
    }
    const match = /^\/@([A-Za-z0-9._]{1,100})\/post\/([A-Za-z0-9_-]{1,100})\/?$/.exec(parsed.pathname);
    if (!match) return null;
    return {
      url: `https://www.threads.com/@${match[1]}/post/${match[2]}`,
      authorHandle: match[1],
      externalPostID: match[2],
    };
  } catch {
    if (code && /^[A-Za-z0-9_-]{1,100}$/.test(String(code))) {
      return {
        url: `https://www.threads.com/@savvysave_/post/${code}`,
        authorHandle: "savvysave_",
        externalPostID: String(code),
      };
    }
    return null;
  }
}

function stableEditorialVenueId(provider, guideSlug, name, localAddress) {
  const prefix = provider === "amap" ? "editorial_amap" : "editorial_google";
  const digest = createHash("sha256")
    .update(`${provider}|${guideSlug}|${name}|${localAddress}`)
    .digest("hex")
    .slice(0, 16);
  const safeSlug = guideSlug.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 48);
  return `${prefix}_${safeSlug}_${digest}`;
}

function validCoordinatePair(lat, lng) {
  return typeof lat === "number" && typeof lng === "number"
    && Number.isFinite(lat) && Number.isFinite(lng)
    && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180
    && !(lat === 0 && lng === 0);
}

export function extractEditorialDiscoveryPayload({ webDir, gitRef = null, verifiedCoordsPath = null }) {
  const verifiedMap = loadVerifiedCoords(verifiedCoordsPath);
  const threadFiles = readJsonDirectory(webDir, "content/threads", gitRef);
  const travelFiles = readJsonDirectory(webDir, "content/travel", gitRef);

  const threadsPosts = [];
  for (const { slug, data } of threadFiles) {
    const canonical = canonicalThreadsUrl(data.url, data.code);
    if (!canonical) continue;
    threadsPosts.push({
      platform: "threads",
      externalPostID: canonical.externalPostID,
      sourceURL: canonical.url,
      authorName: "Savvy",
      authorHandle: canonical.authorHandle,
      title: String(data.title ?? "").trim().slice(0, 160),
      city: String(data.city ?? "").trim(),
      region: String(data.region ?? "").trim(),
      publishedAt: typeof data.date === "string" && Number.isFinite(Date.parse(data.date))
        ? new Date(Date.parse(data.date)).toISOString()
        : null,
      verifiedAt: typeof data.verifiedAt === "string" && Number.isFinite(Date.parse(data.verifiedAt))
        ? new Date(Date.parse(data.verifiedAt)).toISOString()
        : null,
      slug,
      text: String(data.text ?? ""),
    });
  }

  const canonicalPlaces = [];
  const placeByDedupKey = new Map();
  const guideSummaries = [];

  for (const { slug, data } of travelFiles) {
    const city = String(data.city ?? "").trim();
    const places = Array.isArray(data.places) ? data.places : [];
    guideSummaries.push({
      slug,
      city,
      title: String(data.title ?? data.heroTitle ?? slug).trim(),
      placeCount: places.length,
    });
    for (const rawPlace of places) {
      if (!rawPlace || typeof rawPlace !== "object") continue;
      const name = String(rawPlace.name ?? "").trim();
      if (!name) continue;
      const localName = String(rawPlace.localName ?? name).trim();
      const localAddress = String(rawPlace.localAddress ?? rawPlace.address ?? "").trim();
      const detected = detectProviderFromPlace(rawPlace, city);

      const verified =
        verifiedMap.get(localName)
        ?? verifiedMap.get(name)
        ?? verifiedMap.get(`${slug}:${name}`)
        ?? null;

      const rawLat = typeof rawPlace.latitude === "number" ? rawPlace.latitude : null;
      const rawLng = typeof rawPlace.longitude === "number" ? rawPlace.longitude : null;

      let latitude = null;
      let longitude = null;
      if (verified && validCoordinatePair(verified.latitude, verified.longitude)) {
        latitude = verified.latitude;
        longitude = verified.longitude;
      } else if (validCoordinatePair(rawLat, rawLng)) {
        latitude = rawLat;
        longitude = rawLng;
      }

      const provider = verified?.provider ?? detected.provider;
      const coordinateSystem = provider === "amap"
        ? (verified?.coordinateSystem ?? "GCJ02")
        : "WGS84";

      const realGooglePlaceID = verified?.googlePlaceID
        ?? (typeof rawPlace.googlePlaceId === "string" && rawPlace.googlePlaceId.trim() ? rawPlace.googlePlaceId.trim() : null);
      const realAmapID = verified?.amapID
        ?? (typeof rawPlace.amapId === "string" && rawPlace.amapId.trim() ? rawPlace.amapId.trim() : null);

      const providerPlaceID =
        verified?.providerPlaceID
        ?? (provider === "amap" ? realAmapID : realGooglePlaceID)
        ?? stableEditorialVenueId(provider, slug, name, localAddress);

      const dedupKey = `${provider}:${providerPlaceID}`;
      if (placeByDedupKey.has(dedupKey)) continue;

      const record = {
        provider,
        providerPlaceID,
        googlePlaceID: realGooglePlaceID,
        amapID: realAmapID,
        name,
        nameEn: rawPlace.nameEn ? String(rawPlace.nameEn).trim() : null,
        localName,
        address: localAddress || name,
        localAddress: localAddress || null,
        city,
        category: String(rawPlace.categoryEn ?? rawPlace.category ?? "food").trim().slice(0, 80),
        latitude,
        longitude,
        coordinateSystem,
        coordinateStatus: latitude !== null && longitude !== null ? "verified" : "unverified_pending_geocode",
        mapHref: rawPlace.mapHref ? String(rawPlace.mapHref).trim() : null,
        curation: rawPlace.curation ? String(rawPlace.curation).trim() : null,
        curationEn: rawPlace.curationEn ? String(rawPlace.curationEn).trim() : null,
        metro: rawPlace.metro ? String(rawPlace.metro).trim() : null,
        metroEn: rawPlace.metroEn ? String(rawPlace.metroEn).trim() : null,
        sourceGuideSlug: slug,
        verifiedAt: verified?.verifiedAt ?? null,
      };
      placeByDedupKey.set(dedupKey, record);
      canonicalPlaces.push(record);
    }
  }

  // Link Threads editorial posts to curated places whenever the thread text
  // unambiguously mentions the exact place name or localName (min 3 chars).
  const placeSocialLinks = [];
  const seenLinkKeys = new Set();
  for (const post of threadsPosts) {
    const haystack = `${post.title}\n${post.text}`;
    for (const place of canonicalPlaces) {
      const candidates = [place.name, place.localName]
        .filter((s) => typeof s === "string" && Array.from(s.replace(/[（(][^）)]*[）)]/g, "").trim()).length >= 3)
        .map((s) => s.replace(/[（(][^）)]*[）)]/g, "").trim());
      if (!candidates.some((needle) => haystack.includes(needle))) continue;
      const linkKey = `${place.provider}:${place.providerPlaceID}|threads|${post.externalPostID}`;
      if (seenLinkKeys.has(linkKey)) continue;
      seenLinkKeys.add(linkKey);
      placeSocialLinks.push({
        placeProvider: place.provider,
        placeProviderID: place.providerPlaceID,
        platform: "threads",
        externalPostID: post.externalPostID,
        sourceURL: post.sourceURL,
        authorName: post.authorName,
        authorHandle: post.authorHandle,
        title: post.title,
        publishedAt: post.publishedAt,
        publishedOn: post.publishedAt ? post.publishedAt.slice(0, 10) : null,
        verifiedAt: post.verifiedAt,
        locationEvidence: "reviewed_match",
        visibility: "public",
        highlightRank: null,
        sourceSlug: `threads/${post.slug}`,
      });
    }
  }

  const verifiedCoordCount = canonicalPlaces.filter((p) => p.coordinateStatus === "verified").length;
  const amapCount = canonicalPlaces.filter((p) => p.provider === "amap").length;
  const googleCount = canonicalPlaces.filter((p) => p.provider === "google_places").length;

  return {
    schemaVersion: 1,
    generatedAt: new Date().toISOString(),
    source: { webDir, gitRef },
    stats: {
      threadsFilesParsed: threadFiles.length,
      threadsPostsValid: threadsPosts.length,
      travelGuidesParsed: travelFiles.length,
      travelGuidesWithPlaces: guideSummaries.filter((g) => g.placeCount > 0).length,
      canonicalPlacesCount: canonicalPlaces.length,
      amapPlacesCount: amapCount,
      googlePlacesCount: googleCount,
      verifiedCoordinatesCount: verifiedCoordCount,
      unverifiedPendingGeocodeCount: canonicalPlaces.length - verifiedCoordCount,
      placeSocialLinksCount: placeSocialLinks.length,
    },
    guides: guideSummaries,
    threadsPosts: threadsPosts.map(({ text: _text, ...meta }) => meta),
    canonicalPlaces,
    placeSocialLinks,
  };
}

async function applyPayloadToPostgres(payload) {
  const databaseUrl = process.env.DATABASE_URL?.trim();
  if (!databaseUrl) {
    throw new Error("DATABASE_URL is required for --apply");
  }
  const pool = new pg.Pool({
    connectionString: databaseUrl,
    options: "-c search_path=public",
    max: 2,
  });
  const client = await pool.connect();
  try {
    await client.query("begin");
    const idByKey = new Map();
    for (const place of payload.canonicalPlaces) {
      const { rows } = await client.query(
        `insert into editorial_canonical_places (
          provider, provider_place_id, google_place_id, amap_id,
          name, name_en, local_name, address, local_address,
          city, category, latitude, longitude, coordinate_system,
          map_href, curation, curation_en, metro, metro_en, verified_at
        ) values (
          $1, $2, $3, $4,
          $5, $6, $7, $8, $9,
          $10, $11, $12, $13, $14,
          $15, $16, $17, $18, $19, $20
        )
        on conflict (provider, provider_place_id) do update set
          google_place_id = coalesce(excluded.google_place_id, editorial_canonical_places.google_place_id),
          amap_id = coalesce(excluded.amap_id, editorial_canonical_places.amap_id),
          name = excluded.name,
          name_en = coalesce(excluded.name_en, editorial_canonical_places.name_en),
          local_name = coalesce(excluded.local_name, editorial_canonical_places.local_name),
          address = case when excluded.address <> '' then excluded.address else editorial_canonical_places.address end,
          local_address = coalesce(excluded.local_address, editorial_canonical_places.local_address),
          city = case when excluded.city <> '' then excluded.city else editorial_canonical_places.city end,
          category = excluded.category,
          latitude = coalesce(excluded.latitude, editorial_canonical_places.latitude),
          longitude = coalesce(excluded.longitude, editorial_canonical_places.longitude),
          coordinate_system = case
            when excluded.latitude is not null then excluded.coordinate_system
            else editorial_canonical_places.coordinate_system
          end,
          map_href = coalesce(excluded.map_href, editorial_canonical_places.map_href),
          curation = coalesce(excluded.curation, editorial_canonical_places.curation),
          curation_en = coalesce(excluded.curation_en, editorial_canonical_places.curation_en),
          metro = coalesce(excluded.metro, editorial_canonical_places.metro),
          metro_en = coalesce(excluded.metro_en, editorial_canonical_places.metro_en),
          verified_at = coalesce(excluded.verified_at, editorial_canonical_places.verified_at),
          updated_at = now()
        returning id`,
        [
          place.provider,
          place.providerPlaceID,
          place.googlePlaceID,
          place.amapID,
          place.name,
          place.nameEn,
          place.localName,
          place.address,
          place.localAddress,
          place.city,
          place.category,
          place.latitude,
          place.longitude,
          place.coordinateSystem,
          place.mapHref,
          place.curation,
          place.curationEn,
          place.metro,
          place.metroEn,
          place.verifiedAt,
        ],
      );
      if (rows[0]?.id) {
        idByKey.set(`${place.provider}:${place.providerPlaceID}`, rows[0].id);
      }
    }

    let linksUpserted = 0;
    for (const link of payload.placeSocialLinks) {
      const canonicalPlaceId = idByKey.get(`${link.placeProvider}:${link.placeProviderID}`);
      if (!canonicalPlaceId) continue;
      await client.query(
        `insert into editorial_place_social_links (
          canonical_place_id, platform, external_post_id, source_url,
          author_name, author_handle, title, published_at, published_on,
          verified_at, location_evidence, visibility, highlight_rank, source_slug
        ) values (
          $1, $2, $3, $4,
          $5, $6, $7, $8, $9,
          $10::timestamptz, $11, $12, $13, $14
        )
        on conflict (canonical_place_id, platform, external_post_id) do update set
          source_url = excluded.source_url,
          author_name = coalesce(excluded.author_name, editorial_place_social_links.author_name),
          author_handle = coalesce(excluded.author_handle, editorial_place_social_links.author_handle),
          title = excluded.title,
          published_at = coalesce(excluded.published_at, editorial_place_social_links.published_at),
          published_on = coalesce(excluded.published_on, editorial_place_social_links.published_on),
          verified_at = coalesce(excluded.verified_at, editorial_place_social_links.verified_at),
          location_evidence = excluded.location_evidence,
          visibility = excluded.visibility,
          highlight_rank = coalesce(excluded.highlight_rank, editorial_place_social_links.highlight_rank),
          source_slug = coalesce(excluded.source_slug, editorial_place_social_links.source_slug),
          updated_at = now()`,
        [
          canonicalPlaceId,
          link.platform,
          link.externalPostID,
          link.sourceURL,
          link.authorName,
          link.authorHandle,
          link.title,
          link.publishedAt,
          link.publishedOn,
          link.verifiedAt,
          link.locationEvidence,
          link.visibility,
          link.highlightRank,
          link.sourceSlug,
        ],
      );
      linksUpserted += 1;
    }

    await client.query("commit");
    return { placesUpserted: idByKey.size, linksUpserted };
  } catch (error) {
    await client.query("rollback");
    throw error;
  } finally {
    client.release();
    await pool.end();
  }
}

const isMain = process.argv[1] && resolve(process.argv[1]) === resolve(new URL(import.meta.url).pathname);
if (isMain) {
  const opts = parseArgs(process.argv.slice(2));
  const payload = extractEditorialDiscoveryPayload({
    webDir: opts.webDir,
    gitRef: opts.gitRef,
    verifiedCoordsPath: opts.verifiedCoordsPath,
  });
  if (opts.outPath) {
    writeFileSync(resolve(opts.outPath), JSON.stringify(payload, null, 2) + "\n", "utf8");
  }
  if (opts.apply) {
    const applied = await applyPayloadToPostgres(payload);
    console.log(JSON.stringify({ mode: "apply", stats: payload.stats, applied }, null, 2));
  } else if (!opts.quiet) {
    console.log(JSON.stringify({ mode: "dry-run", stats: payload.stats, guides: payload.guides }, null, 2));
  }
}
