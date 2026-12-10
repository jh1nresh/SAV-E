# Savvy Design System

Product and visual judgment contract for Savvy iOS (`LivePlanningMapRoot`). Exact colors, spacing, and typography live in `EditsPalette` (`Prototypes/DatePlanDemo/Main/LivePlanningLibrary.swift`) and `AuthEditsPalette` (`SAV-E/App/SaveApp.swift`) — code always wins over Markdown. Automated token, legacy-view, and light-lock lints live in `Tests/ci/test_agent_contracts.py`.

## Visual Identity

Savvy pairs two Light Mode surfaces (`.preferredColorScheme(.light)`):

1. **Pure Edits Monochrome Light (Core App, Share Extension, Paywall, Launch)** — White canvas, soft neutral cards, deep monochrome ink, and `0.5pt` hairlines let saved venue photography, native 2D Apple MapKit pins, and place names carry all visual energy. Savvy Rose-Coral is strictly limited to subtle accents (wordmark dot and Map Heat Zones) — never page washes or primary CTAs.
2. **Cutout Editorial Entry (Onboarding & Sign-In Only)** — Warm ivory canvas framing `SavvyWordmark`, real Taipei/Shanghai die-cut venue stickers (`BundledVenuePhotos`) with white rims, and a fixed-height zero-CLS headline flowing into Sign-In.

## Navigation & Core Surfaces

- **Golden 3 Main Tabs**: `收藏` (`Saved`) | `地圖` (`Map`) | `旅程` (`Trips`).
- **Unified Bottom Liquid Glass Search + Multi-Turn Savvy AI**: All place search and AI trip planning live in one bottom dock — compact card for quick local search, expanding to a full-height scrollable multi-turn chat (`ScrollViewReader` + `.scrollDismissesKeyboard(.interactively)`) when an AI thread is active. Never add standalone Gemini/AI trip buttons outside this drawer.
- **Top-Right Corner Ear (`&`)**: Anchored black Ampersand ear opens Profile/Account without crowding main tabs.
- **Silent Launch & Loading**: Cold-launch (`SavvyMinimalLaunchView`) shows the monochrome wordmark + quiet hairline rail (zero spinners, zero loading copy, zero artificial delay). Saved loading uses a text-free, spinner-free 2-column skeleton grid (`LiveSavedSkeletonGrid`).
- **Unified Share-as-Prompt (`Plan to review`)**: Screenshots, social links, Google Maps links/lists, and copied text all share one compact Pure Edits Monochrome Light `Plan to review` sheet with selectable places and a 2-button `編輯` / `確認儲存` bar.

## Commercial, Privacy & Platform Truth

- **Free Limit**: Owned by `SAVEProAccessPolicy.freeSavedPlaceLimit` (code wins over Markdown; never hardcode a conflicting cap in docs or UI). Savvy Pro uses localized StoreKit pricing (never hardcoded) with zero dark patterns.
- **Google G6 MapKit Compliance**: Native 2D Apple MapKit for the core map. Map pin thumbnails strictly use map-safe non-Google sources (bundled photos, verified direct/social covers, AMap in Mainland China, `source_og`, Wikimedia Commons, Apple Look Around); Google Places photos appear strictly inside Place Detail with attribution.
- **Canonical Share Domain**: Outbound short links, Universal Links, and App Clips use `https://savvy.jeezlabs.io` (`/p/<code>`, `/trip/...`, `/list?c=<code>`, `/r/<code>`), retaining incoming support for `sav-e-app.vercel.app`.
- **Honest Local Vault**: Offline Travel Vault reports only durable records verified from `SaveLocalVaultService`.

## Typography, Motion & Voice

- **SF Pro Everywhere**: System sans-serif on all chrome/cards/inputs (never SF Rounded), `.monospacedDigit()` on all counts/quotas/distances/prices, `.lineLimit(1)` on compact pills, `>= 44pt` hit targets, WCAG AA contrast (`>= 4.5:1`).
- **Physical-Restraint Motion**: Fast tactile press (`scale(0.97)`), origin-aware enter (`scale(0.95) -> 1`, never `scale(0)`), faster exit, zero idle loops, GPU-only `transform`/`opacity`, strict `accessibilityReduceMotion` fallbacks.
- **Bilingual Voice (`zh-Hant` / `en`)**: Direct, local-savvy sentence case with concrete verb-outcome labels (`複製地址` / `Copy address`, `給司機看` / `Show driver`); no hype, `✨`, or retired terms (`手帳`).

## Do's & Don'ts

- **Do** show compact host badges (`instagram.com`, `threads.net`, `maps.google.com`) instead of raw URLs, keep detail nav bars opaque white, and give empty states concrete actions.
- **Don't** build synthetic 3-step phone-mockup carousels, nested card cages, eyebrow kickers, decorative stat strips, redundant bookmark buttons wrapping pills, deleted private-note clutter, or leaked machine metadata (`Source URL:`, `Venue name:`, `Highlight:`).

## Archive Boundary

Historical visual reference baselines under `Reference/InkNotebook` remain archived strictly as test fixtures (`pending founder approval` legacy baseline guard) and are not part of the active shipping Savvy design system.
