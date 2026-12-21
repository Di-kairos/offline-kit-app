# SESSION_12_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-018, D-019, D-023
2. `progress-report-session11.md` (итог полок, слабые места проверки)
3. `catalog/lists/genres.json`, `tools/build_lists.py`; код вывода PDF/CSV ковчега

## Состояние на старт
`main`: код `990d41e` feat: Ark film shelves filled to 100 films each (16 genres, 1600) + handoff.
`swift test --package-path KitCore` 117/117; `xcodebuild test` OfflineKit 82/82 (Mac разблокирован — иначе Keychain -25308).
Ковчег заполнен: музыка 750 (15×50), классика 550 (11×50), книги 1700 (17×100), фильмы 1600 (16×100).

## Фокус S12
1. Pack 5B: PDF и CSV ковчега — группировка по жанрам (как на экране, D-018).
2. Выборочная проверка годов и uk/ru-названий в книгах и фильмах (проверка Antigravity была слабой: ~1 % правок).
3. «Ключі» — повторное ревью Codex; ручная проверка Touch ID и печати (с Di-kairos).

## Ждёт Di-kairos
- правило «один фильм на режиссёра» — оставить или ослабить;
- ручная проверка импорта из Rubis;
- название приложения; удаление тестовых архивов; VM macOS 14; печать PDF.
