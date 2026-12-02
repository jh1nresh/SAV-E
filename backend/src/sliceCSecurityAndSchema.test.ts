import assert from "node:assert/strict";
import { createHmac, randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import test from "node:test";
import pg from "pg";
import { resolveExistingUserGooglePlace } from "./placeGoogleDedup.js";
import { authenticateSendblueWebhook, verifySharedSecret, verifySignature } from "./sendblueBot.js";
import { isPrivateIPAddress, isSafePublicHTTPURLByHostname } from "./sourceSearchWorker.js";

test("authenticateSendblueWebhook verifies Sendblue sb-signing-secret (shared secret) and raw-body HMAC fail-closed", async () => {
  const rawBody = Buffer.from(JSON.stringify({ from_number: "+14155550100", content: "hello" }), "utf8");
  const secret = "test-sendblue-signing-secret-0123456789";
  const validHex = createHmac("sha256", secret).update(rawBody).digest("hex");

  // Fail closed when secret is unset or empty.
  assert.equal(verifySharedSecret(secret, undefined), false);
  assert.equal(verifySharedSecret(secret, ""), false);
  assert.equal(verifySignature(rawBody, validHex, undefined), false);
  assert.equal(verifySignature(rawBody, validHex, ""), false);
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "sb-signing-secret": secret }, ""), {
    ok: false,
    status: 503,
    error: "Sendblue webhook signing is not configured",
  });

  // Documented Sendblue header (`sb-signing-secret`) carries the raw shared secret (docs.sendblue.com/security).
  assert.equal(verifySharedSecret(secret, secret), true);
  assert.equal(verifySharedSecret("wrong-secret", secret), false);
  assert.equal(verifySharedSecret(undefined, secret), false);
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "sb-signing-secret": secret }, secret), {
    ok: true,
  });
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "sb-signing-secret": "wrong-secret" }, secret), {
    ok: false,
    status: 401,
    error: "Invalid Sendblue webhook signature",
  });
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "sb-signing-secret": [secret, secret] }, secret), {
    ok: false,
    status: 401,
    error: "Invalid Sendblue webhook signature",
  });

  // Missing header fails closed with 401.
  assert.deepEqual(authenticateSendblueWebhook(rawBody, {}, secret), {
    ok: false,
    status: 401,
    error: "Invalid Sendblue webhook signature",
  });

  // Explicit HMAC headers (`x-sendblue-signature` / `sendblue-signature`) verify raw-body HMAC and reject tampering.
  assert.equal(verifySignature(rawBody, undefined, secret), false);
  assert.equal(verifySignature(rawBody, "not-hex", secret), false);
  assert.equal(verifySignature(rawBody, validHex.slice(0, 62), secret), false);
  assert.equal(
    verifySignature(Buffer.from(JSON.stringify({ from_number: "+19999999999", content: "hello" })), validHex, secret),
    false,
  );
  assert.equal(verifySignature(rawBody, validHex, secret), true);
  assert.equal(verifySignature(rawBody, `sha256=${validHex.toUpperCase()}`, secret), true);
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "x-sendblue-signature": validHex }, secret), {
    ok: true,
  });
  assert.deepEqual(
    authenticateSendblueWebhook(rawBody, { "x-sendblue-signature": [validHex, validHex] }, secret),
    {
      ok: false,
      status: 401,
      error: "Invalid Sendblue webhook signature",
    },
  );

  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const webhookSection = serverSource.slice(
    serverSource.indexOf("async function handleSendblueWebhook"),
    serverSource.indexOf("async function handlePlaces"),
  );
  assert.match(webhookSection, /authenticateSendblueWebhook\(rawBody,\s*request\.headers\)/);
  assert.ok(
    webhookSection.indexOf("authenticateSendblueWebhook") < webhookSection.indexOf("processSendblueInbound"),
    "Webhook verification must run before processSendblueInbound",
  );
});

test("SSRF guard blocks IPv4-mapped IPv6 (::ffff:*), private IPv6, 0.0.0.0/8, and transition ranges", () => {
  const blockedHosts = [
    "0.0.0.0",
    "0.1.2.3",
    "127.0.0.1",
    "10.0.0.1",
    "169.254.169.254",
    "172.16.0.1",
    "172.31.255.254",
    "192.168.1.1",
    "100.64.0.1",
    "255.255.255.255",
    "::",
    "::1",
    "::127.0.0.1",
    "::ffff:127.0.0.1",
    "::ffff:7f00:1",
    "0:0:0:0:0:ffff:127.0.0.1",
    "::ffff:169.254.169.254",
    "::ffff:a9fe:a9fe",
    "::ffff:10.0.0.1",
    "::ffff:8.8.8.8",
    "::ffff:0:127.0.0.1",
    "64:ff9b::7f00:1",
    "2002:7f00:1::1",
    "2001:db8::1",
    "2001::1",
    "fc00::1",
    "fd12:3456:789a::1",
    "fe80::1",
    "fe90::1",
    "fea0::1",
    "febf::ffff",
    "fec0::1",
    "ff02::1",
    "fe80::1%eth0",
  ];
  for (const host of blockedHosts) {
    assert.equal(isPrivateIPAddress(host), true, `expected ${host} to be blocked as non-public`);
  }

  for (const rawURL of [
    "http://[::ffff:127.0.0.1]/latest/meta-data/",
    "http://[::ffff:169.254.169.254]/latest/meta-data/",
    "http://[fe90::1]/",
    "http://[2002:7f00:0001::1]/",
    "http://0.1.2.3/",
  ]) {
    assert.equal(isSafePublicHTTPURLByHostname(new URL(rawURL)), false, `expected URL ${rawURL} to be blocked`);
  }

  // Genuine global unicast IPv4 & IPv6 remain allowed.
  assert.equal(isPrivateIPAddress("93.184.216.34"), false);
  assert.equal(isPrivateIPAddress("2606:4700:4700::1111"), false);
  assert.equal(isSafePublicHTTPURLByHostname(new URL("https://[2606:4700:4700::1111]/")), true);
  assert.equal(isSafePublicHTTPURLByHostname(new URL("https://www.instagram.com/p/test/")), true);
});

test("schema.sql reconciles China/provider columns, city, pre-index dedup, and guarded captures migration", async () => {
  const schema = await readFile(new URL("../sql/schema.sql", import.meta.url), "utf8");
  for (const pattern of [
    /\bcity\s+text\b/i,
    /\bcoordinate_system\s+text\s+not\s+null\s+default\s+'WGS84'/i,
    /\blocation_provider\s+text\b/i,
    /\bprovider_place_id\s+text\b/i,
    /\bprovider_map_url\s+text\b/i,
    /places_coordinate_system_check/i,
    /places_location_provider_check/i,
    /ranked_google_places/i,
    /places_user_google_place_id_unique/i,
  ]) {
    assert.match(schema, pattern);
  }
  assert.ok(
    schema.indexOf("ranked_google_places") < schema.indexOf("places_user_google_place_id_unique"),
    "Duplicate google_place_id reconciliation must run before creating the unique index",
  );

  const captureMigration = await readFile(
    new URL("../../supabase/migrations/20260716180000_capture_source_resolution.sql", import.meta.url),
    "utf8",
  );
  assert.match(captureMigration, /alter\s+table\s+if\s+exists\s+public\.captures/i);
  assert.match(captureMigration, /to_regclass\('public\.captures'\)\s+is\s+not\s+null/i);
  assert.doesNotMatch(captureMigration, /'public\.captures'::regclass/i);
});

test("resolveExistingUserGooglePlace separates same-id retry (201) from different-UUID conflict (409) and foreign id conflict", async () => {
  const canonicalRow = { id: "11111111-1111-4111-8111-111111111111", user_id: "user-1", google_place_id: "ChIJ_shanghai" };
  const fakeClient = {
    async query(sql: string, values?: unknown[]) {
      if (sql.includes("from places where id = $1")) {
        return { rows: values?.[0] === "foreign-uuid" ? [{ user_id: "other-user" }] : [] };
      }
      if (sql.includes("where user_id = $1 and google_place_id = $2")) {
        return {
          rows: values?.[0] === "user-1" && values?.[1] === "ChIJ_shanghai" ? [canonicalRow] : [],
        };
      }
      throw new Error(`Unexpected SQL: ${sql}`);
    },
  };

  assert.deepEqual(await resolveExistingUserGooglePlace(fakeClient as never, "user-1", { name: "Manual" }), {
    kind: "none",
  });
  // Omitted id or matching canonical id is safe for idempotent 201 return.
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "existing_same_id", row: canonicalRow },
  );
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      id: "11111111-1111-4111-8111-111111111111",
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "existing_same_id", row: canonicalRow },
  );
  // Explicit mismatched UUID returns 409 duplicate_google_place_id with canonical row so callers never keep a stale ID.
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      id: "22222222-2222-4222-8222-222222222222",
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "duplicate_google_place_id", row: canonicalRow },
  );
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      id: "foreign-uuid",
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "id_conflict" },
  );

  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  assert.match(serverSource, /dedup\.kind === "duplicate_google_place_id"/);
  assert.match(serverSource, /code:\s*"duplicate_google_place_id"/);
});

const entitlementDbUrl = process.env.SAVE_ENTITLEMENT_TEST_DATABASE_URL;
test("PostgreSQL schema reconciles pre-existing duplicate google_place_id rows non-destructively and enforces uniqueness", { skip: !entitlementDbUrl }, async () => {
  const pool = new pg.Pool({ connectionString: entitlementDbUrl, options: "-c search_path=public", max: 2 });
  const owner = `slice-c-owner-${randomUUID()}`;
  const firstId = randomUUID();
  const duplicateId = randomUUID();
  const thirdId = randomUUID();
  try {
    const schemaSQL = await readFile(new URL("../sql/schema.sql", import.meta.url), "utf8");

    // Seed a legacy DB state (without places_user_google_place_id_unique) containing
    // two pre-existing duplicate (user_id, google_place_id) rows before re-applying schema.sql.
    await pool.query("drop index if exists places_user_google_place_id_unique");
    await pool.query("insert into profiles (id, display_name) values ($1, 'Slice C Fixture')", [owner]);
    await pool.query(
      `insert into places (
         id, user_id, name, address, city, latitude, longitude,
         google_place_id, coordinate_system, location_provider, provider_place_id, provider_map_url, created_at
       ) values
         ($1, $3, '上海迪士尼', '浦东新区', '上海', 31.1413, 121.667, 'ChIJ_disney_test', 'GCJ-02', 'amap', 'B0FFDISNEYSH', 'https://uri.amap.com/marker?position=121.667,31.1413', '2026-01-01T00:00:00Z'),
         ($2, $3, '上海迪士尼 (legacy dup)', '浦东新区', '上海', 31.1413, 121.667, 'ChIJ_disney_test', 'GCJ-02', 'amap', 'B0FFDISNEYSH', 'https://uri.amap.com/marker?position=121.667,31.1413', '2026-01-02T00:00:00Z')`,
      [firstId, duplicateId, owner],
    );

    // Re-applying schema.sql must succeed, preserve BOTH rows (zero cascade loss),
    // retain google_place_id on earliest row, clear it on the later duplicate, and create the unique index.
    await pool.query(schemaSQL);

    const rows = (
      await pool.query(
        "select id, google_place_id, city, coordinate_system from places where user_id = $1 order by created_at, id",
        [owner],
      )
    ).rows;
    assert.equal(rows.length, 2, "both legacy rows must be preserved without cascade deletion");
    assert.equal(rows[0].id, firstId);
    assert.equal(rows[0].google_place_id, "ChIJ_disney_test");
    assert.equal(rows[0].city, "上海");
    assert.equal(rows[0].coordinate_system, "GCJ-02");
    assert.equal(rows[1].id, duplicateId);
    assert.equal(rows[1].google_place_id, null);

    // Capture migration must succeed without error even in a schema where `captures` is absent.
    await pool.query("create schema if not exists empty_migration_probe");
    const captureMigration = (
      await readFile(new URL("../../supabase/migrations/20260716180000_capture_source_resolution.sql", import.meta.url), "utf8")
    ).replaceAll("public.captures", "empty_migration_probe.captures");
    await pool.query(captureMigration);
    await pool.query("drop schema empty_migration_probe cascade");

    // Different client UUID for the same google_place_id returns duplicate_google_place_id (409 path).
    const conflict = await resolveExistingUserGooglePlace(pool, owner, {
      id: thirdId,
      google_place_id: "ChIJ_disney_test",
    });
    assert.equal(conflict.kind, "duplicate_google_place_id");
    if (conflict.kind === "duplicate_google_place_id") {
      assert.equal(conflict.row.id, firstId);
    }

    // Same UUID retry returns existing_same_id (201 path).
    const same = await resolveExistingUserGooglePlace(pool, owner, {
      id: firstId,
      google_place_id: "ChIJ_disney_test",
    });
    assert.equal(same.kind, "existing_same_id");
  } finally {
    await pool.query("delete from profiles where id = $1", [owner]).catch(() => {});
    await pool.end();
  }
});
