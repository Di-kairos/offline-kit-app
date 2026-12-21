# SESSION_13_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-020, D-025, D-026
2. `progress-report-session12.md`
3. Код «Ключів»: `OfflineKit/Keys*.swift`, `OfflineKitTests/KeysMapTests.swift`

## Состояние на старт
`main`: код `d2a3930` test: the Ark folder still opens after it is moved elsewhere (Pack 5A.5) + handoff.
`swift test --package-path KitCore` 131/131; `xcodebuild test` OfflineKit 88/88 (Mac разблокирован — иначе
Keychain -25308). Цифры — из параллельной сессии ark-hub S11, в S12 не перепрогонялись.
Ковчег: 4600 позиций, PDF и CSV по жанрам (`85e0753`), книги и фильмы сверены с Wikidata (`201002a`).

## Фокус S13
1. «Ключі» — повторное ревью Codex (`gpt-6.3-astra` xhigh, adversarial: Keychain, Touch ID).
2. Ручная проверка Touch ID и печати карты ключей (с Di-kairos).
3. Бэклог CSV/PDF: ячейка с ведущим переводом строки в фильтре формул; заголовок раздела последней строкой
   страницы содержания.

## Ждёт Di-kairos
- PDF: подзаголовок обложки «По сто произведений в каждом разделе» (устарел), строка «Каждый жанр идёт…»,
  выбор объёма печати (160 страниц);
- правило года для пьес (премьера или издание) и рукописей (создание или первая печать);
- правило «один фильм на режиссёра»;
- тексты 5A.3 и 5A.4; перенос папки ковчега на другой Mac без сети;
- импорт из Rubis; удаление тестовых архивов; VM macOS 14; печать PDF.
