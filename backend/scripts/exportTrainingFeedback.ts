#!/usr/bin/env tsx
import { createHash } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import pg from "pg";
import {
  CANONICAL_SCHEMA_VERSION,
  TRUST_FEEDBACK_SIGNAL_TYPES,
  TRUST_FEEDBACK_SURFACES,
  isValidSavvyPlaceId,
  scrubFeedbackReasonText,
  type PlaceTrustFeedbackRecord,
  type TrustFeedbackSignalType,
  type TrustFeedbackSurface,
} from "../src/canonicalSocialPlaces.js";

const { Pool } = pg;

type TrainingTaskType =
  | "anti_shill_classifier"
  | "inbound_fact_verification"
  | "ranking_feedback";

const signalSet = new Set<string>(TRUST_FEEDBACK_SIGNAL_TYPES);
const surfaceSet = new Set<string>(TRUST_FEEDBACK_SURFACES);
const feedbackIdPattern = /^ptf_[a-z0-9]{12,32}$/;
const linkIdPattern = /^psl_[a-z0-9]{12,32}$/;
const sha256Pattern = /^[a-f0-9]{64}$/;

function usage(): void {
  console.error(
    "Usage: tsx scripts/exportTrainingFeedback.ts [--input-jsonl <path>] [--output <path>] [--dry-run]",
  );
}

function taskTypeForSignal(signal: TrustFeedbackSignalType): TrainingTaskType {
  if (signal === "suspected_ad_shill") return "anti_shill_classifier";
  if (signal === "helpful_consensus") return "ranking_feedback";
  return "inbound_fact_verification";
}

function splitForPlace(savvyPlaceId: string): "train" | "eval" {
  const bucket = createHash("sha256").update(savvyPlaceId).digest()[0] ?? 0;
  return bucket % 5 === 0 ? "eval" : "train";
}

function recordIdFor(
  taskType: TrainingTaskType,
  savvyPlaceId: string,
  feedbackId: string,
): string {
  const digest = createHash("sha256")
    .update(`${taskType}\0${savvyPlaceId}\0${feedbackId}`)
    .digest("hex")
    .slice(0, 20);
  return `mts_${digest}`;
}

function labelForSignal(signal: TrustFeedbackSignalType): Record<string, unknown> {
  switch (signal) {
    case "suspected_ad_shill":
      return { is_shill_or_ad: true, polarity: "negative", signal_type: signal };
    case "place_closed":
      return { fact_field: "operating_status", value: "closed", polarity: "negative" };
    case "coord_wrong":
      return { fact_field: "coordinates", value: "inaccurate", polarity: "negative" };
    case "foreign_card_ok":
      return { fact_field: "payment_support", value: "foreign_card_ok", polarity: "positive" };
    case "foreign_card_failed":
      return { fact_field: "payment_support", value: "foreign_card_failed", polarity: "negative" };
    case "english_menu_ok":
      return { fact_field: "ordering_mode", value: "english_menu_ok", polarity: "positive" };
    case "helpful_consensus":
      return { helpful: true, polarity: "positive", signal_type: signal };
  }
}

function normalizeRecord(raw: Record<string, unknown>): PlaceTrustFeedbackRecord | undefined {
  const feedbackId = typeof raw.feedback_id === "string" ? raw.feedback_id.trim() : "";
  const savvyPlaceId = typeof raw.savvy_place_id === "string" ? raw.savvy_place_id.trim() : "";
  const signalType = typeof raw.signal_type === "string" ? raw.signal_type.trim() : "";
  const clientSurface = typeof raw.client_surface === "string" ? raw.client_surface.trim() : "";
  const reporterHash = typeof raw.reporter_hash === "string" ? raw.reporter_hash.trim() : "";
  if (
    !feedbackIdPattern.test(feedbackId) ||
    !isValidSavvyPlaceId(savvyPlaceId) ||
    !signalSet.has(signalType) ||
    !surfaceSet.has(clientSurface) ||
    !sha256Pattern.test(reporterHash)
  ) {
    return undefined;
  }
  const socialLinkId =
    typeof raw.social_link_id === "string" && linkIdPattern.test(raw.social_link_id.trim())
      ? raw.social_link_id.trim()
      : null;
  let reasonText: string | null = null;
  try {
    reasonText = scrubFeedbackReasonText(raw.reason_text);
  } catch {
    reasonText = null;
  }
  const createdAtDate =
    raw.created_at instanceof Date ? raw.created_at : new Date(String(raw.created_at ?? ""));
  const createdAt = Number.isNaN(createdAtDate.getTime())
    ? new Date(0).toISOString()
    : createdAtDate.toISOString();
  const feedbackDay =
    typeof raw.feedback_day === "string" && /^\d{4}-\d{2}-\d{2}/.test(raw.feedback_day)
      ? raw.feedback_day.slice(0, 10)
      : createdAt.slice(0, 10);

  return {
    feedback_id: feedbackId,
    savvy_place_id: savvyPlaceId,
    social_link_id: socialLinkId,
    signal_type: signalType as TrustFeedbackSignalType,
    client_surface: clientSurface as TrustFeedbackSurface,
    reason_text: reasonText,
    reporter_hash: reporterHash,
    feedback_day: feedbackDay,
    created_at: createdAt,
  };
}

function toAnonymizedExportRow(record: PlaceTrustFeedbackRecord): Record<string, unknown> {
  const taskType = taskTypeForSignal(record.signal_type);
  return {
    schema_version: CANONICAL_SCHEMA_VERSION,
    record_id: recordIdFor(taskType, record.savvy_place_id, record.feedback_id),
    feedback_id: record.feedback_id,
    task_type: taskType,
    split: splitForPlace(record.savvy_place_id),
    savvy_place_id: record.savvy_place_id,
    social_link_id: record.social_link_id,
    signal_type: record.signal_type,
    client_surface: record.client_surface,
    reporter_hash: record.reporter_hash,
    reason_text: record.reason_text,
    feedback_day: record.feedback_day,
    pii_redacted: true,
    created_at: record.created_at,
    input: {
      savvy_place_id: record.savvy_place_id,
      social_link_id: record.social_link_id,
      client_surface: record.client_surface,
      reason_text: record.reason_text,
    },
    label: labelForSignal(record.signal_type),
  };
}

async function loadRecordsFromJsonl(filePath: string): Promise<PlaceTrustFeedbackRecord[]> {
  const text = await readFile(resolve(filePath), "utf8");
  const rows: PlaceTrustFeedbackRecord[] = [];
  for (const line of text.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    const parsed = JSON.parse(trimmed) as Record<string, unknown>;
    const normalized = normalizeRecord(parsed);
    if (normalized) rows.push(normalized);
  }
  return rows;
}

async function loadRecordsFromPg(databaseUrl: string): Promise<PlaceTrustFeedbackRecord[]> {
  const pool = new Pool({
    connectionString: databaseUrl,
    options: "-c search_path=public",
    ssl:
      databaseUrl.includes("localhost") || databaseUrl.includes("127.0.0.1")
        ? undefined
        : { rejectUnauthorized: false },
  });
  try {
    const { rows } = await pool.query(
      `select
         feedback_id,
         savvy_place_id,
         social_link_id,
         signal_type,
         client_surface,
         reason_text,
         reporter_hash,
         feedback_day::text as feedback_day,
         created_at
       from place_trust_feedback
       order by created_at asc, feedback_id asc`,
    );
    return (rows as Array<Record<string, unknown>>)
      .map(normalizeRecord)
      .filter((row): row is PlaceTrustFeedbackRecord => row !== undefined);
  } finally {
    await pool.end();
  }
}

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  let inputJsonl = process.env.SAVE_FEEDBACK_LOG_FILE?.trim() || "";
  let outputPath = "";
  let dryRun = false;

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    if (arg === "--dry-run") {
      dryRun = true;
    } else if (arg === "--input-jsonl") {
      inputJsonl = args[i + 1] ?? "";
      if (!inputJsonl) {
        usage();
        process.exit(2);
      }
      i += 1;
    } else if (arg === "--output") {
      outputPath = args[i + 1] ?? "";
      if (!outputPath) {
        usage();
        process.exit(2);
      }
      i += 1;
    } else if (arg === "-h" || arg === "--help") {
      usage();
      process.exit(0);
    } else {
      console.error(`Unknown argument: ${arg}`);
      usage();
      process.exit(2);
    }
  }

  let records: PlaceTrustFeedbackRecord[];
  let source: "jsonl" | "postgres";
  if (inputJsonl) {
    source = "jsonl";
    records = await loadRecordsFromJsonl(inputJsonl);
  } else {
    const databaseUrl = process.env.DATABASE_URL?.trim();
    if (!databaseUrl) {
      console.error("Provide --input-jsonl <path> (or SAVE_FEEDBACK_LOG_FILE) or DATABASE_URL");
      process.exit(2);
    }
    source = "postgres";
    records = await loadRecordsFromPg(databaseUrl);
  }

  // Deduplicate by (savvy_place_id, signal_type, reporter_hash, feedback_day)
  const deduped = new Map<string, PlaceTrustFeedbackRecord>();
  for (const row of records) {
    const key = `${row.savvy_place_id}\0${row.signal_type}\0${row.reporter_hash}\0${row.feedback_day}`;
    if (!deduped.has(key)) deduped.set(key, row);
  }
  const exported = [...deduped.values()].map(toAnonymizedExportRow);
  const bySignal: Record<string, number> = {};
  const bySplit: Record<string, number> = { train: 0, eval: 0 };
  for (const row of exported) {
    const signal = String(row.signal_type);
    const split = String(row.split);
    bySignal[signal] = (bySignal[signal] ?? 0) + 1;
    bySplit[split] = (bySplit[split] ?? 0) + 1;
  }

  const lines = exported.map((row) => JSON.stringify(row)).join("\n");
  if (!dryRun && outputPath) {
    const resolvedOutput = resolve(outputPath);
    await mkdir(dirname(resolvedOutput), { recursive: true });
    await writeFile(resolvedOutput, lines ? `${lines}\n` : "", "utf8");
  }

  console.log(
    JSON.stringify(
      {
        mode: dryRun ? "dry_run" : outputPath ? "written" : "stdout_summary",
        source,
        exported_count: exported.length,
        by_signal: bySignal,
        by_split: bySplit,
        output_path: !dryRun && outputPath ? resolve(outputPath) : null,
      },
      null,
      2,
    ),
  );
}

await main();
