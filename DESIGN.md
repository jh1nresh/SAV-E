# Savvy Design System

> Current main app: Ink notebook. Earlier main-app designs are archived in [Legacy design history](SAV-E/Legacy/DESIGN.md). The [App Clip contract](DESIGN-CLIP.md) applies to that separate target only.

## Current product and root

Savvy turns saved-place clues into user-confirmed place memory. A clue, a Review Candidate and a confirmed Map Stamp must remain distinguishable within five seconds.

`SaveApp` owns onboarding, authentication and account verification. After verification the shipping root is `SaveInkNotebookRoot`: one home, no tab bar. Its current screens and chrome live in `SAV-E/Views/InkNotebook/`. Do not restore the five-tab shell, TileTown, Atlas, Doodle or cream-notebook settings styles by reusing archived views.

The current Ink root is not a fixture flag. Normal launches read the authenticated account's saved-place sources. Only explicit screenshot/suite launches may seed sample identities, shops, visits or friends.

## Requested public discovery default — 2026-11-14

The founder clarified that the default Map should reveal other people's public Instagram, Threads and Xiaohongshu posts associated with real places, without requiring the viewer to import those posts first. The local planning-preview code now defaults to Explore, retaining Mine and Friends. Installed phone152 remains the earlier personal-map baseline. Preserve Saved / Map / Passport and the separate personal/friends capabilities.

Discovery pins represent attributed public posts or grouped posts for a place, not the viewer's saved Map Stamps. Eligible source covers are labeled as post imagery; venue/business photography remains separate. A venue opens the associated posts, their authors/platforms and original links; explicit collection and Guide actions remain separate from browsing. Require a reliable place association before showing a geographical pin. Discovery must preserve original-source attribution and withdrawal/access boundaries.

The local preview's Plan with friends action opens an explicit shared-list chooser. Revalidate access and source expiry, add only a venue candidate to the chosen editable list, and never infer a personal save, visit, recommendation or post publication. Uncertain list writes permit read-only reconciliation, not automatic resubmission. Only verified presence enables a separate Open Guide action; it rereads that list in Friends for stop selection and planning rather than starting a route automatically.

The existing follower-only shared-post feed is not public discovery. A public-link capability alone is not permission to list a record globally. Current opt-in trending signals are aggregated Savvy place signals, not a global social-post index. The native preview implements the validated post/author/source contract. Explore shows unavailable while the read-only operator index endpoint is deferred. External platform acquisition and real coverage remain unimplemented; do not label fixtures, friend shares or search candidates as everybody's public posts. This change does not authorize publicizing existing private records, production migrations/deployment, credentials or spending. Public-source acquisition must work before presenting this local interface as a working live default on the phone.

## Planning preview palette

The founder supplied Savvy wordmark and pin references in blush pink, indigo, plum and lavender. `SaveBrandUI` in `Color+Theme.swift` owns this preview's adaptive palette. Use blush pink for the light canvas, indigo for light-mode actions, plum for the dark canvas and lavender-purple for dark-mode actions. `DateTheme` aliases those values in the main app target; the Ink root and Pocket City scene have their own palettes.

Keep clean, rounded cards and native readable typography. The brush wordmark belongs to branding; do not turn body text into handwriting or restore dotted paper, notebook decorations or rough borders. Saved, Map, Passport, search, place cards and compact account/edit/language/privacy routes share the palette. Keep Saved and Map as separate tabs with Passport at the top. Open map layers from their lower-right control. Photos must identify the actual business from a permitted source; source screenshots are not business photos and missing photos keep a category fallback. Opening a pin retains click-triggered pop/wobble with a stable bottom geographic anchor and Reduce Motion support. Map movement does not replay the click effect. Venue detail retains Savvy's icon-aligned palette, map/address and compact actions, with available Apple place metadata and eligible business/associated-website imagery. Apple's complete native card is a secondary information sheet. Show source links instead of generated or expanded note text; preserve original notes in storage and the canonical saved-place editor. New explicitly linked imports write only their source URL to note; post prose belongs to source evidence, never user-authored memory. Do not reinterpret Unplaced recovery or unclassified manual text as a new link import. Friend map pins show actual shared-post authors and their own marked-visited/shared status; sharing or rating is not an explicit recommendation.

## Saved private-gallery exception

The founder explicitly selected the private-gallery reference for the local Saved collection: asymmetric picture frames, individual picture lights, a pull cord and the illustrated flashlight guide. These photo-frame treatments (including dotted and sawtooth edges) are a bounded exception to the rounded-card rule above, only inside `SavedGalleryWall`; they do not restore the archived notebook shell, alter the pink-purple tokens, or apply to Map, Passport, search, place detail or ordinary controls. Photos still require the correct branch and permitted source. To review remains distinct from confirmed saved places. Respect Dynamic Type and Reduce Motion.

### Collection browsing revision — 2026-12-01

The Saved tab expands into a category card: All, Food, Café, Bar, Attraction,
Stay and Shopping. Selecting a category filters the same gallery and collapses
the card; tapping outside dismisses it. Search composes with category selection.
No automatic city sections or duplicate visit-status picker. The gallery starts
with photos: no heading, collection count, or Review entry above them or in the menu.

Saved Place detail exposes Want to go / Visited directly in its pinned bottom controls. Only an explicit choice updates the owner’s saved record; failed writes restore its previous state.

Picture lights are on exactly when the place is visited. The flashlight temporarily
reveals the photo under its beam; releasing it leaves the visit state unchanged.
Frames keep their style by place identity, newest saved first with a UUID tie-break.
Filtering retains relative order and the two-column grid (one column for accessibility).
The dark background fills the page; the upper-right corner stays empty.

The live phone preview presents capture results directly as place cards, with an
explicit Save action. Multiple results can be browsed within the current capture;
older pending sources never join that set. An uncertain location asks for an exact
place on the spot. Opening, browsing, searching or closing a result never confirms
it. Existing canonical save, account, duplicate and location-validation gates
remain authoritative. Internal candidate/source records remain preserved; this is
not an import-accuracy claim or permission to automatically promote uncertain
matches. The standard Ink shell and its legacy recovery screens remain a separate
compatibility surface.

### List-first map, shared filters, clustering and review inbox — 2026-12-02

Superseding the earlier restriction against exposing deferred clues in the phone
preview, whenever `LiveLibraryReviewProjection.eligible` is non-empty, the
floating header (and Passport) exposes a persistent `"To review (N)"` /
`"待確認 (N)"` inbox chip (`live.review.inbox.open`) so Share Extension and
Threads multi-place clues remain reachable. Tapping the chip opens a separate
sheet (`reviewOnly: true`), and selecting a row resolves its current ID and
hands it to the canonical review card without auto-confirming; live capture
results remain scoped to the current capture, and no inline heading or collection
count sits above the Saved gallery frames.

The floating header also shares compact `City` (`All / Taipei / Shanghai /
Beijing`), `Category`, and `Status` (`All / Want to go / Visited`) filter pills
between Saved and Map while keeping the Saved tab's expandable category card
intact. Map defaults to List-First (`savedOnly = true`), isolates an active
collaborative list until explicitly broadened, and partitions spatial numeric
clusters strictly by pin origin (`.saved`, `.shared`, `.search`, `.publicPost`)
so confirmed personal saves and unconfirmed candidates never merge into one
marker.

### Edits-inspired home layout & cross-platform Explore — 2026-12-03

Superseding the multi-pill header bar and the hidden double-tap Saved category
popover in the phone preview, the active Phone Home follows a calm single-row
top bar and floating Edits-style dock:

- **Top bar**: Crisp pure-white `#FFFFFF` monochrome header with bold `24pt`
  `#111111` left title (`Trips ⌄` / `Saved ⌄` / `Explore ⌄` / `Memory ⌄`; on
  Explore rendered in an opaque frosted-white capsule for high legibility over
  MapKit) owning City, Category, Visit Status, and active Shared List switching;
  generous center whitespace; compact bare top-right controls (`magnifyingglass`
  search toggle + `arrow.up.arrow.down` filter/review/share menu on Saved,
  `LiveMapWeatherCard` on Explore, compact `To review` badge whenever pending
  clues exist, and a `28pt` circular Savvy blush-pink Profile Avatar opening the
  Personal Page with explicit **Share Profile** and **Share List** controls).
- **Bottom floating dock**: Slim `52pt` icon-only frosted-white 4-tab capsule
  (`Trips` / `Saved` / `Explore` / `Memory` with `#EBEBEF` inner active pill),
  defaulting to `Saved` on launch so the primary home stays centered on
  confirming, saving, and revisiting places per `AGENTS.md`. A detached `52pt`
  far-right circular **Savvy AI** button (`live.ai.open`) opens a strictly
  grounded local query assistant over the user's real saved places (with link
  capture handoff and zero hallucinated venues), and a compact `48×48pt`
  `#111111` rounded-square `+` FAB (`live.library.add`) sits `10pt` above the AI
  circle inside the root safe-area bounds.
- **Saved icon-tile row & portrait photo grid**: Pure `#FFFFFF` canvas with a
  collapsible inline `38pt` `#F2F2F5` search bar (`live.library.search`), a
  horizontal row of `76×52pt` `#F3F3F6` rounded icon tiles (`All / Want /
  Visited / Food / Cafe / Bar / Sights / Shop`, crisp `1.5pt` `#111111` stroke
  when selected), and a 2-column full-bleed `3:4` full-color portrait photo grid
  (`cornerRadius: 16`) with subtle bottom legibility gradient and compact
  top-right visited/want-to-go badge — retiring the dark-purple museum frame wall.
- **Cross-platform Explore (`探索`)**: Single-row `32pt` frosted-white/black
  floating source filter (`Saved / All / Friends / Threads / Instagram /
  Xiaohongshu`) with compact `40×40pt` map controls keeps List-First (`Saved`)
  as the launch default while making cross-platform social shares one tap away.
  Unconfirmed public-share pins display subtle platform micro-badges in a
  separate cluster lane from confirmed `.saved` pins, and the place detail sheet
  surfaces per-platform source receipts, original post links, and explicit
  Confirm & Save actions.

## Visual authority

- Main Ink palette, Iansui type and rough shape geometry are owned by `SaveInkPalette`, `SaveInkType` and the primitives in `SAV-E/Views/InkNotebook/SaveInkNotebookChrome.swift`. Use those existing values; do not approximate them with legacy theme names or copy a second palette into a new view.
- The canvas is Ink paper; text and outlines use Ink ink or muted ink. Controls use the same rough circles and rounded rectangles as Home, place detail and the save sheet.
- Iansui applies to the main notebook's headings, body and control labels. Preserve Dynamic Type scaling. A new control must not silently switch to Atlas system-font cards, dotted paper or colored selection badges.
- Ordinary control selection is monochrome and has a shape/text state. The arrival action is the main UI accent. Brand artwork has its own supplied colors and must remain legible.
- Names, user comments, notes and source content stay in their original language. Translate app-owned copy only, including error/status text and accessibility labels.

Shared `Color+Theme.swift` definitions remain for compatibility and separate consumers; their presence does not authorize using a retired main-app style. New color decisions need a scoped design decision and matching source changes.

## Branding, entry and loading

Use the Savvy brush lettering from the supplied app icon. The current entry direction has no large banner, elephant/Memo illustration or decorative Atlas ticket stack. Preserve the supplied lettering's stroke design and readable contrast on the actual background. A logo is branding, never a confirmed place or verified-visit stamp.

The sign-in/loading redesign owns its entry components and brand assets. Keep actual sign-in, verification-code, waiting, retry, keyboard and account-recovery states distinct. Do not simulate analysis progress, imply authenticated content before the account gate passes, or publish fixture success as real authentication.

## Language

Welcome and Passport use `SaveInkLanguageSheet`, with Ink paper, Iansui, rough outlines, a monochrome selected radio and a complete tappable row. They must not instantiate the archived language/settings sheet.

Offer Follow iOS, English and 繁體中文. A fresh preference follows the ordered supported iOS language preferences; manual choices persist and can return to Follow iOS. Update the visible interface immediately, refresh on activation/locale changes, and keep SwiftUI locale consistent. A system option must not present the current manual choice as the iOS result.

## Saved places, Passport and identity

Passport is the account's place archive and control surface. It exposes confirmed saved places even when they have no visit record; a saved place opens its detail without adding a visit or stamp.

- Clues retain their source and uncertainty. They are not saved Map Stamps. Source-only clues without reliable coordinates do not become map pins.
- Review Candidates are possible matches and need the existing explicit confirmation before becoming user truth.
- The branded collection keeps a separate To review section for current pending clues. A capture batch filters only this section and can return to all pending clues; confirmed-place counts and saved-status filters never absorb or hide pending clues. Opening a row resolves its current ID before presenting the canonical review. Exact-place correction uses a visible search sheet and returns to it after an unconfirmed result is closed.
- Map Stamps are confirmed saved places. Saved/unvisited, visited, location-verified visits and unverified visits remain separate, explicitly labeled states.
- Never turn a self-marked or legacy Visited status into verified arrival, receipt/photo proof, purchase or physical-delivery evidence.
- Normal Passport identity comes from the authenticated account and its account-scoped local avatar. It never displays a fixture name/city as the user. A backend canonical profile ID may differ from its Privy subject; freshness belongs to the requested owner/session.
- An unavailable profile is shown as unavailable with retry. Opening Passport must not reset Privy, rewrite saved memories, recover pending deletion cleanup or migrate avatar files implicitly. Older legacy-only photos need their own supported recovery path.
- Account changes invalidate previous identity, places, delayed requests and private drafts. User notes remain unchanged even when their text equals a generated fallback label.

## Maps and visits

Ink Home, focused places and walking routes use Pocket City without a map-provider switch. A failed load stays on that surface with retry; retry starts from the last observed region. The phone preview opens Explore and saved places on one native 2D Apple MapKit surface without 3D Pocket City WebView layers. A bookmark identifies a confirmed personal save. Friends adds shared places to that view, and Saved only narrows the view to personal saves. A circular pin may display a verified branch photo. A tap enlarges the pin and raises a bottom sheet with the branch photo, details, directions and available originals. Dismissing it restores the pin. Apple Maps directions use the selected pin’s coordinates, and Guide walking routes display as polylines on that surface. Saved and visited pins open the native place detail, and Explore post pins open the associated place card. Browsing map points of interest never confirms a save or a visit.

Place detail and walking routes render on Pocket City using the existing pin and route bridge. As in the main planning map, the native surface uses bundled tiles so the existing bridge can display private routes. MapKit supplies walking-path coordinates, distances and travel times; it does not replace the rendered map. Ordinary pin or location refreshes preserve the current camera; explicitly choosing a new focus may frame that destination. Fixture and screenshot launches that use the drawn map retain it.

Arrival verification remains a one-shot explicit action under the existing permission, precision, distance and freshness rules. Unlocated places may record an unverified visit through the explicit unverified action. No background tracking or coordinates are written into visit records by this UI.

A private visit/comment stays out of friends' content and public counts. Saving or visiting a place does not publish it. Sharing, attachments and withdrawal retain their explicit consent and audience boundaries; attribution and original private notes must not leak through a recipient save.

## Existing commercial and handoff boundaries

This design cleanup does not change entitlement, account, import or payment behavior. Preserve the existing 50-place cap and its pending/Unplaced recovery. “You've saved 50 places. Keep going.” remains informational until the configured purchase route is available. Display localized StoreKit product prices, never a hardcoded $6.99. Keep `SAVEPro.storekit` verification intact. `ai.quotaExhausted` remains a retry/error state and does not itself open the places paywall.

Share Extension and App Clip retain their existing journaling and full-app confirmation contracts. Sign-in or closing a preview never confirms a save. The separate Clip contract is active; it must not become the main app's visual style.

## Accessibility and verification

- Tappable controls have at least 44 pt targets and cover their full visible row, including empty space. Icon actions have localized labels.
- Long English and Chinese text, Dynamic Type, keyboard and small-height layouts preserve core actions. Allow wrapping and scrolling; do not hide overflow with clipping.
- State never relies on color alone. Use readable text/symbols and preserve contrast.
- Keep current screenshot fixtures isolated from real accounts and saved records. A synthetic screenshot is layout evidence, not live data recovery or physical production evidence.
- The fourteen Ink baselines in `Prototypes/AtlasPostcard/Reference/InkNotebook/` remain pending founder approval. Preserve those files and their frozen hashes.
- `ProductionTargets/map.png` from `a5d62df8` remains the approved map visual reference. Existing 0.90 visual gates, unmasked evidence, supplemental lanes and all unit/UI coverage remain required; archival does not waive them.
- Compile membership, account/data safety and current Ink UI must all be verified after source moves. An unchanged archived source body does not by itself prove that a new screen avoids it.

## Archive boundary

`SAV-E/Legacy/{App,Views}` holds earlier main-app screens, and `Prototypes/AtlasPostcard/Legacy/Sources` holds earlier prototype code. They remain compiled only for existing types, compatibility routes and regression coverage. Reference images, fonts and required evidence remain in their established locations. Archival does not delete features, account data or tests.

Historical Atlas/Doodle/TileTown layout tests read the archived design document. New main-app work reads this current contract. If a compatibility route still needs an archived view, name that boundary explicitly; do not copy its appearance into the Ink root. The active onboarding/auth source remains with its separate redesign owner until integration.
