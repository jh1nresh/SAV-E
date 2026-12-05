# Savvy Agent Contract

## Product State Boundaries

- Savvy turns shared links, screenshots, text, and imports into **Source Clues**, **Review Candidates**, and user-confirmed **Map Stamps**. Keep these states distinct on every surface.
- External sources supply evidence only. Only explicit user confirmation creates saved place memory; analysis, import, sign-in, or closing a preview must never silently confirm or publish a place.
- Trip planning (`SavePlanAgent` / `Plan`) builds balanced trips from saved Map Stamps and fills missing categories (activities/food) with grounded, unconfirmed public discovery candidates; never silently save or confirm public suggestions.
- Retrieval lines prefixed with `Search:` are search context, never proof that a venue serves a specific requested item (e.g., hot pot, boba). Never fabricate places or IDs outside allowed retrieval results.

## Design Authority

- Token values: `SAV-E/Extensions/Color+Theme.swift` wins over Markdown.
- Product-state intent: `DESIGN.md` (main Ink notebook root `SaveInkNotebookRoot`) and `DESIGN-CLIP.md` (App Clip target only). Do not reuse retired views from `SAV-E/Legacy/`.

## Verification

- Backend: `cd backend && npm test`
- CI & contract lints: `python3 -B -m unittest discover -s Tests/ci -p 'test_*.py' -v`
- iOS compile (no simulator boot): export a task-owned `SAVE_DERIVED_DATA_PATH` and run `scripts/xcodebuild-clean.sh -project SAV-E.xcodeproj -scheme SAV-E -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$SAVE_DERIVED_DATA_PATH" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build`.

## Approval Boundaries

- Explicit approval is required before merging PRs, mutating production schema/secrets, deploying (`railway up`, `vercel --prod`, TestFlight/App Store Connect), or running destructive cleanup.
