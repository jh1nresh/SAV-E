import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { extname, join } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";

const repoRoot = fileURLToPath(new URL("../../", import.meta.url));

function walkFiles(relativeDir: string, extensions: Set<string>): string[] {
  const abs = join(repoRoot, relativeDir);
  if (!existsSync(abs)) return [];
  return readdirSync(abs, { recursive: true, encoding: "utf8" })
    .filter((name) => extensions.has(extname(name).toLowerCase()))
    .map((name) => join(relativeDir, name));
}

// The shared web selector must name forbidden hosts to reject them. Exempt only
// that predicate body from the embed scan, and execute its public consumer below.
function photoEmbeddingSource(name: string, text: string): string {
  if (name !== "save-rn/src/inAppBrowser.ts") return text;
  const source = ts.createSourceFile(name, text, ts.ScriptTarget.Latest, true);
  const predicates = source.statements.filter((node): node is ts.FunctionDeclaration =>
    ts.isFunctionDeclaration(node) && node.name?.text === "isGooglePhotoURL");
  assert.equal(predicates.length, 1);
  const body = predicates[0].body;
  assert.ok(body);
  return text.slice(0, body.getStart(source)) + text.slice(body.end);
}

test("public web photo selector rejects Google endpoints while retaining own photos", () => {
  const name = "save-rn/src/inAppBrowser.ts";
  const source = readFileSync(join(repoRoot, name), "utf8");
  const compiled = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const exports: { publicOwnedPhotoURL?: (values: string[]) => string | null } = {};
  runInNewContext(compiled, { exports, URL });
  assert.equal(typeof exports.publicOwnedPhotoURL, "function");
  for (const url of [
    "https://maps.googleapis.com/maps/api/place/photo?photo_reference=fixture",
    "https://places.googleapis.com/v1/places/fixture/photos/fixture/media",
    "invalid photo_reference=fixture",
  ]) {
    assert.equal(exports.publicOwnedPhotoURL!([url]), null, url);
    assert.equal(exports.publicOwnedPhotoURL!([url, "https://example.com/own.jpg"]),
      "https://example.com/own.jpg");
  }
  // A URL added outside the reject predicate remains visible to the embed scan.
  assert.match(photoEmbeddingSource(name, source + '\nconst unsafe = "https://maps.googleapis.com/maps/api/place/photo";'), /googleapis\.com/);
});

test("founder Google photo cleanup SQL is transactional and non-destructive", () => {
  const cleanup = readFileSync(new URL("../sql/google-photo-url-cleanup.sql", import.meta.url), "utf8");
  const verify = readFileSync(new URL("../sql/google-photo-url-verify.sql", import.meta.url), "utf8");
  const runbook = readFileSync(new URL("../../docs/operations/google-photo-url-cleanup.md", import.meta.url), "utf8");
  assert.match(cleanup, /^\s*begin;/m);
  assert.match(cleanup, /^\s*commit;/m);
  assert.doesNotMatch(cleanup, /drop\s+(table|column)/i);
  assert.match(cleanup, /business_photo_urls = '\{\}'/);
  assert.match(cleanup, /source_image_url = null/);
  const classifier = (sql: string) => sql.split("-- BEGIN shared Google photo classifier")[1]
    ?.split("-- END shared Google photo classifier")[0];
  assert.ok(classifier(cleanup));
  assert.equal(classifier(cleanup), classifier(verify));
  for (const sql of [cleanup, verify]) {
    assert.match(sql, /with recursive decoded/);
    assert.ok(sql.includes("host = 'googleusercontent.com' or host like '%.googleusercontent.com'"));
    for (const path of ["places", "place-photos", "p", "gps-cs-s", "gps-proxy"]) {
      assert.ok(sql.includes(`'${path}'`), `Missing Googleusercontent path ${path}`);
    }
    assert.doesNotMatch(sql, /googleusercontent\.com%/);
  }
  assert.match(verify, /leftover_business_photo_urls/);
  assert.match(verify, /leftover_google_source_image_urls/);
  assert.match(runbook, /railway run --service save-backend/);
  assert.match(runbook, /pg_dump/);
  assert.match(runbook, /select id, business_photo_urls/);
  assert.match(runbook, /## 1\. BACKUP/);
  assert.match(runbook, /## 2\. CLEANUP/);
  assert.match(runbook, /## 3\. VERIFY/);
  assert.match(runbook, /Agents and this PR must \*\*not\*\* run/);

  const evidence = readFileSync(
    new URL("../../docs/evidence/pr306/README.md", import.meta.url),
    "utf8",
  );
  assert.match(evidence, /google-photo-url-verify\.sql/);
  assert.match(evidence, /layered percent escapes/);
  assert.match(evidence, /exact Google host/);
  assert.doesNotMatch(evidence, /googleusercontent\.com%/);
  assert.match(evidence, /Do not treat avatar paths `\/a\/` or `\/a-\/`/);
});

test("public city atlas pages do not embed Google Places photo hosts", () => {
  const files = [
    ...walkFiles("SAV-E/Legacy/Views/Atlas", new Set([".swift"])),
    ...walkFiles("Prototypes/AtlasPostcard", new Set([".md", ".swift", ".json"])),
    ...walkFiles("save-rn/src", new Set([".ts", ".tsx", ".js"])),
  ];
  assert.ok(files.length > 0, "expected public city page sources");
  const forbidden = /googleapis\.com|maps\.googleapis\.com|\/maps\/api\/place\/photo|photo_reference=/i;
  for (const name of files) {
    const text = readFileSync(join(repoRoot, name), "utf8");
    assert.doesNotMatch(photoEmbeddingSource(name, text), forbidden, name);
  }
});

test("G7 N/A: no public unauthenticated city page route", () => {
  const vercel = readFileSync(join(repoRoot, "vercel.json"), "utf8");
  assert.doesNotMatch(vercel, /"source":\s*"\/city/);
  const saveRn = walkFiles("save-rn/src", new Set([".ts", ".tsx", ".js"]));
  for (const name of saveRn) {
    const text = readFileSync(join(repoRoot, name), "utf8");
    assert.doesNotMatch(text, /path:\s*['"`]\/city/, name);
    assert.doesNotMatch(text, /business_photo_urls/, name);
    assert.doesNotMatch(photoEmbeddingSource(name, text), /photo_reference/, name);
  }
});
