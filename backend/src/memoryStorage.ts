import type { PoolClient } from "pg";
import { createHash } from "node:crypto";

type Row = Record<string, any>;
const pending = new Set(["review", "needs_more_evidence", "source_only"]);
const terminal = new Set(["saved", "confirmed", "rejected"]);

// Keep identity-bearing query parameters and opaque fragments. Invalid URLs are
// never evidence that two captures are the same source.
export function normalizedCaptureURL(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  try {
    const url = new URL(value.trim());
    if (!["http:", "https:"].includes(url.protocol) || url.username || url.password) return undefined;
    for (const key of [...url.searchParams.keys()]) {
      if (/^utm_/i.test(key) || /^(fbclid|gclid|igshid|igsh|mc_cid|mc_eid)$/i.test(key)) url.searchParams.delete(key);
    }
    url.searchParams.sort();
    return url.href;
  } catch { return undefined; }
}

function identityText(value: unknown): string {
  return typeof value === "string" ? value.normalize("NFKC").trim().replace(/\s+/g, " ").toLowerCase() : "";
}

function semanticSourceKey(row: Row): string | undefined {
  const entries = Array.isArray(row.evidence) ? row.evidence : [];
  const keys = entries.flatMap((entry: any) => {
    const source = entry?.semantic_source;
    if (!source || !identityText(source.name) || !identityText(source.address)
      || (source.branch != null && typeof source.branch !== "string")) return [];
    return [JSON.stringify([identityText(source.name), identityText(source.branch), identityText(source.address)])];
  });
  return new Set(keys).size === 1 ? keys[0] : undefined;
}
function hasCoordinates(row: Row): boolean {
  return typeof row.latitude === "number" && typeof row.longitude === "number"
    && Number.isFinite(row.latitude) && Number.isFinite(row.longitude)
    && Math.abs(row.latitude) <= 90 && Math.abs(row.longitude) <= 180 && (row.latitude !== 0 || row.longitude !== 0);
}
function unresolvedSemantic(row: Row): boolean {
  return pending.has(row.status) && !row.place_id && !hasCoordinates(row) && semanticSourceKey(row) !== undefined;
}

export function sameCandidateIdentity(left: Row, right: Row): boolean {
  // A user-confirmed app identity takes precedence over earlier provider evidence.
  if (left.place_id && right.place_id) return left.place_id === right.place_id;
  // Distinct provider entities remain alternatives even at the same address.
  // Quotes are plain text; only explicit structured provider metadata counts.
  const providerIDs = [left, right].flatMap(row => Array.isArray(row.evidence)
    ? row.evidence.map((entry: any) => entry && typeof entry === "object" && typeof entry.google_place_id === "string" ? entry.google_place_id.trim() : "").filter(Boolean)
    : []);
  if (new Set(providerIDs).size > 1) return false;
  if ((left.status === "source_only" || right.status === "source_only")
    && left.capture_id === right.capture_id && left.capture_id
    && [left, right].every(row => !row.place_id && !identityText(row.address) && row.latitude == null && row.longitude == null)
    && (left.status === right.status || (identityText(left.name) && identityText(left.name) === identityText(right.name)))) return true;
  // Only a pending original extraction in this capture can bridge to its
  // canonical verified identity; this does not rewrite terminal decisions.
  if (left.capture_id && left.capture_id === right.capture_id
    && ((unresolvedSemantic(left) && hasCoordinates(right) && !terminal.has(right.status))
      || (unresolvedSemantic(right) && hasCoordinates(left) && !terminal.has(left.status)))
    && semanticSourceKey(left) === semanticSourceKey(right)) return true;
  const name = identityText(left.name), address = identityText(left.address);
  if (!name || !address || name !== identityText(right.name) || address !== identityText(right.address)) return false;
  if ([left.latitude, left.longitude, right.latitude, right.longitude].every(value => typeof value === "number" && Number.isFinite(value))) {
    // Conflicting coordinates can identify different branches despite matching labels.
    if (Math.abs(left.latitude - right.latitude) > 0.001 || Math.abs(left.longitude - right.longitude) > 0.001) return false;
  }
  return true;
}

export function mergedEvidence(left: unknown, right: unknown): unknown[] {
  const values = [...(Array.isArray(left) ? left : []), ...(Array.isArray(right) ? right : [])];
  const seen = new Set<string>();
  return values.filter(value => { const key = JSON.stringify(value); if (seen.has(key)) return false; seen.add(key); return true; });
}

export function mergedCaptureText(existing: Row, incoming: Row): string | null {
  let text = typeof existing.raw_text === "string" ? existing.raw_text : "";
  for (const value of [incoming.raw_text]) {
    if (typeof value === "string" && value.trim() && !text.includes(value.trim())) text += `${text ? "\n\n" : ""}${value.trim()}`;
  }
  return text || null;
}

// Legacy raw_text may contain generated titles. Keep that history, but only
// separately recorded incoming source text is evidence for semantic analysis.
function captureTextHash(row: Row): string {
  return createHash("sha256").update(JSON.stringify([row.source_url, row.raw_text])).digest("hex");
}
export function capturedSourceTexts(row: Row): string[] {
  const evidence = row.source_resolution?.captured_text_v1;
  return evidence?.hash === captureTextHash(row) && Array.isArray(evidence.texts)
    && evidence.texts.every((text: unknown) => typeof text === "string") ? evidence.texts : [];
}
export function capturedSourceResolution(row: Row, incomingText: unknown, priorTexts = capturedSourceTexts(row)): Row | undefined {
  if (typeof row.source_url !== "string" || typeof incomingText !== "string") return undefined;
  const texts = [...new Set([...priorTexts, incomingText].filter(text => text.trim()))];
  return { original_url: row.source_url, resolved_url: row.source_url, redirect_chain: [row.source_url], status: "opaque_unresolved",
    ...row.source_resolution, captured_text_v1: { hash: captureTextHash(row), texts } };
}
export async function recordCapturedSourceText(client: PoolClient, row: Row, incomingText: unknown, priorTexts?: string[]): Promise<Row> {
  const resolution = capturedSourceResolution(row, incomingText, priorTexts);
  if (!resolution) return row;
  return (await client.query("update captures set source_resolution=$3::jsonb where id=$1 and user_id=$2 returning *", [row.id, row.user_id, JSON.stringify(resolution)])).rows[0];
}

// Completing analysis does not confirm a place or settle a separate workflow.
export async function completeEmptySourceAnalysis(client: PoolClient, captureId: string, workflowRunId?: string): Promise<void> {
  await client.query(`update place_candidates set missing_info=array(select item from unnest(missing_info) item where lower(item) <> 'analysis pending'), updated_at=now()
    where capture_id=$1 and workflow_run_id is not distinct from $2::uuid and status='source_only'
      and exists(select 1 from unnest(missing_info) item where lower(item)='analysis pending')`, [captureId, workflowRunId ?? null]);
}

// Chronology changes below can change stable canonical venue representatives.
// Production callers must hold the raw-user saved-place advisory lock before
// capture/candidate row locks, snapshot the canonical count, and check actual
// post-mutation rows before committing the existing transaction. A cap failure
// rolls back source chronology, candidate evidence and place dates together.
export async function reuseCapture(client: PoolClient, userId: string, body: Row): Promise<Row | undefined> {
  const key = normalizedCaptureURL(body.source_url);
  if (!key) return undefined;
  await client.query("select pg_advisory_xact_lock(hashtextextended($1, 0))", [`capture:${userId}:${key}`]);
  const { rows } = await client.query("select * from captures where user_id=$1 and source_url is not null order by created_at, id for update", [userId]);
  const existing = rows.find(row => normalizedCaptureURL(row.source_url) === key);
  if (!existing) return undefined;
  const updated = await client.query("update captures set raw_text=$3, title=coalesce(title,$4), created_at=coalesce($5::timestamptz,created_at), updated_at=now() where id=$1 and user_id=$2 returning *", [existing.id, userId, mergedCaptureText(existing, body), body.title ?? null, earliestKnownDate([existing.created_at, body.created_at]) ?? null]);
  const capture = updated.rows[0];
  // Capture-only repeat imports may return saved successor IDs without posting
  // candidates again. Keep their collection dates aligned without new decisions.
  await client.query("update place_candidates set created_at=$2 where capture_id=$1 and created_at>$2::timestamptz", [capture.id, capture.created_at]);
  await client.query("update places p set created_at=$3 where p.user_id=$2 and p.created_at>$3::timestamptz and exists (select 1 from place_candidates pc where pc.capture_id=$1 and pc.place_id=p.id and pc.status in ('saved','confirmed'))", [capture.id, userId, capture.created_at]);
  return recordCapturedSourceText(client, capture, body.raw_text, capturedSourceTexts(existing));
}

export function earliestKnownDate(values: unknown[]): string | Date | undefined {
  let earliest: string | Date | undefined;
  let earliestTime = Infinity;
  for (const value of values) {
    if (typeof value !== "string" && !(value instanceof Date)) continue;
    const time = value instanceof Date ? value.getTime() : Date.parse(value);
    if (Number.isFinite(time) && time < earliestTime) {
      earliest = value;
      earliestTime = time;
    }
  }
  return earliest;
}

export async function prepareCandidate(client: PoolClient, body: Row): Promise<{ existing?: Row; body: Row }> {
  body = { ...body, evidence: externalCandidateEvidence(body.evidence) };
  const capture = await client.query("select created_at from captures where id=$1 for update", [body.capture_id]);
  const { rows } = await client.query("select * from place_candidates where capture_id=$1 order by created_at, id for update", [body.capture_id]);
  const matches = rows.filter(row => sameCandidateIdentity(row, body));
  const createdAt = earliestKnownDate([capture.rows[0]?.created_at, ...matches.map(row => row.created_at), body.created_at]);
  const existing = matches.find(row => (row.workflow_run_id ?? null) === (body.workflow_run_id ?? null));
  if (existing) {
    if (pending.has(existing.status) && !existing.place_id && body.status === "review"
      && !hasCoordinates(existing) && hasCoordinates(body)) {
      // Verification may arrive on a repeat after a Maps outage. Upgrade only
      // this actionable workflow row; terminal user decisions remain untouched.
      await client.query("update place_candidates set latitude=$2, longitude=$3, confidence=$4, missing_info=$5, name=$6, address=$7, status='review' where id=$1",
        [existing.id, body.latitude, body.longitude, body.confidence ?? existing.confidence, body.missing_info ?? existing.missing_info, body.name, body.address]);
    }
    if (existing.status === "source_only" && body.status === "source_only"
      && Array.isArray(body.missing_info) && body.missing_info.includes("No place evidence in source")
      && !body.missing_info.some((item: unknown) => typeof item === "string" && item.toLowerCase() === "analysis pending")) {
      // A completed native retry settles only the matched source row, never
      // another pending clue or workflow attached to the same capture.
      await client.query("update place_candidates set missing_info=array(select item from unnest(missing_info) item where lower(item) <> 'analysis pending') where id=$1", [existing.id]);
    }
    const updated = await client.query("update place_candidates set evidence=$2::jsonb, created_at=coalesce($3::timestamptz,created_at), updated_at=now() where id=$1 returning *", [existing.id, JSON.stringify(mergedEvidence(existing.evidence, body.evidence)), createdAt ?? null]);
    if (["saved", "confirmed"].includes(existing.status) && existing.place_id && createdAt !== undefined) {
      // An already confirmed source can refine collection time without a new
      // decision, candidate reconciliation, or changes to workflow receipts.
      await client.query("update places p set created_at=$3 from captures c where c.id=$2 and p.id=$1 and p.user_id=c.user_id and p.created_at>$3::timestamptz", [existing.place_id, body.capture_id, createdAt]);
    }
    return { existing: updated.rows[0], body };
  }
  // Never transfer a candidate between workflows: old analysis receipts refer to it.
  let completed = matches.find(row => terminal.has(row.status));
  if (completed && body.workflow_run_id) {
    const target = await client.query("select credit_settlement from workflow_runs where id=$1", [body.workflow_run_id]);
    // This separate reservation needs an actionable result and its own decision.
    if (target.rows[0]?.credit_settlement === "pending") completed = undefined;
  }
  return { body: {
    ...body,
    created_at: createdAt,
    ...(completed ? { status: completed.status, place_id: completed.place_id, evidence: mergedEvidence(completed.evidence, body.evidence) }
      : matches[0] ? { evidence: mergedEvidence(matches[0].evidence, body.evidence) } : {}),
  } };
}

export async function reconcileSavedCandidates(client: PoolClient, userId: string, candidateId: string): Promise<string[]> {
  const { rows } = await client.query("select pc.*, c.created_at as capture_created_at, wr.credit_settlement as run_settlement from place_candidates pc join captures c on c.id=pc.capture_id left join workflow_runs wr on wr.id=pc.workflow_run_id where c.user_id=$1 order by pc.id for update of pc", [userId]);
  const saved = rows.find(row => row.id === candidateId);
  if (!saved || !["saved", "confirmed"].includes(saved.status)) return [];
  let confirmedIdentity = saved;
  if (saved.place_id) {
    const places = await client.query("select id, name, address, latitude, longitude, created_at from places where id=$1 and user_id=$2 for update", [saved.place_id, userId]);
    if (!places.rows[0]) return [];
    // A correction confirms the final owned place, not the old candidate label.
    confirmedIdentity = { ...places.rows[0], place_id: saved.place_id };
  }
  // A separate pending run still needs its own user decision and settlement.
  // Keep its review actionable instead of hiding a reserved workflow.
  const duplicates = rows.filter(row => row.id !== candidateId && pending.has(row.status)
    && !(row.workflow_run_id && row.workflow_run_id !== saved.workflow_run_id && row.run_settlement === "pending")
    && sameCandidateIdentity(confirmedIdentity, row));
  if (saved.place_id) {
    // The user just confirmed these source records into the owned place. Persist
    // chronology here so every client observes it without arbitrary date PATCHes.
    const earliest = earliestKnownDate([confirmedIdentity.created_at,
      ...[saved, ...duplicates].flatMap(row => [row.created_at, row.capture_created_at])]);
    if (earliest !== undefined) await client.query("update places set created_at=$3 where id=$1 and user_id=$2 and created_at>$3::timestamptz", [saved.place_id, userId, earliest]);
  }
  if (!duplicates.length) return [];
  // Preserve every row and its workflow/evidence. Confirmation finishes only an
  // exact venue identity; source URLs alone cannot complete a multi-venue post.
  await client.query("update place_candidates set status=$2, place_id=coalesce($3,place_id), evidence=evidence || $4::jsonb, updated_at=now() where id=any($1::uuid[])", [duplicates.map(row => row.id), saved.status, saved.place_id ?? null, JSON.stringify([{ completed_by_candidate_id: candidateId }])]);
  return duplicates.map(row => row.id);
}

export function isGenericSourceOnlyCandidate(row: Row): boolean {
  return row.status === "source_only" && !identityText(row.address) && !row.place_id
    && row.latitude == null && row.longitude == null
    && ["saved link", "saved source", "source clue", "social link", "instagram reel", "instagram link", "xiaohongshu link",
      "douyin link", "dianping link", "meituan link", "taobao instant commerce link", "taobao product link",
      "tiktok link", "google maps link", "apple maps link"].includes(identityText(row.name));
}

export async function supersedeSourceOnlyCandidates(client: PoolClient, captureId: string, successorIds?: string[]): Promise<string[]> {
  const { rows } = await client.query("select pc.*, wr.credit_settlement as run_settlement from place_candidates pc left join workflow_runs wr on wr.id=pc.workflow_run_id where pc.capture_id=$1 for update of pc", [captureId]);
  const named = rows.filter(row => row.status !== "source_only" && row.status !== "rejected");
  let successors = named.length ? [named.find(hasCoordinates) ?? named[0]] : [];
  if (successorIds) {
    const ids = [...new Set(successorIds)];
    successors = ids.map(id => rows.find(row => row.id === id)).filter(Boolean);
    // Accept only a fully persisted batch; existing settled successors remain
    // part of the source history even when a later retry discovers another venue.
    if (!ids.length || successors.length !== ids.length || successors.some(row => !["review", "needs_more_evidence", "saved", "confirmed"].includes(row.status))) return [];
  } else if (!named.length || named.some(row => named.some(other => !sameCandidateIdentity(row, other)))) return [];
  const changed: string[] = [];
  for (const source of rows.filter(row => isGenericSourceOnlyCandidate(row) || unresolvedSemantic(row))) {
    const generic = isGenericSourceOnlyCandidate(source);
    const applicable = generic ? successors : successors.filter(successor =>
      successor.id !== source.id && hasCoordinates(successor) && sameCandidateIdentity(source, successor));
    if (!applicable.length) continue;
    const previous = supersededCandidateIDs(source);
    const replacements = [...new Set([...previous, ...applicable.map(row => String(row.id))])];
    const represented = rows.filter(row => replacements.includes(row.id));
    const related = generic ? named : named.filter(row => sameCandidateIdentity(source, row));
    if (related.some(row => !represented.some(successor => sameCandidateIdentity(successor, row)))) continue;
    if (!previous.length && source.workflow_run_id && source.run_settlement === "pending"
      && !applicable.some(successor => successor.workflow_run_id === source.workflow_run_id)) continue;
    if (replacements.length === previous.length) continue;
    // Append a cumulative event rather than altering prior evidence/provenance.
    await client.query("update place_candidates set evidence=evidence || $2::jsonb, updated_at=now() where id=$1", [source.id, JSON.stringify([{ superseded_by_candidate_id: replacements[0], superseded_by_candidate_ids: replacements }])]);
    changed.push(source.id);
  }
  return changed;
}

type CandidateGroupMeta = {
  row: Row;
  normName: string;
  normAddress: string;
  nameAddrKey: string | undefined;
  normUrl: string | undefined;
  providerIds: string[];
  semanticKey: string | undefined;
  hasCoords: boolean;
  unresolvedSem: boolean;
  isSourceOnly: boolean;
  isTerminal: boolean;
  isPending: boolean;
  noCoordsOrPlace: boolean;
};

function buildCandidateMeta(row: Row): CandidateGroupMeta {
  const normName = identityText(row.name);
  const normAddress = identityText(row.address);
  const nameAddrKey = normName && normAddress ? `${normName}\u0000${normAddress}` : undefined;
  const isSourceOnly = row.status === "source_only";
  const isPending = pending.has(row.status);
  const isTerminal = terminal.has(row.status);
  const hasCoords = hasCoordinates(row);
  const providerIds: string[] = [];
  if (Array.isArray(row.evidence)) {
    for (const entry of row.evidence) {
      if (entry && typeof entry === "object" && typeof entry.google_place_id === "string") {
        const trimmed = entry.google_place_id.trim();
        if (trimmed) providerIds.push(trimmed);
      }
    }
  }
  const semanticKey = semanticSourceKey(row);
  const unresolvedSem = isPending && !row.place_id && !hasCoords && semanticKey !== undefined;
  const noCoordsOrPlace = !row.place_id && !normAddress && row.latitude == null && row.longitude == null;
  const normUrl = isSourceOnly && noCoordsOrPlace ? normalizedCaptureURL(row.source_url) : undefined;
  return {
    row,
    normName,
    normAddress,
    nameAddrKey,
    normUrl,
    providerIds,
    semanticKey,
    hasCoords,
    unresolvedSem,
    isSourceOnly,
    isTerminal,
    isPending,
    noCoordsOrPlace,
  };
}

function distinctProviderIdCountExceedsOne(left: readonly string[], right: readonly string[]): boolean {
  let first: string | undefined;
  for (const id of left) {
    if (first === undefined) first = id;
    else if (first !== id) return true;
  }
  for (const id of right) {
    if (first === undefined) first = id;
    else if (first !== id) return true;
  }
  return false;
}

function sameCandidateMetaIdentity(left: CandidateGroupMeta, right: CandidateGroupMeta): boolean {
  if (left.row.place_id && right.row.place_id) return left.row.place_id === right.row.place_id;
  if (distinctProviderIdCountExceedsOne(left.providerIds, right.providerIds)) return false;
  if (
    (left.isSourceOnly || right.isSourceOnly)
    && left.row.capture_id && left.row.capture_id === right.row.capture_id
    && left.noCoordsOrPlace && right.noCoordsOrPlace
    && (left.row.status === right.row.status || (Boolean(left.normName) && left.normName === right.normName))
  ) {
    return true;
  }
  if (
    left.row.capture_id && left.row.capture_id === right.row.capture_id
    && ((left.unresolvedSem && right.hasCoords && !right.isTerminal)
      || (right.unresolvedSem && left.hasCoords && !left.isTerminal))
    && left.semanticKey === right.semanticKey
  ) {
    return true;
  }
  if (!left.nameAddrKey || left.nameAddrKey !== right.nameAddrKey) return false;
  if (
    typeof left.row.latitude === "number" && Number.isFinite(left.row.latitude)
    && typeof left.row.longitude === "number" && Number.isFinite(left.row.longitude)
    && typeof right.row.latitude === "number" && Number.isFinite(right.row.latitude)
    && typeof right.row.longitude === "number" && Number.isFinite(right.row.longitude)
  ) {
    if (Math.abs(left.row.latitude - right.row.latitude) > 0.001 || Math.abs(left.row.longitude - right.row.longitude) > 0.001) {
      return false;
    }
  }
  return true;
}

function candidateMetaMatchesInGroup(other: CandidateGroupMeta, row: CandidateGroupMeta): boolean {
  if (sameCandidateMetaIdentity(other, row)) return true;
  return other.isSourceOnly && row.isSourceOnly
    && row.normUrl !== undefined && other.normUrl === row.normUrl
    && row.noCoordsOrPlace && other.noCoordsOrPlace;
}

function addGroupBucket(map: Map<string, number[]>, key: string | undefined, groupIdx: number): void {
  if (!key) return;
  const bucket = map.get(key);
  if (bucket) bucket.push(groupIdx);
  else map.set(key, [groupIdx]);
}

export function duplicateCandidateGroups(rows: Row[], places: Row[] = []): Row[] {
  const placeById = new Map<unknown, Row>();
  const placeMetasById = new Map<unknown, CandidateGroupMeta[]>();
  const placeMetasByNameAddr = new Map<string, CandidateGroupMeta[]>();
  for (const place of places) {
    if (!placeById.has(place.id)) placeById.set(place.id, place);
    const meta = buildCandidateMeta({ ...place, place_id: place.id });
    const idBucket = placeMetasById.get(place.id);
    if (idBucket) idBucket.push(meta);
    else placeMetasById.set(place.id, [meta]);
    if (meta.nameAddrKey) {
      const naBucket = placeMetasByNameAddr.get(meta.nameAddrKey);
      if (naBucket) naBucket.push(meta);
      else placeMetasByNameAddr.set(meta.nameAddrKey, [meta]);
    }
  }

  const groups: CandidateGroupMeta[][] = [];
  const byPlaceId = new Map<string, number[]>();
  const byCaptureId = new Map<string, number[]>();
  const byNameAddr = new Map<string, number[]>();
  const bySourceOnlyUrl = new Map<string, number[]>();

  for (const original of rows) {
    if (supersededCandidateID(original)) continue;
    let row = original;
    if ((row.status === "saved" || row.status === "confirmed") && row.place_id) {
      const place = placeById.get(row.place_id);
      // Historical extraction labels may precede a user correction. Audit the
      // final owned identity; an unavailable place cannot support a saved link.
      if (!place) continue;
      row = { ...row, name: place.name, address: place.address, latitude: place.latitude, longitude: place.longitude };
    }
    const meta = buildCandidateMeta(row);

    const placeKey = row.place_id ? String(row.place_id) : undefined;
    const captureKey = row.capture_id ? String(row.capture_id) : undefined;
    const buckets = [
      placeKey ? byPlaceId.get(placeKey) : undefined,
      captureKey ? byCaptureId.get(captureKey) : undefined,
      meta.nameAddrKey ? byNameAddr.get(meta.nameAddrKey) : undefined,
      meta.normUrl ? bySourceOnlyUrl.get(meta.normUrl) : undefined,
    ];

    let targetGroup: CandidateGroupMeta[] | undefined;
    let candidateIndices: number[] | undefined;
    for (const bucket of buckets) {
      if (!bucket) continue;
      if (!candidateIndices) candidateIndices = [...bucket];
      else candidateIndices.push(...bucket);
    }
    if (candidateIndices) {
      if (candidateIndices.length > 1) candidateIndices.sort((a, b) => a - b);
      let lastIdx = -1;
      for (const idx of candidateIndices) {
        if (idx === lastIdx) continue;
        lastIdx = idx;
        const group = groups[idx]!;
        if (group.every(other => candidateMetaMatchesInGroup(other, meta))) {
          targetGroup = group;
          break;
        }
      }
    }

    if (targetGroup) {
      targetGroup.push(meta);
    } else {
      const groupIdx = groups.length;
      groups.push([meta]);
      addGroupBucket(byPlaceId, placeKey, groupIdx);
      addGroupBucket(byCaptureId, captureKey, groupIdx);
      addGroupBucket(byNameAddr, meta.nameAddrKey, groupIdx);
      addGroupBucket(bySourceOnlyUrl, meta.normUrl, groupIdx);
    }
  }

  const matchedPlacesForGroup = (group: CandidateGroupMeta[]): Row[] => {
    const seed = group[0]!;
    const candidates = seed.row.place_id
      ? placeMetasById.get(seed.row.place_id)
      : seed.nameAddrKey
        ? placeMetasByNameAddr.get(seed.nameAddrKey)
        : undefined;
    if (!candidates || candidates.length === 0) return [];
    const matched: Row[] = [];
    for (const placeMeta of candidates) {
      if (group.every(member => sameCandidateMetaIdentity(member, placeMeta))) {
        matched.push(placeMeta.row);
      }
    }
    return matched;
  };

  const output: Row[] = [];
  for (const group of groups) {
    let hasPending = false;
    let hasSourceOnly = false;
    for (const member of group) {
      if (member.isPending) hasPending = true;
      if (member.isSourceOnly) hasSourceOnly = true;
    }
    if (!hasPending) continue;
    const matched = matchedPlacesForGroup(group);
    if (group.length <= 1 && matched.length !== 1) continue;
    const savedPlaceIds = new Set<unknown>();
    for (const member of group) {
      if (member.row.status === "saved" && member.row.place_id) savedPlaceIds.add(member.row.place_id);
    }
    for (const place of matched) savedPlaceIds.add(place.id);
    output.push({
      candidate_ids: group.map(member => member.row.id),
      pending_candidate_ids: group.filter(member => member.isPending).map(member => member.row.id),
      saved_place_ids: [...savedPlaceIds],
      reason: hasSourceOnly ? "same_source_clue" : "same_place_identity",
    });
  }
  return output;
}

export function supersededCandidateID(row: Row): string | undefined {
  if (!Array.isArray(row.evidence)) return undefined;
  return row.evidence.find(item => item && typeof item === "object"
    && typeof item.superseded_by_candidate_id === "string"
    && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(item.superseded_by_candidate_id))?.superseded_by_candidate_id;
}

export function supersededCandidateIDs(row: Row): string[] {
  if (!Array.isArray(row.evidence)) return [];
  const validID = (id: unknown): id is string => typeof id === "string"
    && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
  const ids: string[] = [];
  for (const item of row.evidence) {
    if (!item || typeof item !== "object") continue;
    if (validID(item.superseded_by_candidate_id)) ids.push(item.superseded_by_candidate_id);
    if (Array.isArray(item.superseded_by_candidate_ids) && item.superseded_by_candidate_ids.every(validID)) ids.push(...item.superseded_by_candidate_ids);
  }
  return [...new Set(ids)];
}

// Reconciliation provenance is authored by the service, not imported evidence.
export function externalCandidateEvidence(value: unknown): unknown[] {
  if (!Array.isArray(value)) return [];
  return value.map(item => {
    if (!item || typeof item !== "object" || Array.isArray(item)) return item;
    const { superseded_by_candidate_id, superseded_by_candidate_ids, completed_by_candidate_id, ...evidence } = item;
    return evidence;
  }).filter(item => !item || typeof item !== "object" || Object.keys(item).length > 0);
}
