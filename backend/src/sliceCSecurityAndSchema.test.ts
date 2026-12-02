import assert from "node:assert/strict";
import { createHmac, randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import test from "node:test";
import pg from "pg";
import { resolveExistingUserGooglePlace } from "./placeGoogleDedup.js";
import { authenticateSendblueWebhook, verifySignature } from "./sendblueBot.js";
import { isPrivateIPAddress, isSafePublicHTTPURLByHostname } from "./sourceSearchWorker.js";

test("verifySignature and authenticateSendblueWebhook fail closed and validate raw-body HMAC", async () => {
  const rawBody = Buffer.from(JSON.stringify({ from_number: "+14155550100", content: "hello" }), "utf8");
  const secret = "test-sendblue-signing-secret-0123456789";
  const validHex = createHmac("sha256", secret).update(rawBody).digest("hex");

  // Fail closed when secret is unset or empty.
  assert.equal(verifySignature(rawBody, validHex, undefined), false);
  assert.equal(verifySignature(rawBody, validHex, ""), false);
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "x-sendblue-signature": validHex }, ""), {
    ok: false,
    status: 503,
    error: "Sendblue webhook signing is not configured",
  });

  // Fail closed when signature is missing, malformed, wrong length, or body is mutated.
  assert.equal(verifySignature(rawBody, undefined, secret), false);
  assert.equal(verifySignature(rawBody, "not-hex", secret), false);
  assert.equal(verifySignature(rawBody, validHex.slice(0, 62), secret), false);
  assert.equal(
    verifySignature(Buffer.from(JSON.stringify({ from_number: "+19999999999", content: "hello" })), validHex, secret),
    false,
  );
  assert.deepEqual(authenticateSendblueWebhook(rawBody, {}, secret), {
    ok: false,
    status: 401,
    error: "Invalid Sendblue webhook signature",
  });
  assert.deepEqual(
    authenticateSendblueWebhook(rawBody, { "x-sendblue-signature": [validHex, validHex] }, secret),
    {
      ok: false,
      status: 401,
      error: "Invalid Sendblue webhook signature",
    },
  );

  // Accept exact raw-body HMAC (plain hex, uppercase hex, or sha256= prefix).
  assert.equal(verifySignature(rawBody, validHex, secret), true);
  assert.equal(verifySignature(rawBody, `sha256=${validHex.toUpperCase()}`, secret), true);
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "x-sendblue-signature": validHex }, secret), {
    ok: true,
  });
  assert.deepEqual(authenticateSendblueWebhook(rawBody, { "sb-signing-secret": `sha256=${validHex}` }, secret), {
    ok: true,
  });

  const serverSource = await readFile(new URL("../src/server.ts", import.meta.url), "utf8");
  const webhookSection = serverSource.slice(
    serverSource.indexOf("async function handleSendblueWebhook"),
    serverSource.indexOf("async function handlePlaces"),
  );
  assert.match(webhookSection, /authenticateSendblueWebhook\(rawBody,\s*request\.headers\)/);
  assert.ok(
    webhookSection.indexOf("authenticateSendblueWebhook") < webhookSection.indexOf("processSendblueInbound"),
    "HMAC verification must run before processSendblueInbound",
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

test("schema.sql reconciles China/provider columns, city, google_place_id dedup index, and guarded captures migration", async () => {
  const schema = await readFile(new URL("../sql/schema.sql", import.meta.url), "utf8");
  for (const pattern of [
    /\bcity\s+text\b/i,
    /\bcoordinate_system\s+text\s+not\s+null\s+default\s+'WGS84'/i,
    /\blocation_provider\s+text\b/i,
    /\bprovider_place_id\s+text\b/i,
    /\bprovider_map_url\s+text\b/i,
    /places_coordinate_system_check/i,
    /places_location_provider_check/i,
    /places_user_google_place_id_unique/i,
  ]) {
    assert.match(schema, pattern);
  }

  const captureMigration = await readFile(
    new URL("../../supabase/migrations/20260716180000_capture_source_resolution.sql", import.meta.url),
    "utf8",
  );
  assert.match(captureMigration, /alter\s+table\s+if\s+exists\s+public\.captures/i);
  assert.match(captureMigration, /to_regclass\('public\.captures'\)\s+is\s+not\s+null/i);
  assert.doesNotMatch(captureMigration, /'public\.captures'::regclass/i);
});

test("resolveExistingUserGooglePlace prevents 23505 on duplicate google_place_id and detects foreign id conflicts", async () => {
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
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      id: "22222222-2222-4222-8222-222222222222",
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "existing", row: canonicalRow },
  );
  assert.deepEqual(
    await resolveExistingUserGooglePlace(fakeClient as never, "user-1", {
      id: "foreign-uuid",
      google_place_id: "ChIJ_shanghai",
    }),
    { kind: "id_conflict" },
  );
});

const entitlementDbUrl = process.env.SAVE_ENTITLEMENT_TEST_DATABASE_URL;
test("PostgreSQL schema enforces provider columns, google_place_id uniqueness, and capture migration guard", { skip: !entitlementDbUrl }, async () => {
  const pool = new pg.Pool({ connectionString: entitlementDbUrl, options: "-c search_path=public", max: 2 });
  const owner = `slice-c-owner-${randomUUID()}`;
  const firstId = randomUUID();
  const secondId = randomUUID();
  try {
    await pool.query(await readFile(new URL("../sql/schema.sql", import.meta.url), "utf8"));
    // Capture migration must succeed without error even in a schema where `captures` is absent.
    await pool.query("create schema if not exists empty_migration_probe");
    const captureMigration = (
      await readFile(new URL("../../supabase/migrations/20260716180000_capture_source_resolution.sql", import.meta.url), "utf8")
    ).replaceAll("public.captures", "empty_migration_probe.captures");
    await pool.query(captureMigration);
    await pool.query("drop schema empty_migration_probe cascade");

    await pool.query("insert into profiles (id, display_name) values ($1, 'Slice C Fixture')", [owner]);
    await pool.query(
      `insert into places (
         id, user_id, name, address, city, latitude, longitude,
         google_place_id, coordinate_system, location_provider, provider_place_id, provider_map_url
       ) values ($1, $2, '上海迪士尼', '浦东新区', '上海', 31.1413, 121.667, 'ChIJ_disney_test', 'GCJ-02', 'amap', 'B0FFDISNEYSH', 'https://uri.amap.com/marker?position=121.667,31.1413')`,
      [firstId, owner],
    );

    const resolved = await resolveExistingUserGooglePlace(pool, owner, {
      id: secondId,
      google_place_id: "ChIJ_disney_test",
    });
    assert.equal(resolved.kind, "existing");
    if (resolved.kind === "existing") {
      assert.equal(resolved.row.id, firstId);
      assert.equal(resolved.row.city, "上海");
      assert.equal(resolved.row.coordinate_system, "GCJ-02");
    }
  } finally {
    await pool.query("delete from profiles where id = $1", [owner]).catch(() => {});
    await pool.end();
  }
});
