---
version: alpha
name: Savvy
description: Canonical shipping design system for Savvy — Edits Monochrome Gallery across the core app paired with Cutout Editorial Entry for Onboarding and Sign-In.
---

# Savvy Design System

## Overview

Savvy is a personal place-memory and travel-planning iOS app built around two tightly paired visual modes that share one calm, photo-forward editorial foundation:

1. **Edits Monochrome Gallery (Core App)** — Used across Map, Saved, Trips, Memory (`紀錄`), Place Detail, Profile, Share Extension, and Paywall. Pure white canvases (`#FFFFFF`), soft neutral cards (`#F2F2F5`), deep ink (`#111111`), and `0.5pt` hairlines (`#E5E5EA`) step back so user-saved venue photography, native 2D Apple MapKit pins, and place names carry all visual energy.
2. **Cutout Editorial Entry (Onboarding & Sign-In)** — Used strictly on the first-run Onboarding screen and the seamlessly continuing Sign-In screen. A warm gallery ivory canvas (`#F7F5F0`) frames the authentic `SavvyWordmark` alongside real Taipei and Shanghai die-cut food/landmark photo stickers (`BundledVenuePhotos`) edged with crisp white die-cut rims (`#FFFFFF`) and gentle elevation, leading into a fixed-height zero-CLS strikethrough word-swap headline (`存下你滑過的 ~~截圖~~ 好店` / `Save the ~~screenshots~~ spots you scroll past`) and continuing cleanly into Sign-In.

### Commercial & Product Truth

- **Free Saved Places Allowance**: **500** confirmed places (`SAVEProAccessPolicy.freeSavedPlaceLimit`). Savvy Pro unlocks unlimited saved places with transparent, honest copy and zero dark patterns.
- **Map & Photo Compliance**: Native 2D Apple MapKit throughout the core map with strict Google G6 pin isolation — map pin thumbnails use only map-safe non-Google photo sources (bundled venue photos, verified direct/social covers, AMap in Mainland China, `source_og`, Wikimedia Commons, and Apple Look Around), while Google Places photos appear strictly in Place Detail with required attribution.
- **Canonical Share Domain**: All outbound short share links, Universal Links, and App Clips use `https://savvy.jeezlabs.io` (`/p/<code>`, `/trip/...`, `/list?c=<code>`, `/r/<code>`), while retaining backward-compatible incoming support for `sav-e-app.vercel.app`.
- **Light Mode Lock**: Core monochrome gallery and cutout entry surfaces lock `.preferredColorScheme(.light)` to preserve crisp photographic contrast and ink clarity.

## Colors

The palette relies on high-contrast monochrome neutrals so venue photography remains the primary source of color. Accent colors are strictly scoped to three narrow roles: coral (`#FF4D6D`) exclusively for Map Heat Zones, blush/indigo (`#FADCE8` / `#4946C7`) exclusively for the `Savvy` brush wordmark pill and Pink+Indigo AppIcon, and accessible destructive red (`#C5221F`) strictly for irreversible account actions.

- **Primary / Ink (`#111111`)**: Headlines, primary text, active controls, and full-width primary CTA buttons (`18.8:1` on `#FFFFFF`, `16.8:1` on `#F2F2F5`).
- **Secondary / Muted (`#6E6E73`)**: Supporting copy, timestamps, addresses, and secondary metadata (`5.07:1` on `#FFFFFF`, `4.54:1` on `#F2F2F5` — WCAG AA compliant across both canvas and surface).
- **Canvas (`#FFFFFF`)**: Pure white primary background for all Edits Monochrome Gallery screens, navigation bars, and sheets.
- **Surface (`#F2F2F5`)**: Grouped cards, secondary buttons, input containers, and inactive plan tiles.
- **Hairline (`#E5E5EA`)**: `0.5pt`–`1pt` dividers and subtle card borders.
- **Heat Coral (`#FF4D6D`)**: Reserved exclusively for Map Heat Zones (`🔥` social activity overlays). Never used for primary buttons or page washes.
- **Brand Blush (`#FADCE8`) & Brand Indigo (`#4946C7`)**: Reserved exclusively for the `Savvy` brush wordmark pill and the `1024x1024` Pink+Indigo AppIcon (`5.97:1` contrast pairing).
- **Cutout Canvas (`#F7F5F0`)**: Warm gallery ivory full-bleed background reserved exclusively for Onboarding and Sign-In, paired with pure white elevated cards (`#FFFFFF`) and die-cut sticker rims (`#FFFFFF`).

```yaml
colors:
  primary: "#111111"
  on-primary: "#FFFFFF"
  canvas: "#FFFFFF"
  surface: "#F2F2F5"
  ink: "#111111"
  muted: "#6E6E73"
  hairline: "#E5E5EA"
  heat-coral: "#FF4D6D"
  brand-blush: "#FADCE8"
  brand-indigo: "#4946C7"
  cutout-canvas: "#F7F5F0"
  cutout-card: "#FFFFFF"
  cutout-rim: "#FFFFFF"
  destructive: "#C5221F"
```

## Typography

Savvy uses **SF Pro** (native Apple system sans-serif) across every screen, button, list row, card, and input.

- **3-Size Body Discipline**: Core UI chrome stays disciplined across three clear reading sizes (`17px` body/controls, `15px` subheadline/card copy, `13px` caption/metadata) plus purposeful display/title levels for screen headers and the Taxi Card.
- **Tabular Numerals**: All counts, place quotas (`已存 42 / 500`), badge levels, distances (`km`), and prices enforce `tabular-nums` (`.monospacedDigit()`) so dynamic values never jitter horizontally.
- **Wordmark Exclusivity**: `SavvyWordmark` is reserved strictly for brand identity on Onboarding, Sign-In, Paywall, and the Share Extension header pill. Never apply SF Rounded (`.design(.rounded)`) across body copy or UI chrome.

```yaml
typography:
  headline-display:
    fontFamily: SF Pro Display
    fontSize: 32px
    fontWeight: 700
    lineHeight: 1.15
    letterSpacing: -0.02em
  headline-lg:
    fontFamily: SF Pro Display
    fontSize: 24px
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: -0.015em
  headline-md:
    fontFamily: SF Pro Text
    fontSize: 20px
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: -0.01em
  body-lg:
    fontFamily: SF Pro Text
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.45
  body-md:
    fontFamily: SF Pro Text
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.45
  body-sm:
    fontFamily: SF Pro Text
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.4
  label-lg:
    fontFamily: SF Pro Text
    fontSize: 16px
    fontWeight: 600
    lineHeight: 1.2
  label-md:
    fontFamily: SF Pro Text
    fontSize: 14px
    fontWeight: 600
    lineHeight: 1.2
  label-sm:
    fontFamily: SF Pro Text
    fontSize: 12px
    fontWeight: 600
    lineHeight: 1.2
    fontFeature: '"tnum" 1'
  metric-tabular:
    fontFamily: SF Pro Text
    fontSize: 15px
    fontWeight: 600
    lineHeight: 1.2
    fontFeature: '"tnum" 1'
```

## Layout

Layouts follow iOS safe-area rhythm on an 8px spacing grid (with 4px micro-steps), prioritizing breathing room, clear visual grouping, and minimum `44pt` (`44px`) touch targets on every interactive control (`48px`–`52px` on primary CTA buttons).

- **Screen Margins**: `20px` horizontal outer margins on scrollable sheets (Profile, Place Detail, Paywall, Sign-In card) and `16px` on compact dense lists (Saved, Trips, Share Extension).
- **Single-Column Clarity**: Prefer flat grouped `#F2F2F5` cards separated by `16px` vertical gaps over nested card-inside-card cages.
- **Navigation Bars**: Scrollable detail sheets use an explicit opaque `#FFFFFF` navigation bar background so iOS 26 floating toolbar pills never overlap scrolling content or action buttons.
- **Zero-CLS Swaps**: Animated headlines (such as Onboarding's strikethrough word swap) reserve fixed vertical height so surrounding stickers and CTAs never jump.

```yaml
spacing:
  xs: 4px
  sm: 8px
  md: 16px
  lg: 20px
  xl: 24px
  2xl: 32px
  touch-min: 44px
  cta-height: 52px
  card-padding: 18px
  section-gap: 16px
```

## Elevation & Depth

Hierarchy is established primarily through **tonal separation and `0.5pt` hairlines** rather than heavy drop shadows:

- **Edits Monochrome Gallery**: `#F2F2F5` cards sit flat on `#FFFFFF` canvas with a crisp `0.5pt`–`1pt` `#E5E5EA` hairline stroke (`rgba(0, 0, 0, 0.08)`). Active selections (such as the selected Savvy Pro billing plan) use a `1.5pt` `#111111` ink border.
- **Cutout Editorial Entry**: Die-cut venue photo stickers on `#F7F5F0` carry a `3pt`–`4pt` solid `#FFFFFF` die-cut rim and a restrained ambient shadow (`0 8px 20px rgba(17, 17, 17, 0.08)`) so they feel like real photographic prints resting on archival paper.
- **Map Overlays**: Floating map controls, circular `40pt` photo pins (`54pt` active), and bottom quick-scope pills use clean white surfaces with crisp `2pt` rims and light separation shadows (`0 4px 12px rgba(17, 17, 17, 0.10)`).

## Shapes

All corners use Apple continuous squircle curves (`.continuous` corner style) scaled consistently by container size:

- **Badges & Small Controls (`10px`–`12px`)**: Row icon badges, compact status tags, inline note boxes.
- **Cards & Inputs (`16px`–`20px`)**: Share Extension cards, Place Detail cards, Profile grouped sections, Trips city rows.
- **Anchored Sheets & Hero Cards (`24px`)**: Sign-In anchored card, Onboarding collage containers, full-bleed modal surfaces.
- **Pills & Circular Pins (`9999px`)**: Primary/secondary capsule buttons, filter pills, city chips, circular map photo pins, and `36pt`–`44pt` circular icon actions.

```yaml
rounded:
  none: 0px
  sm: 10px
  md: 16px
  lg: 20px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Motion follows Emil Kowalski's physical-restraint design engineering discipline: fast, tactile, interruptible, and completely free of decorative noise.

- **Tactile Press**: Interactive buttons and cards scale smoothly to `0.97` over `160ms` using `cubic-bezier(0.23, 1, 0.32, 1)` so taps feel immediate and grounded.
- **Origin-Aware Enter**: Surfaces, sheets, popovers, and die-cut stickers enter from `scale(0.95) + opacity 0` over `220ms` (`cubic-bezier(0.23, 1, 0.32, 1)`). **Never animate from `scale(0)`**.
- **Faster Exit**: Dismissals and collapses complete faster than entrances (`160ms`, `cubic-bezier(0.23, 1, 0.32, 1)`).
- **Zero Idle Loops**: No continuous bobbing, floating, pulsing, or bouncing loops on static UI elements (loading skeletons excepted).
- **Strict Reduce Motion**: When `accessibilityReduceMotion` / `prefers-reduced-motion` is enabled, replace spatial transforms and shimmer sweeps with instant state updates or short opacity cross-fades (`120ms`).
- **GPU-Only Properties**: Animate `transform` and `opacity` only; never animate layout-thrashing frame dimensions on scroll.

```yaml
motion:
  press:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  enter:
    duration: 220ms
    delay: 0ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  exit:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  reduced-fade:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
```

## Voice & Content Strategy

- **Tone of Voice**: Direct, local-savvy, and unpretentious. Savvy speaks like a well-traveled friend sharing real spots — never promotional hype, never corporate jargon, never fake enthusiasm (`✨` or exclamation chains).
- **Bilingual Parity**: Every UI surface supports Traditional Chinese (`zh-Hant`) and English (`en`) with natural, idiomatic phrasing rather than stiff literal translations.
- **Capitalization**: Sentence case across all English headings, buttons, tabs, and form labels (`Copy address`, `Show driver`, `Offline travel vault`).
- **Terminology**: Use consistent canonical nouns: `地點` / `Place` (saved venue), `私密筆記` / `Private note` (user-authored personal note, strictly stripped of machine-imported `Source URL:` / `Venue name:` / `Highlight:` metadata), `旅程` / `Trips`, `紀錄` / `Memory`, `排行程` / `Plan`. Retire legacy terms (`手帳`, `Savvy ✨`).
- **Button & Action Labels**: Concrete verb-outcome labels (`複製地址` / `Copy address`, `給司機看` / `Show driver`, `排行程` / `Plan`, `回復購買` / `Restore purchases`). Avoid platform-locked taxi brand names on universal copy actions.
- **Empty, Loading & Error States**: Empty states offer immediate, concrete next actions (paste a social/map link or import the curated Taipei/Shanghai starter pack). Offline Vault status reports only durable records verified from `SaveLocalVaultService` — never disguises failed or empty local storage as cached.
- **Numbers & Units**: Always use tabular digits (`40 間 · 想去 39`, `已存 42 / 500`, `1.4 km`) with single-line truncation protection (`.lineLimit(1)`) on compact action pills.

## Components

Core component tokens reference the canonical color, typography, radius, and spacing scales above so every surface stays single-source:

- **Primary CTA (`button-primary`)**: Full-width `#111111` capsule (`52px` height) with `#FFFFFF` semibold label and `press` (`160ms`) `scale(0.97)` feedback.
- **Secondary CTA (`button-secondary`)**: `#F2F2F5` capsule (`48px`–`50px` height) with `#111111` label and `0.5pt` `#E5E5EA` hairline border (e.g., Google Sign-In, secondary actions).
- **Compact Action Pill (`pill-action`)**: Single-line `#111111` or `#F2F2F5` capsule (`44px` minimum hit area, `.lineLimit(1)`) used for Trips `排行程`, Map quick scope (`全部 / 想去 / 🔥 熱議`), and Place Detail `想去 / 去過`.
- **Grouped Surface Card (`card-surface`)**: `#F2F2F5` container with `20px` continuous corners, `18px` padding, and `0.5pt` `#E5E5EA` hairline border (Profile cards, From Social card, Private Note card, Share Extension cards, Paywall plan cards).
- **Cutout Elevated Card (`card-cutout`)**: `#FFFFFF` container anchored on `#F7F5F0` with `24px` continuous corners and `20px` padding (Sign-In action card).
- **Wordmark Pill (`badge-wordmark`)**: Compact `#FADCE8` capsule with `#4946C7` text/mark used solely for the `Savvy` brand pill in Share Extension and Paywall headers.
- **Taxi Card (`card-taxi`)**: Full-screen high-contrast monochrome sheet (`#FFFFFF` canvas, `#111111` extra-large local venue name and address, single-tap universal `複製地址` / `Copy address` CTA).
- **Map Photo Pin (`pin-map-photo`)**: `40px` circular photo pin (`54px` active) with crisp `2pt` `#FFFFFF` rim, populated strictly from map-safe non-Google photo sources.
- **Destructive Action (`button-destructive`)**: `#C5221F` text/icon row inside grouped Account settings for `登出` / `Sign out` and `刪除帳號` / `Delete account` (`5.32:1` contrast on `#F2F2F5`, App Store Guideline 5.1.1(v)).

```yaml
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.full}"
    height: "{spacing.cta-height}"
    padding: "{spacing.md}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.full}"
    height: "50px"
    padding: "{spacing.md}"
  pill-action:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.label-md}"
    rounded: "{rounded.full}"
    height: "{spacing.touch-min}"
    padding: "{spacing.sm}"
  pill-action-active:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label-md}"
    rounded: "{rounded.full}"
    height: "{spacing.touch-min}"
    padding: "{spacing.sm}"
  card-surface:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.body-md}"
    rounded: "{rounded.lg}"
    padding: "{spacing.card-padding}"
  card-cutout:
    backgroundColor: "{colors.cutout-card}"
    textColor: "{colors.ink}"
    typography: "{typography.body-md}"
    rounded: "{rounded.xl}"
    padding: "{spacing.lg}"
  screen-cutout-entry:
    backgroundColor: "{colors.cutout-canvas}"
    textColor: "{colors.ink}"
    typography: "{typography.headline-display}"
    padding: "{spacing.lg}"
  sticker-cutout:
    backgroundColor: "{colors.cutout-rim}"
    rounded: "{rounded.lg}"
    padding: "{spacing.xs}"
  caption-muted:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.muted}"
    typography: "{typography.body-sm}"
  divider-hairline:
    backgroundColor: "{colors.hairline}"
    height: "1px"
  badge-wordmark:
    backgroundColor: "{colors.brand-blush}"
    textColor: "{colors.brand-indigo}"
    typography: "{typography.label-sm}"
    rounded: "{rounded.full}"
    padding: "{spacing.sm}"
  overlay-heat-zone:
    backgroundColor: "{colors.heat-coral}"
    textColor: "{colors.ink}"
    typography: "{typography.label-sm}"
    rounded: "{rounded.full}"
    padding: "{spacing.sm}"
  pin-map-photo:
    backgroundColor: "{colors.canvas}"
    rounded: "{rounded.full}"
    size: "40px"
  pin-map-photo-active:
    backgroundColor: "{colors.canvas}"
    rounded: "{rounded.full}"
    size: "54px"
  button-destructive:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.destructive}"
    typography: "{typography.label-md}"
    rounded: "{rounded.md}"
    height: "{spacing.touch-min}"
    padding: "{spacing.md}"
```

## Do's and Don'ts

### Do

- **Do** keep core app screens strictly on the Edits Monochrome Gallery palette (`#FFFFFF` canvas, `#F2F2F5` cards, `#111111` ink, `#6E6E73` muted) so saved venue photography stands out.
- **Do** reserve the Cutout Editorial warm ivory canvas (`#F7F5F0`) and die-cut photo stickers strictly for Onboarding and Sign-In so first-run entry feels seamless and unmistakable.
- **Do** enforce `>= 44pt` touch targets, `.monospacedDigit()` on all numbers/counters/prices, WCAG AA contrast (`>= 4.5:1`), and `accessibilityReduceMotion` everywhere.
- **Do** use compact host badges (`instagram.com`, `threads.net`, `maps.google.com`) instead of dumping raw 500-character URLs into UI chrome, and mint short `https://savvy.jeezlabs.io/p/<code>` share links.
- **Do** preserve strict Google G6 isolation on MapKit pins and report honest local `SaveLocalVaultService` state in the Offline Travel Vault card.

### Don't (Explicit Anti-Patterns Blacklist)

- **Don't** build generic 3-step AI phone-mockup onboarding carousels or synthetic device frames.
- **Don't** apply legacy `#FDEBF2` / `#F26B7E` soft-pink or coral `SaveBrandUI` full-page washes to Paywall, Profile, Share Extension, or core app screens.
- **Don't** apply SF Rounded (`.design(.rounded)`) across UI chrome, cards, or body text.
- **Don't** add eyebrow kickers, decorative stat strips, redundant bookmark buttons that force action pills onto 2 lines, or nested card-inside-card cages.
- **Don't** revive legacy `InkNotebook`, `PocketCity`, `Atlas` dotted-scrapbook, or `Doodle` themes in shipping product flows.
- **Don't** animate from `scale(0)` or add idle bobbing/floating loops.
- **Don't** leak machine-imported metadata (`Source URL:`, `Venue name:`, `Highlight:`) into user-facing `私密筆記` fields.

## Archive Boundary

Historical visual reference baselines under `Reference/InkNotebook` remain archived strictly as test fixtures (`pending founder approval` legacy baseline guard) and are not part of the active shipping Savvy design system.
