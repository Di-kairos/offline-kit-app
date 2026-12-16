# SESSION_10_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-019, D-022; ark-hub D-006, D-008
2. `progress-report-session09.md`
3. `OfflineKit/CheckYourselfView.swift`, `OfflineKit/DownloadQueue.swift`, `KitCore/Sources/KitCore/Download/Downloader.swift`

## Состояние на старт
`main` код `b764eee` (fix: a re-check that can't be saved never brings back the old result) + handoff.
`swift test --package-path KitCore` 116/116; `xcodebuild test` OfflineKit 68/68 (Mac разблокирован — иначе Keychain -25308).
Музыка 561 позиция, 11 из 15 жанров заполнены.

## Фокус S10
1. «Перевір сам» — закрыть остаток ревью Codex по одному пункту:
   (3) UUID тома в `QueueItem`; (4) `open()` + хеш вне MainActor, `O_NONBLOCK` + `fstat`; затем minor
   (инструкция перезагрузки, Job token/attempt, редирект вне зеркал, тесты причин `noDisk*/noFolder*/noFile*`).
   Каждый пункт — тест, коммит `fix:`, `docs(progress): bump head`.
2. Музыка по жанру: театр и кино (4/50), африканская популярная (4/50), регги и Карибы (2/50), кантри (1/50) —
   процесс как в SESSION_09_KICKOFF (Codex черновик → Antigravity факты → Wikidata → `build_lists.py music` → тесты).
3. Дальше — ru-локаль всего приложения (ark-hub D-007), юзабилити-проход по «Перевір сам».

## Ждёт Di-kairos
- строка uk «перевірку перервано» (`b764eee`);
- ручная проверка импорта из Rubis;
- название приложения; удаление тестовых архивов; VM macOS 14; печать PDF.
