# Savvy Agent Contract

## Product State Boundaries

- Keep **Source Clues**, **Review Candidates**, and user-confirmed **Map Stamps** distinct on every surface.
- External sources supply evidence only; only explicit user confirmation creates saved place memory (never silently confirm/publish on analysis, import, sign-in, or preview close).
- Unified Search + Multi-Turn Savvy AI (`LiveGroundedAssistantClient` + `backend/src/assistantQuery.ts`) builds itineraries from saved Map Stamps (with optional Google Maps grounding) and never silently confirms suggestions.
- `Search:` retrieval lines are context only, never proof a venue serves an item. Never fabricate places or IDs.

## Monetization & Telemetry Boundaries

- Never grant Pro client-side (server-authoritative StoreKit 2 JWS owns entitlements); over-cap free saves park in Review / Unplaced inbox (never dropped); never auto-show a cold-launch paywall.
- Funnel telemetry (`SaveFunnelAnalytics` + `POST /v0/analytics/events`) must emit zero PII, locally SHA-256 hash account IDs, and fail-open offline or without `POSTHOG_API_KEY`.
- Policy flags, 15-place / 10-AI cross-repo parity, `P7D` StoreKit JSON, once-only onboarding offer guard, and telemetry wiring are enforced in `Tests/ci/test_monetization_contracts.py` (launch runbooks: `docs/asc-pricing-and-paywall-checklist.md`, `docs/funnel-attribution-setup.md`).

## Design Authority

- Tokens (code wins over Markdown): `EditsPalette` (`Prototypes/DatePlanDemo/Main/LivePlanningLibrary.swift`), `AuthEditsPalette` (`SAV-E/App/SaveApp.swift`), `ClipEditsPalette` (`SAV-EClip/ClipDoodleTheme.swift`).
- Intent: `DESIGN.md` (`LivePlanningMapRoot` in `Prototypes/DatePlanDemo/Main/LivePlanningMapRoot.swift`) and `DESIGN-CLIP.md` (App Clip only). Automated lints live in `Tests/ci/test_agent_contracts.py`.

## Verification

- Backend: `cd backend && npm test`
- CI lints: `python3 -B -m unittest discover -s Tests/ci -p 'test_*.py' -v`
- iOS compile (no sim): `scripts/xcodebuild-clean.sh -project SAV-E.xcodeproj -scheme SAV-E -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$SAVE_DERIVED_DATA_PATH" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build`

## Approval Boundaries

- Require explicit approval before PR merge, prod schema/secrets edits, deploys (`railway up`, `vercel --prod`, TestFlight/App Store Connect), or destructive cleanup.
