# SESSION_09_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-019, D-020, D-021; ark-hub D-006
2. `progress-report-session08.md`
3. `tools/lists_pick.json`, `tools/build_lists.py`, `catalog/lists/genres.json`

## Состояние на старт
`main` код `7fa309e` (feat(catalog): aliases for Rubis import on 20 Ark items) + handoff. `xcodebuild test` OfflineKit
59/59 (только при разблокированном Mac — иначе Keychain -25308); `swift test --package-path KitCore` 112/112.
Музыка 516 позиций, заполнены 10 из 15 жанров; последний жанр — `5a0d23b` feat: Ark hip-hop shelf filled to 50 albums.

## Фокус S09
1. Музыка по одному жанру: авторская песня (5/50), театр и кино (4/50), африканская популярная (4/50), регги и Карибы
   (2/50), кантри (1/50). На жанр:
   1. Codex (окно проекта) — черновик TSV в scratchpad: artist, album, year, country, subgenre, artist_uk; исполнители
      из `lists_pick.json` исключены; альбом, не микстейп/EP.
   2. Antigravity (окно проекта) — факты с источниками; QID от него не брать. Не отвечает по региону — Wikidata + веб.
   3. Wikidata: поиск по названию + тип альбома; спорные — SPARQL по P175 исполнителя. Нет — `ark:<slug>`.
   4. Вставка по году (перед первой записью с годом больше), `python3 tools/build_lists.py music`, тесты.
   5. Коммит `feat: Ark <genre> shelf filled to 50 albums`, затем `docs(progress): bump head`.
   Aliases для импорта Rubis — если тег альбома не совпадает с title/creator.
2. Затем классика, книги, фильмы по жанрам; PDF и CSV — группировка по жанрам.
3. «Ключі» — повторное ревью Codex; ручная проверка Touch ID и печати (с Di-kairos).

## Ждёт Di-kairos
- ручная проверка импорта из Rubis;
- шапка ковчега и обложка PDF без «сто»;
- название приложения;
- удаление тестовых архивов;
- VM macOS 14;
- печать PDF.
