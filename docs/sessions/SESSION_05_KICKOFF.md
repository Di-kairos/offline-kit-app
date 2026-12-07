# SESSION_05_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-009, D-010
2. `progress-report-session04.md`
3. `docs/SPEC.md` §3, §6 (загрузчик), §7 (сеть и приватность), §9 (App Review)
4. `docs/PLAN.md` Pack 5 (остаток), Pack 6
5. `OfflineKit/DownloadQueue.swift`, `OfflineKit/AppModel.swift`, `store/listing-en.md`

## Состояние на старт
`main` `fcbb26d` (fix: Codex delta review — queue, placeholder, limits) + docs/handoff.
`swift test --package-path KitCore` 104/104; `xcodebuild test` OfflineKit 17. Release-сборка в песочнице проверена вживую
на exFAT и на внешнем APFS (37 ГБ, SHA-256 совпал).

## Фокус S05
1. Решения Di-kairos по найденному в живых проверках: автопродолжение после подключения диска, запоминать отведённое
   место, стейл-баннер диска; затем реализовать выбранное.
2. Остаток Pack 5: сон Mac посреди загрузки, первый запуск без сети, macOS 14 (VM или вторая машина), пробная печать PDF.
3. Подготовка Pack 6: сайт каталога (сейчас 404), privacy policy URL, название и bundle id.
4. Публикация — только по «публикуй».

## Ждёт Di-kairos
- Удалить тестовые архивы с Fortress (~41 ГБ, перенос в `_To_delete/`).
- Название: «Цифровой ковчег» / Digital Ark — да/нет.
- Финал листинга `store/listing-en.md` v4; отложенные UX-пункты аудита.

## Готово, когда
Остаток Pack 5 проверен запуском; решения по UX внесены; сайт каталога отдаёт `catalog.json`.
