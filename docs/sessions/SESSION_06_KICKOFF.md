# SESSION_06_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-011…D-014
2. `progress-report-session05.md`
3. `docs/SPEC.md` §3 (вид, «Списки»), §7, §9; `docs/PLAN.md` Pack 5A
4. `OfflineKit/Theme.swift`, `OfflineKit/ListsView.swift`, `OfflineKit/PlanView.swift`, `OfflineKit/ArkFiles.swift`
5. `tools/lists_pick.json`, `tools/build_lists.py` (для D-013)

## Состояние на старт
`main` `d0b0ecb` (feat: Golden Record design, step 1) + docs/handoff. `swift test --package-path KitCore` 104/104;
`xcodebuild test` OfflineKit 26/26. Интерфейс uk + en. Release-сборка: `xcodebuild -configuration Release
-derivedDataPath <scratchpad>/dd`, запуск на экране: `open …/OfflineKit.app --args -section lists|plan|myMac|downloads|check`.

## Фокус S06
1. D-013: черновик +50 в каждый список → Antigravity сверяет факты → Di-kairos утверждает → `lists_pick.json`,
   `build_lists.py`, тест на 100.
2. Дизайн D-014 шаг 2: «План» карточками, полосы места в палитре, остальные экраны; тёмная тема; «Нуль КБ».
3. Pack 5A.3 (поиск Apple Music / Spotify), 5A.4 (выбор модели), 5A.5 (ревью Codex, перенос без сети).
4. Публикация — только по «публикуй»; продвижение — только по «начинаем продвижение».

## Ждёт Di-kairos
- Оценка дизайна ковчега (до переноса на остальные экраны).
- Удалить тестовые архивы (Fortress ~41 ГБ, X10 ` OfflineKit-test` wikibooks 130 МБ) — перенос в `_To_delete/`.
- «Универсальный доступ» для терминала; VM macOS 14 — нужна ли; печать PDF; название приложения.

## Готово, когда
Ковчег по 100 утверждён и в сборке; все экраны в «Золотой пластинке» в обеих темах; 5A.3–5A.5 закрыты.
