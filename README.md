# Digital Ark: Offline Kit

A free macOS app that helps you prepare an offline library while you still have internet.

It measures your Mac (chip, memory, free space on the system disk or an external drive), shows which offline
archives fit, downloads them in one queue and checks each file against its published checksum. On Apple silicon
with 16 GB or more, it also recommends a local AI model that fits your memory and walks you through setting it up.

The archives open in [Kiwix](https://kiwix.org); the AI model runs in [LM Studio](https://lmstudio.ai).
Both are free and installed separately.

## What it does

- **My Mac** — hardware scan, or enter the numbers by hand to plan for another computer.
- **Plan** — one AI model with the reason it was picked; offline archives by priority (medicine, Wikipedia in your
  language, home repair, dictionaries, books) with sizes, and what doesn't fit.
- **Downloads** — archives up to 127 GB straight to the drive you chose; keeps going with the window closed, resumes
  where the server allows it, verifies every finished file.
- **Digital Ark** — four lists of 50 works (world music, classical, films, books), titles and creators only, as a
  checklist of what you own. Add your own titles, print the whole Ark as a PDF, save it as a table (CSV for Google
  Sheets, Numbers or Excel), or export your collection as a file and import it on another Mac.
- **Check** — turn off Wi-Fi and confirm an article opens, the model answers and maps work on your phone.

Everything is free: no ads, no accounts, no in-app purchases.

## Privacy

Your Mac's hardware details never leave it. No analytics, no telemetry, no accounts. The app connects only to the
catalog (GitHub Pages), the Kiwix catalog (`opds.library.kiwix.org`) and the archive servers (`download.kiwix.org`
and mirrors). Those servers see your IP address and what you download.

## Build from source

Requires macOS 14+, Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open OfflineKit.xcodeproj
```

Tests: `swift test` in `KitCore/`, and `xcodebuild test -project OfflineKit.xcodeproj -scheme OfflineKit -destination 'platform=macOS'`.

Project docs are in Russian: `docs/SPEC.md` (specification), `DECISIONS.md` (decision log), `PROGRESS.md`.

## Content and licenses

- Code: [MIT](LICENSE).
- The catalog lists only archives whose licenses allow redistribution; each archive keeps its own license.
- Digital Ark lists are built from [Wikidata](https://www.wikidata.org) and [Open Opus](https://openopus.org)
  data (CC0). Titles and creators only — no media, no download sources.
- Medical archives are reference content, not medical advice.

Kiwix, Wikipedia and LM Studio are trademarks of their respective owners. This project is independent and is not
affiliated with or endorsed by them.
