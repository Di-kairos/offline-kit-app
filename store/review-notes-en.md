# App Review Notes — English · Digital Ark: Offline Kit

Поле «Notes» в App Store Connect (лимит 4000 байт). Статус: **v1 (S16): шаги пройдены в приложении (D-030), сверено повторно после D-031/D-032 (D-033).**
Основание — `docs/SPEC.md` §9; факты сверены с кодом и каталогом на 2026-12-28. Вход и демо-аккаунт не нужны.
Текст ниже черты — то, что вставляется в поле.

---

Digital Ark helps a person prepare an offline library while they still have internet. No account or purchases: every feature is free from first launch.

WHAT THE APP DOES ITSELF (Guideline 4.2)
Not a list of links. The app:
1. reads the Mac's chip, memory and free disk space (This Mac);
2. lays out the space the user sets aside: which knowledge archives fit and which AI model suits the memory (My Kit);
3. downloads the archives itself, supports resuming and checks each completed archive against the SHA-256 checksum Kiwix publishes (Downloads);
4. keeps a checklist for testing the kit with Wi-Fi off (Offline Check);
5. keeps a collection checklist with PDF and CSV export (Your Collection) and a map of where important keys are kept (Keys).

HOW TO TEST (fresh install, internet required)
1. Open This Mac. Click Choose Disk… and select an empty writable folder on a local disk with at least 5 GB free. Set "Space for the kit" to about 5 GB.
2. Open My Kit. Select "No AI model". Keep only "Appropedia: water, energy, self-made solutions" checked. Confirm the download button shows 1 archive (about 580 MB), then click it.
3. Open Downloads: progress and the server sending the file are shown; the result is "Downloaded and checked". Pause and Resume work. If you quit while it is running and relaunch, it resumes where the server allows it, otherwise it may restart. A download you paused stays paused.
4. The finished .zim file is in the folder you chose. It opens in Kiwix, a separate app; neither Kiwix nor LM Studio is needed for this flow.

AI MODEL (Guidelines 1.1, 2.5.2)
The app does not run, download or bundle any AI model and generates no content. It recommends a compatible model or lets the user choose one from its catalog, and for models that fit shows setup steps for LM Studio, a separate app the user installs on their own. Automatic recommendations need Apple silicon, at least 16 GB of memory and enough disk space; the rest works on any supported Mac.

DOWNLOADED CONTENT (Guidelines 2.5.2, 5.2.2)
Archive downloads are .zim data files. Nothing downloaded is executed; the catalog contains no code or commands. Licenses recorded in the catalog: Wikipedia, Wiktionary, Wikivoyage and Appropedia (CC BY-SA 4.0), Stack Exchange sites (CC BY-SA), Project Gutenberg (public domain in the US).

YOUR COLLECTION (Guideline 5.2.3)
Built-in lists contain metadata only: titles, creators, years, genres. Users add their own files. No media downloads, covers, lyrics, streams or player. "Find in Apple Music" and "Find in Spotify" open an external search link only when clicked.

KEYS
A map for recording where things are kept, for example "Where is the key to unlock this Mac's disk (FileVault)?". The app tells users not to enter passwords or codes. It is stored in one Keychain item on this Mac, is not synced, and opens with Touch ID or the Mac password.

NETWORK AND PRIVACY
The app contacts di-kairos.github.io for its catalog, opds.library.kiwix.org for archive releases, download.kiwix.org and lb.download.kiwix.org for download metadata, and the HTTPS mirrors listed by Kiwix or other HTTPS servers they redirect to. No analytics, telemetry or accounts. Hardware details are never sent over the network; the kit summary the user may save as a file includes them. Privacy Policy: https://di-kairos.github.io/offline-kit-site/privacy.html

OTHER
- "Music" on Overview opens Rubis, the developer's own music player, if installed; otherwise a click opens its download page externally.
- Idle system sleep is prevented only during downloads and verification.
- Sandbox: user-selected folder with an app-scoped bookmark, outgoing network, Keychain, printing (used for the Keys map). Collection PDF and CSV files are generated locally and saved through the system file exporter.
- Digital Ark is independent of Kiwix, Wikipedia and LM Studio.
- Kiwix confirmed by email (contact@kiwix.org, 30 December 2026, ticket 166390) that Digital Ark may mention Kiwix and download archives through its catalog and mirrors. The email is available on request.

Contact: allregdata@proton.me
