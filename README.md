# Digital Ark: Offline Kit

A free macOS app that helps you prepare an offline library while you still have internet.

It measures your Mac (chip, memory, free space on the system disk or an external drive), shows which offline
archives fit, downloads them in one queue and checks each file against its published checksum. On Apple silicon
with 16 GB or more, it also recommends a local AI model that fits your memory and walks you through setting it up.

The archives open in [Kiwix](https://kiwix.org); the AI model runs in [LM Studio](https://lmstudio.ai).
Both are free and installed separately.

## What it does

- **Overview** — the rooms of the Ark in one place: Knowledge (archives on your drive), Your Collection, Music
  (opens [Rubis](https://github.com/Di-kairos/rubis-releases/releases/latest), a separate player) and Keys
  (locked until Touch ID; the encrypted safe is made with the separate Paranoid Tools app).
- **This Mac** — hardware scan, or enter the numbers by hand to plan for another computer.
- **My Kit** — one AI model with the reason it was picked; offline archives by priority (medicine, Wikipedia in your
  language, home repair, dictionaries, books) with sizes, and what doesn't fit.
- **Downloads** — archives up to 127 GB straight to the drive you chose; keeps going with the window closed, resumes
  where the server allows it, verifies every finished file.
- **Your Collection** — four lists (world music, classical, films, books), 4,600 works in all: 50 per genre in the
  music lists, 100 per genre in films and books. Titles and creators only, as a checklist of what you own. Add your own titles, print the whole collection as a PDF, save it as a table (CSV for Google
  Sheets, Numbers or Excel), or export your collection as a file and import it on another Mac.
  Albums from Rubis can be marked from a list saved in Rubis.
- **Offline Check** — turn off Wi-Fi and confirm an article opens, the model answers and maps work on your phone.

Everything is free: no ads, no accounts, no in-app purchases.

## Privacy

Your Mac's hardware details never leave it. No analytics, no telemetry, no accounts, no connection log. The app
connects only to:

- the catalog of models and archives (`di-kairos.github.io`) — on its own, at launch;
- the Kiwix catalog (`opds.library.kiwix.org`) — when you add an archive; the archive's name is sent;
- the archive servers (`download.kiwix.org`, `lb.download.kiwix.org` and mirrors from the Kiwix `.meta4` list, HTTPS
  only, up to 5 redirects, each checked) — only after you click Download Archives; unfinished downloads continue on
  their own at launch, when the network returns and when the disk is connected again. The server actually sending the file is shown in Downloads.

Links open in your browser only when you click them: `apps.apple.com`, `browse.library.kiwix.org`, `github.com`,
`huggingface.co`, `kiwix.org`, `library.kiwix.org`, `lmstudio.ai`, `music.apple.com`, `open.spotify.com`, `organicmaps.app`. "Find in Apple Music" and "Find in Spotify" in the music lists put the title and artist of the item you clicked into the link
(`music.apple.com`, `open.spotify.com`) — for an item you added yourself, its name, which can be a file name. This is the only time anything from your collection leaves the Mac; the app sends nothing itself and marks nothing as yours. Every server sees your IP address
and what you request. These connections have no switch in the app: to stay offline, disconnect the Mac from the network (Wi‑Fi and cable). The same list is
in the app under **Check It Yourself**.

## Check it yourself

Every archive is compared with the SHA-256 checksum Kiwix publishes in its `.meta4`. The app shows the checksum and
the date of the last check, and can check again. Without the app: `shasum -a 256 <file>` and compare with the
`.sha256` file next to the archive on `download.kiwix.org`. What this doesn't prove: if the Kiwix server itself were
replaced, the checksum would be replaced along with the archive.

The app is distributed through the Mac App Store; Apple re-signs it, so the checksum of our build won't match your
copy. You can check Apple's signature, the identifier and the version:

```sh
A="/Applications/Digital Ark.app"; codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9] exists and identifier "com.dikairos.digitalark"' "$A" && echo "signature: Mac App Store, com.dikairos.digitalark" && plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist" && plutil -extract CFBundleVersion raw "$A/Contents/Info.plist"
```

If the app isn't in Applications, change the path after `A=`. A genuine copy prints the signature line, the version and
the build number. "No such file" means the app wasn't found, not that it's fake; any other error means the check
failed. We don't
promise an exact match between your own build and the App Store version.

## What we don't promise

- We don't check what the archives say. Their authors are responsible for the content.
- The AI model makes mistakes and makes things up. Check anything important.
- We don't make backups. If the disk breaks, download the archives again and restore the collection from your export.
- The Keys map lives only on this Mac, in the Keychain, and doesn't sync. Anyone who knows this Mac's login password
  can see it.
- We don't promise that an archive you need will still be on the Kiwix servers tomorrow.
- The collection is a list of what's worth having. The app doesn't download music, films or books.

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
- Collection lists are built from [Wikidata](https://www.wikidata.org) and [Open Opus](https://openopus.org)
  data (CC0). Titles and creators only — no media, no download sources.
- Medical archives are reference content, not medical advice.

Kiwix, Wikipedia and LM Studio are trademarks of their respective owners. This project is independent and is not
affiliated with or endorsed by them.
