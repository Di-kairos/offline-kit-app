# SESSION_08_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-019, D-020, D-021
2. `progress-report-session07.md`
3. `tools/lists_pick.json`, `tools/build_lists.py`, `catalog/lists/genres.json`

## Состояние на старт
`main` код `4a84a2f` (fix: Keys "Saved" timer holds only its own indicator) + handoff. `xcodebuild test` OfflineKit
57/57; `swift test --package-path KitCore` 104/104. Музыка 422 позиции, заполнены 8 из 15 жанров.

## Фокус S08
1. Заполнять музыку по одному жанру — электроника, хип-хоп, авторская песня, африканская популярная, театр и кино,
   регги и Карибы, кантри.

   Порядок на каждый жанр:
   1. Codex (t8t) пишет черновик из 50 альбомов.
   2. Antigravity (t8v) проверяет факты с источниками, QID от него не брать.
   3. Поиск в Wikidata (P175 + тип альбома), спорные QID проверить по меткам.
   4. `python3 tools/build_lists.py`, тесты.
   5. Коммит `feat: Ark <genre> shelf filled to 50 albums`, затем отдельный коммит PROGRESS.
2. Затем классика, книги и фильмы по жанрам. PDF и CSV — группировка по жанрам.
3. «Ключі» — повторное ревью Codex, ручная проверка Touch ID и печати (с Di-kairos).

## Ждёт Di-kairos
- Шапка ковчега и обложка PDF без «сто»;
- название приложения;
- удаление тестовых архивов;
- VM macOS 14;
- печать PDF.
