# SESSION_14_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-020 (Pack 2.5), D-025
2. `progress-report-session13.md`
3. Код: `OfflineKit/KeysView.swift`, `OfflineKit/KeysMap.swift`; для бэклога — экспорт CSV и PDF ковчега

## Состояние на старт
`main`: код `64e9084` fix: Check It Yourself texts after proofreading in en, ru and uk (параллельная сессия) + handoff.
Последняя фича S13 — `7e3f9f9` fix: Keys keep the draft and the new question when a save fails.
`xcodebuild test` OfflineKit 93/93 на `7e3f9f9` (Mac разблокирован — иначе Keychain -25308); на `64e9084` в S13
не перепрогонялся. `swift test --package-path KitCore` 131/131 — цифра из S12.

## Фокус S14
1. Ручная проверка с Di-kairos: Touch ID, печать памятки, правки Pack 2.5 (слишком длинный свой вопрос; текст
   вопроса после сбоя; ошибка у флажков).
2. Бэклог CSV/PDF: ячейка с ведущим переводом строки в фильтре формул; заголовок раздела последней строкой
   страницы содержания.

## Не закрыто
- Состязательное ревью «Ключів»: Codex `gpt-6.3-astra` отказался искать обходы защиты, сделал только сверку
  инвариантов по коду. Что не подтверждено — в D-020, Pack 2.5.

## Ждёт Di-kairos
- PDF: подзаголовок обложки «По сто произведений в каждом разделе» (устарел), строка «Каждый жанр идёт…»,
  выбор объёма печати (160 страниц);
- правило года для пьес и рукописей; правило «один фильм на режиссёра»;
- тексты 5A.3 и 5A.4; перенос папки ковчега на другой Mac без сети;
- импорт из Rubis; удаление тестовых архивов; VM macOS 14; печать PDF.
