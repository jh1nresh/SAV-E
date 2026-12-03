#!/usr/bin/env tsx
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import pg from "pg";
import {
  PgCanonicalSocialPlacesStore,
  parseCanonicalSocialPlacePack,
  parsePlaceSocialLink,
  type CanonicalSocialPlacePack,
  type PlaceSocialLink,
} from "../src/canonicalSocialPlaces.js";

const { Pool } = pg;

function usage(): void {
  console.error(
    "Usage: tsx scripts/importCanonicalPack.ts <pack.json> [--quarantine-file <quarantine.json>] [--dry-run]",
  );
}

async function loadOptionalQuarantineLinks(filePath: string): Promise<PlaceSocialLink[]> {
  const raw = JSON.parse(await readFile(resolve(filePath), "utf8")) as unknown;
  const rows = Array.isArray(raw)
    ? raw
    : raw && typeof raw === "object" && Array.isArray((raw as Record<string, unknown>).quarantined_links)
      ? ((raw as Record<string, unknown>).quarantined_links as unknown[])
      : [];
  return rows.map((entry) => {
    const parsed = parsePlaceSocialLink(entry);
    return { ...parsed, trust_tier: "quarantine" };
  });
}

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  let packPath = "";
  let quarantinePath = "";
  let dryRun = false;

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === "--dry-run") {
      dryRun = true;
    } else if (arg === "--quarantine-file") {
      quarantinePath = args[i + 1] ?? "";
      if (!quarantinePath) {
        usage();
        process.exit(2);
      }
      i += 1;
    } else if (arg === "-h" || arg === "--help") {
      usage();
      process.exit(0);
    } else if (arg.startsWith("--")) {
      console.error(`Unknown flag: ${arg}`);
      usage();
      process.exit(2);
    } else if (!packPath) {
      packPath = arg;
    } else {
      console.error(`Unexpected extra argument: ${arg}`);
      usage();
      process.exit(2);
    }
  }

  if (!packPath) {
    usage();
    process.exit(2);
  }

  const resolvedPackPath = resolve(packPath);
  const rawPack = JSON.parse(await readFile(resolvedPackPath, "utf8")) as unknown;
  const pack: CanonicalSocialPlacePack = parseCanonicalSocialPlacePack(rawPack);

  const placeIds = new Set(pack.places.map((place) => place.savvy_place_id));
  const combinedLinks = [...pack.social_links];
  if (quarantinePath) {
    const quarantined = await loadOptionalQuarantineLinks(quarantinePath);
    const seen = new Set(combinedLinks.map((link) => `${link.savvy_place_id}::${link.canonical_url}`));
    for (const link of quarantined) {
      if (!placeIds.has(link.savvy_place_id)) continue;
      const key = `${link.savvy_place_id}::${link.canonical_url}`;
      if (seen.has(key)) continue;
      seen.add(key);
      combinedLinks.push(link);
    }
  }

  const finalPack: CanonicalSocialPlacePack = {
    ...pack,
    social_links: combinedLinks,
  };

  const verifiedCount = finalPack.social_links.filter(
    (link) => link.trust_tier !== "quarantine" && link.anti_shill_flags.length === 0,
  ).length;
  const quarantinedCount = finalPack.social_links.length - verifiedCount;
  const byJurisdiction: Record<string, number> = {};
  for (const place of finalPack.places) {
    byJurisdiction[place.region_jurisdiction] =
      (byJurisdiction[place.region_jurisdiction] ?? 0) + 1;
  }

  if (dryRun) {
    console.log(
      JSON.stringify(
        {
          mode: "dry_run",
          pack_version: finalPack.pack_version,
          places_validated: finalPack.places.length,
          places_by_jurisdiction: byJurisdiction,
          verified_links: verifiedCount,
          quarantined_links: quarantinedCount,
        },
        null,
        2,
      ),
    );
    return;
  }

  const databaseUrl = process.env.DATABASE_URL?.trim();
  if (!databaseUrl) {
    console.error("DATABASE_URL is required unless --dry-run is passed");
    process.exit(2);
  }

  const pool = new Pool({
    connectionString: databaseUrl,
    options: "-c search_path=public",
    ssl: databaseUrl.includes("localhost") || databaseUrl.includes("127.0.0.1")
      ? undefined
      : { rejectUnauthorized: false },
  });

  try {
    const store = new PgCanonicalSocialPlacesStore(pool);
    const report = await store.importPack(pool, finalPack);
    console.log(JSON.stringify({ mode: "applied", ...report }, null, 2));
  } finally {
    await pool.end();
  }
}

await main();
