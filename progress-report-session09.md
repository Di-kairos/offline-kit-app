# progress-report-session09 — offline-kit-app

Сессия 09 (2026-12-14 … 2026-12-15). Параллельно в этом репо шли сессии ark-hub S04/S05 (Огляд, контракт честности).
Сессия прервалась без закрытия (ноутбук выключился); отчёт восстановлен 2026-12-16 по `git log` и `PROGRESS.md` —
незакоммиченной работы не было, `main` = `origin/main`.

## Сделано
| Что | Коммит |
|---|---|
| D-022: проверка порогов памяти в `models_check.py` | `1543f73` feat(tools): models check flags memory thresholds too low for the file |
| D-022: Context Length для LM Studio в плане | `c28ca31` feat: plan tells which Context Length to set in LM Studio |
| D-022: правило iPhone в SPEC §10 | `3bfd6ee` docs(spec): iPhone model rule — file within 45% of the phone's memory |
| ark-hub S04: «Огляд» — три комнаты ковчега | `236c01c` feat: Overview shows the three rooms of the Ark |
| «Авторська пісня і фолк-відродження» 50/50, музыка 561 | `705f169` feat: Ark singer-songwriter shelf filled to 50 albums |
| ark-hub S04: экран «Перевір сам» (D-008 ark-hub) | `fb12bc5` feat: Check It Yourself screen (honesty contract v1, ark-hub D-008) |
| ark-hub S05: единый статус проверки (Codex major 1) | `33f5ae2` fix: Downloads and Overview never show a failed re-check as checked |
| ark-hub S05: перерванная проверка не возвращает старый результат (Codex major 2) | `b764eee` fix: a re-check that can't be saved never brings back the old result |

## Проверено (2026-12-16, HEAD `77a2644` = код `b764eee`)
- `swift test --package-path KitCore` — 116/116.
- `xcodebuild test` OfflineKit — 68/68, TEST SUCCEEDED.

## Ключевые решения и находки
- Bob Dylan остался в роке (одно произведение на автора) — в авторской песне вместо него Phil Ochs.
- «Перевір сам»: тексты uk/en утверждены Di-kairos 2026-12-15; ревью Codex 3 круга (потолок): Block закрыт, Needs changes.
- `xcodebuild` пишет «CoreSimulator is out of date» — на macOS-тесты не влияет.

## Осталось
- «Перевір сам», остаток ревью Codex: (3) хранить UUID тома в `QueueItem` — тот же путь на другом томе снимает
  несовпадение; (4) `open()` + хеш на MainActor → в фон, `O_NONBLOCK` + `fstat`; minor: инструкция перезагрузки,
  Job token/attempt при том же TaskID, редирект вне списка зеркал, тесты причин `noDiskChosen/noFolderAccess/noFileAccess`.
- Новая строка uk «перевірку перервано» (`b764eee`) ждёт взгляда Di-kairos.
- Музыка, 4 жанра: театр и кино 4/50, африканская популярная 4/50, регги и Карибы 2/50, кантри 1/50.
- Затем классика, книги, фильмы; PDF/CSV по жанрам. «Ключі» — повторное ревью Codex, Touch ID и печать вручную.
- Ждёт Di-kairos: проверка импорта из Rubis, название, удаление тестовых архивов, VM macOS 14, печать PDF.
