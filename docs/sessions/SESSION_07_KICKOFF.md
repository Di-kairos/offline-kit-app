# SESSION_07_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-013, D-017, D-018
2. `progress-report-session06.md`
3. `docs/PLAN.md` Pack 5B, Pack 5A
4. `tools/lists_pick.json`, `tools/build_lists.py`, `catalog/lists/*.json`, `OfflineKit/ListsView.swift`, `OfflineKit/ArkPDF.swift`

## Состояние на старт
`main` код `e5f1c5d` (feat: pin the download bar to the bottom of My Kit) + handoff. `swift test --package-path KitCore`
104/104; `xcodebuild test` OfflineKit 26/26. Запуск: `open …/OfflineKit.app --args -section
overview|myMac|kit|downloads|check|ark|manifesto -appearance light|dark`.

## Фокус S07
1. Pack 5B (D-018): ковчег по жанрам — сначала структура (раздел → жанры, раскрываются), затем наполнение по одному
   жанру. Первый шаг — найти полные списки жанров (музыка, литература, фильмы) по признанным классификациям, чтобы
   покрывали всё поле; жанры Di-kairos — пример, не финал. Antigravity — источники, Codex — второе мнение, утверждает
   Di-kairos. Спросить: классика — тоже по жанрам? музыка 50 / книги и фильмы 100 — так и задумано?
2. Всё обсуждать с Codex (t8t) и Antigravity (t8v) до коммита.
3. Pack 5A.3–5A.5 — после 5B или по решению Di-kairos.

## Ждёт Di-kairos
Название приложения; удаление тестовых архивов; VM macOS 14; печать PDF; «Ковчег» выше в сайдбаре.

## Экосистема «Ковчег» — проект-хаб `ark-hub`
Модель и решения экосистемы живут в `/Volumes/X10 Pro/projects/ark-hub/` (`docs/ECOSYSTEM.md`, `DECISIONS.md`).
Первая связка — «Ключі» в Offline Kit (ark-hub D-003): ждёт утверждения шаблона Di-kairos, код — после.
