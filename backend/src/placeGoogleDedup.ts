import type { PoolClient } from "pg";

export type ExistingGooglePlaceLookupResult =
  | { kind: "none" }
  | { kind: "id_conflict" }
  | { kind: "existing"; row: Record<string, unknown> };

/**
 * Resolves `(user_id, google_place_id)` uniqueness before `POST /places` runs
 * `INSERT ... ON CONFLICT (id)` so re-saving an already-saved Google Place with
 * a new client UUID returns the existing canonical row instead of throwing a
 * PostgreSQL `23505` (`places_user_google_place_id_unique`) HTTP 500.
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
    const byId = await client.query(
      "select user_id from places where id = $1 limit 1",
      [incomingId],
    );
    if (byId.rows[0] && byId.rows[0].user_id !== userId) {
      return { kind: "id_conflict" };
    }
  }

  const existing = await client.query(
    "select * from places where user_id = $1 and google_place_id = $2 order by created_at, id limit 1",
    [userId, googlePlaceId],
  );
  if (!existing.rows[0]) return { kind: "none" };
  return { kind: "existing", row: existing.rows[0] as Record<string, unknown> };
}
