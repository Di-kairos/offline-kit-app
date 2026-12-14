# progress-report-session08 — offline-kit-app

Сессия 08 (2026-12-09 … 2026-12-14). Параллельно шла сессия связки Rubis → ковчег (ark-hub D-006).

## Сделано
- Музыка ковчега: 10 из 15 жанров заполнены 50/50, музыка — 516 позиций.

  | Жанр | Коммит |
  |---|---|
  | электроника | `a42a20d` feat: Ark electronic shelf filled to 50 albums |
  | хип-хоп | `5a0d23b` feat: Ark hip-hop shelf filled to 50 albums |

  Процесс на жанр: черновик 47 альбомов — Codex (окно проекта), факты — Antigravity, ID — Wikidata
  (поиск по названию + тип альбома, спорные — SPARQL по P175 исполнителя), `build_lists.py`, тесты.
- Параллельная сессия (Rubis → ковчег, ark-hub D-006): `496b8e9` разбор ark-album-list v1 в KitCore, `2739756` импорт
  с предпросмотром, `f53f5de` тексты и порядок после walkthrough, `7fa309e` aliases для 20 позиций.

## Проверено
- `swift test --package-path KitCore` 112/112; `xcodebuild test` OfflineKit 59/59 (HEAD `7fa309e`).
- Каждый новый альбом: QID проверен по API Wikidata (исполнитель, дата, тип), позиции без QID — `ark:<slug>` с
  подтверждением по вебу/Antigravity.

## Ключевые решения и находки
- Antigravity 2026-12-09 отвечал `FAILED_PRECONDITION: User location is not supported` — электроника проверена через
  Wikidata + веб-поиск; к хип-хопу снова работал.
- Antigravity ошибается и в годах: N.W.A «Straight Outta Compton» — оставлен 1988 (Wikidata, Wikipedia), не 1989.
- Микстейпы не берём: Danny Brown «XXX» → «Atrocity Exhibition» (2016). Mr. Fingers «Amnesia» — 1989.
- Вставка в `lists_pick.json` — перед первой записью с годом больше; записи без `year` (год из Wikidata) не считать нулём.
- 9 тестов «Ключів» падали с -25308 (errSecInteractionNotAllowed) при заблокированном Mac; на разблокированном — 59/59.
  Перед `xcodebuild test` Mac должен быть разблокирован.

## Осталось
- Музыка, 5 жанров: авторская песня 5/50, театр и кино 4/50, африканская популярная 4/50, регги и Карибы 2/50,
  кантри 1/50. Новым полкам — aliases в `lists_pick.json`, если тег альбома в Rubis не совпадает с title/creator.
- Затем классика, книги, фильмы по квотам D-019; PDF и CSV по жанрам.
- «Ключі»: повторное ревью Codex, ручная проверка Touch ID и печати.
- Rubis → ковчег: ручная проверка Di-kairos (экспорт → импорт → сколько нашлось).
- Ждёт Di-kairos: шапка ковчега и обложка PDF без «сто»; название; удаление тестовых архивов; VM macOS 14; печать PDF.
