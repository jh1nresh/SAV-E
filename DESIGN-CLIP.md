# Savvy App Clip Design

Contract for `SAVEClip`. Visual tokens live in `SAV-EClip/ClipDoodleTheme.swift` (`ClipEditsPalette`) and `SAV-EClip/Assets.xcassets`; this doc owns handoff, privacy, and size boundaries.

Full-page shared place (or vertically paged list) with no map, tab bar, or footnote. No Google Places photos, no Google-domain URLs in shared/public payloads, and no `MapKit` imports (`Tests/ci/test_agent_contracts.py`).

### Visual System

`SAVEClip` uses **Pure Edits Monochrome Light** locked via `.preferredColorScheme(.light)` (white canvas, neutral surface cards, bold ink, SF Pro, full-width capsule CTA, subtle rose wordmark dot; tokens in `SAV-EClip/ClipDoodleTheme.swift`). Show only the sharer's own public photo (`ClipOwnedPhotoPolicy`) or SF Symbol category medallion; hide Apple Maps or fall back to address search without coordinates.

### Flow

**Pending in Clip → full App sign-in → explicit confirmation → saved place.** An Apple ID is never a Privy session or saved-place owner.

- Place or “Save all N” writes a deduplicated list-order snapshot to `pendingShare` in App Group `group.com.wanderly.app` (not `group.com.wanderly.app.shared`). Nothing becomes a Map Stamp on this tap.
- Open the full App if installed; else show “Ready to confirm in Savvy” + install action, presenting `SKOverlay(AppClipConfiguration(position: .bottom))` only after install action and successful journaling. Failed journaling shows Retry; failed app open retains the journal. The Clip does no sign-in or place-mutation HTTP writes.
- Full App shows the exact snapshotted place/list (never substituting a changed live list) and requires a fresh “Confirm save” tap. Closing preview or signing in never confirms. Session changes cancel stale writes; sign-out/switch clears prior handoff; first login preserves an unowned journal.
- Show success only after backend confirmation. On cap refusal, preserve the pending journal and the current Unplaced/paywall recovery; never report partial results as completed. Confirmed save clears only the unchanged matching journal.

### List Paging & Size

- Vertical paging (`ScrollView` + `.scrollTargetBehavior(.paging)`), swipe hint on page 1 only (`SL6`), persisted via `clipListSwipeHintDismissed` in `group.com.wanderly.app`, honoring Reduce Motion. Legacy `LS4` / `19` / `19b` are superseded by pending confirmation in the full App.
- Uncompressed budget: **15 MB** (`Z1`); never bundle `Iansui-SavvySubset.ttf`.
