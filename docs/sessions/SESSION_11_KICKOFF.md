# SESSION_11_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-019, D-023; ark-hub D-006, D-007
2. `progress-report-session10.md` (процесс полок и находки), `progress-report-session09.md`
3. `tools/lists_pick.json`, `tools/build_lists.py`, `catalog/lists/genres.json`

## Состояние на старт
`main` `c1e8946` (код `7084883` feat(lists): Russian titles and names for the Digital Ark lists (D-023)) + handoff.
`swift test --package-path KitCore` 117/117; `xcodebuild test` OfflineKit 80/80 (Mac разблокирован — иначе Keychain -25308).
Музыка 607 позиций, 12 из 15 жанров; последняя полка — `4971b1a` feat: Ark stage and screen shelf filled to 50 albums.

## Фокус S11
1. Музыка по одному жанру: африканская популярная (4/50), регги и Карибы (2/50), кантри (1/50). На жанр:
   1. Исключения: авторы из `lists_pick.json` (music) + `catalog/lists/music.json` (5 позиций без creator)
      + `catalog/lists/classical.json` — в файл в scratchpad.
   2. Codex (вкладка, `gpt-6.2-sol`, read-only) — черновик, разделитель `|`.
   3. Antigravity (окно проекта) — факты, OK/FIX/DROP с заменами.
   4. Wikidata: один SPARQL по меткам исполнителей/альбомов; нет альбома — `ark:<slug>`.
   5. Вставка по году, `python3 tools/build_lists.py music`, тесты, `feat: Ark <genre> shelf filled to 50 albums`,
      `docs(progress): bump head`. Aliases — для тегов не латиницей.
   6. Новые позиции: ru-поля (D-023) — по образцу параллельной сессии, если для новых записей это требуется.
2. Затем классика, книги, фильмы по жанрам; PDF и CSV — группировка по жанрам.
3. «Ключі» — повторное ревью Codex; ручная проверка Touch ID и печати (с Di-kairos).

## Ждёт Di-kairos
- ручная проверка импорта из Rubis;
- название приложения; удаление тестовых архивов; VM macOS 14; печать PDF.
