# Savvy Agent Contract

## Product State Boundaries

- Keep **Source Clues**, **Review Candidates**, and user-confirmed **Map Stamps** distinct on every surface.
- External sources supply evidence only; only explicit user confirmation creates saved place memory (never silently confirm/publish on analysis, import, sign-in, or preview close).
- Unified Search + Multi-Turn Savvy AI (`LiveGroundedAssistantClient` + `backend/src/assistantQuery.ts`) builds itineraries from saved Map Stamps (with optional Google Maps grounding) and never silently confirms suggestions.
- `Search:` retrieval lines are context only, never proof a venue serves an item. Never fabricate places or IDs.

## Design Authority

- Tokens (code wins over Markdown): `EditsPalette` (`Prototypes/DatePlanDemo/Main/LivePlanningLibrary.swift`), `AuthEditsPalette` (`SAV-E/App/SaveApp.swift`), `ClipEditsPalette` (`SAV-EClip/ClipDoodleTheme.swift`).
- Intent: `DESIGN.md` (`LivePlanningMapRoot` in `Prototypes/DatePlanDemo/Main/LivePlanningMapRoot.swift`) and `DESIGN-CLIP.md` (App Clip only). Automated lints live in `Tests/ci/test_agent_contracts.py`.

## Verification

- Backend: `cd backend && npm test`
- CI lints: `python3 -B -m unittest discover -s Tests/ci -p 'test_*.py' -v`
- iOS compile (no sim): `scripts/xcodebuild-clean.sh -project SAV-E.xcodeproj -scheme SAV-E -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$SAVE_DERIVED_DATA_PATH" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build`

## Approval Boundaries

- Require explicit approval before PR merge, prod schema/secrets edits, deploys (`railway up`, `vercel --prod`, TestFlight/App Store Connect), or destructive cleanup.
