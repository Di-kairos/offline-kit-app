# SESSION_01_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` (D-002 — итог аудита Codex)
2. `docs/SPEC.md` — целиком; §6 — протокол загрузки
3. `docs/PLAN.md` — роли, паки, сессии
4. Контент: `/Volumes/X10 Pro/projects/offline-kit/` (README, `full-kit.md`, `kiwix.txt`)
5. Образец сборки и подписи: `/Volumes/X10 Pro/projects/notebook-pdf/` (`project.yml`)

## Фокус S01 — Pack 0 (`docs/PLAN.md` §3)
1. **0a. Spike** в `spike/`: подписанное мини-приложение с песочницей, семь проверок. Каждый результат — в
   `DECISIONS.md` с фактическим выводом.
2. **0b. Контракты** `KitCore/Sources/KitCore/Contracts/`: типы, единицы, ошибки, сигнатуры. `swift test` проходит.
3. Стоп-гейт: скан (обязательная часть), bookmark или докачка не работают → стоп, вопрос оператору.

Кода экранов и модулей `KitCore` в S01 нет — это S02 и S03.
Модель ведущего — Opus (незнакомая зона: песочница, докачка). Субагенты S01 не нужны, кроме проверки названий (Haiku).
