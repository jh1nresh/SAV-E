import type { PoolClient } from "pg";

export class DuplicateGooglePlaceError extends Error {
  readonly status = 409;
  readonly code = "duplicate_google_place_id" as const;

  constructor(readonly existingPlace: Record<string, unknown>) {
    super("Place already saved");
    this.name = "DuplicateGooglePlaceError";
  }
}

export type ExistingGooglePlaceLookupResult =
  | { kind: "none" }
  | { kind: "id_conflict" }
  | { kind: "existing_same_id"; row: Record<string, unknown> }
  | { kind: "duplicate_google_place_id"; row: Record<string, unknown> };

/**
 * Resolves `(user_id, google_place_id)` uniqueness before `POST /places` or
 * `PATCH /places/:id` mutates `places` so duplicate Google Places return a
 * clean `409` instead of throwing a PostgreSQL `23505` HTTP 500:
 * - Same UUID or omitted UUID -> `existing_same_id` (safe idempotent 201)
 * - Different explicit client UUID -> `duplicate_google_place_id` (409 Conflict with
 *   canonical `existing_place`, so callers that discard POST bodies like
 *   `SupabaseService.savePlace` never retain an unpersisted local UUID)
 * - Foreign-owned UUID -> `id_conflict` (409 Place id conflict)
 */
export async function resolveExistingUserGooglePlace(
  client: Pick<PoolClient, "query">,
  userId: string,
  body: Record<string, unknown>,
): Promise<ExistingGooglePlaceLookupResult> {
  const googlePlaceId = typeof body.google_place_id === "string" ? body.google_place_id.trim() : "";
  if (!googlePlaceId) return { kind: "none" };

  const incomingId = typeof body.id === "string" ? body.id.trim() : "";
  if (incomingId) {
    try {
      const byId = await client.query(
        "select user_id from places where id = $1 limit 1",
        [incomingId],
      );
      if (byId.rows[0] && byId.rows[0].user_id !== userId) {
        return { kind: "id_conflict" };
      }
    } catch (error) {
      if ((error as { code?: unknown })?.code !== "22P02") throw error;
    }
  }

  const existing = await client.query(
    "select * from places where user_id = $1 and google_place_id = $2 order by created_at, id limit 1",
    [userId, googlePlaceId],
  );
  const row = existing.rows[0] as Record<string, unknown> | undefined;
  if (!row) return { kind: "none" };
  if (incomingId && String(row.id ?? "").toLowerCase() !== incomingId.toLowerCase()) {
    return { kind: "duplicate_google_place_id", row };
  }
  return { kind: "existing_same_id", row };
}
