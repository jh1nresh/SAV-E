# Savvy

Savvy is a private place-memory app for iOS. It turns travel and food clues into user-confirmed **Map Stamps** with evidence receipts.

```text
Source clue → Review candidate → User confirmation → Map Stamp
```

## Repository map

| Area | Purpose |
|---|---|
| [SAV-E/](SAV-E/) | SwiftUI app: Ink notebook views, models, services, and App Intents |
| [SAV-EShared/](SAV-EShared/) | Parsers and configuration shared by native targets |
| [SAV-EShareExtension/](SAV-EShareExtension/) | Capture URLs and text from other apps |
| [SAV-EClip/](SAV-EClip/) | App Clip share previews ([DESIGN-CLIP.md](DESIGN-CLIP.md)) |
| [backend/](backend/README.md) | TypeScript API, Postgres schema, and backend tests |
| [save-rn/](save-rn/) | Expo web fallback for share, referral, and list routes |
| [services/evidence-rubric/](services/evidence-rubric/) | Source-evidence evaluation service |
| [Tests/](Tests/) · [fixtures/](fixtures/) | Native, CI contract, and regression tests |
| [scripts/](scripts/) | Build, configuration, release, and verification helpers |

## Entry points

- [project.yml](project.yml) owns XcodeGen targets (`SAV-E` scheme).
- [AGENTS.md](AGENTS.md) and [backend/AGENTS.md](backend/AGENTS.md) define product boundaries and verification commands.
- [DESIGN.md](DESIGN.md) owns design intent; [Color+Theme.swift](SAV-E/Extensions/Color+Theme.swift) owns palette values.

## License

Private — All rights reserved.
