# SESSION_15_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-020 (Pack 2.5), D-025
2. `progress-report-session14.md`
3. Код: `OfflineKit/KeysView.swift`, `OfflineKit/KeysMap.swift`

## Состояние на старт
`main`: код `4159296` fix(check-it-yourself): mark Terminal disclosures as for experts (параллельная сессия ark-hub S13)
+ handoff. Последняя фича S14 — `9fbaea0` fix: CSV formula guard catches a leading line break; a section title never
ends a contents page.
`xcodebuild test` OfflineKit 96/96 на `9fbaea0` (Mac разблокирован — иначе Keychain -25308); на `4159296` — 96/96 по
записи параллельной сессии. `swift test --package-path KitCore` 131/131 — цифра из S12.

## Фокус S15
1. Ручная проверка с Di-kairos: Touch ID, печать памятки, правки Pack 2.5 (слишком длинный свой вопрос; текст
   вопроса после сбоя; ошибка у флажков).

## Не закрыто
- Состязательное ревью «Ключів»: Codex `gpt-6.3-astra` отказался искать обходы защиты, сделал только сверку
  инвариантов по коду. Что не подтверждено — в D-020, Pack 2.5.

## Ждёт Di-kairos
- PDF: подзаголовок обложки «По сто произведений в каждом разделе» (устарел), строка «Каждый жанр идёт…»,
  выбор объёма печати (160 страниц);
- правило года для пьес и рукописей; правило «один фильм на режиссёра»;
- тексты 5A.3 и 5A.4; перенос папки ковчега на другой Mac без сети;
- импорт из Rubis; удаление тестовых архивов; VM macOS 14; печать PDF.
