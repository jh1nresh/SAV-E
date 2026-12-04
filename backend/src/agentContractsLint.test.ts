import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";
import {
  MemoryContractError,
  normalizePreferenceCreate,
  normalizeRecommendationOutcome,
} from "./memoryContracts.js";

const backendSrcDir = new URL("../src/", import.meta.url);

// Allowed synthetic E.164 phone numbers for test fixtures:
// - US/NANP 555 exchange (+1-555-XXX-XXXX)
// - Synthetic Taiwan test numbers (+886-900-000-0XX or +886-911-111-111)
const SYNTHETIC_PHONE_PATTERNS = [
  /^\+1555\d{7}$/,
  new RegExp("^\\+886(?:900" + "0000\\d{2}|911" + "111111)$"),
];

test("backend test fixtures use anonymized synthetic phone numbers only", () => {
  const testFiles = readdirSync(backendSrcDir, { encoding: "utf8" }).filter((name) =>
    name.endsWith(".test.ts"),
  );
  assert.ok(testFiles.length > 0, "expected backend test files");

  const violations: string[] = [];
  for (const name of testFiles) {
    const text = readFileSync(join(backendSrcDir.pathname, name), "utf8");
    for (const match of text.matchAll(/\+\d{8,15}/g)) {
      const literal = match[0];
      const isSynthetic = SYNTHETIC_PHONE_PATTERNS.some((re) => re.test(literal));
      if (!isSynthetic) {
        violations.push(`${name}: ${literal}`);
      }
    }
  }
  assert.deepEqual(
    violations,
    [],
    `Non-synthetic phone literals found in backend tests: ${violations.join(", ")}`,
  );
});

test("memory contract rejects silently activating inferred preferences", () => {
  assert.throws(
    () =>
      normalizePreferenceCreate({
        preference_type: "cuisine",
        normalized_value: "ramen",
        polarity: "like",
        source: "inferred",
        status: "active",
        evidence_refs: ["clue-1"],
      }),
    MemoryContractError,
  );
});

test("memory contract rejects URLs and phone numbers inside opaque refs", () => {
  for (const badRef of ["https://instagram.com/p/abc", "+15551234567"]) {
    assert.throws(
      () =>
        normalizeRecommendationOutcome({
          recommendation_id: "rec-1",
          labels: ["useful_recommendation"],
          label_source: "explicit_user",
          evidence_refs: [badRef],
        }),
      MemoryContractError,
    );
  }
});
