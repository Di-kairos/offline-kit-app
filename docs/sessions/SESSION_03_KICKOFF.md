# SESSION_03_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-004 (контракты), D-005 (итог S02)
2. `docs/SPEC.md` §3 (экраны, рисунок), §6 (загрузка), §8 (покупка), §9
3. `docs/PLAN.md` Pack 3, Pack 4, §5 (что ждёт Di-kairos)
4. `KitCore/Sources/KitCore/` — `Contracts/`, `Download/Downloader.swift`, `Planner/RulePlanner.swift`
5. `progress-report-session02.md`

## Состояние на старт
`main` `156a60c` (fix(kitcore): disown .part after post-verify substitution so resume never truncates it) + handoff.
`swift test --package-path KitCore` 98/98. Pack 1 и 2b/2c закрыты; «Списки» перенесены в 1.1 (D-005), черновик —
ветка `pack2a-fixes`.

## Фокус S03 — Pack 3 (экраны Mac) + Pack 4 (покупка)
- Ведущий сначала задаёт контракт `PurchaseStore` (куплено / нет, цена строкой) с заглушкой.
- Pack 3, последовательно: каркас окна и «Мой Mac» → «План» → «Загрузки» → «Проверка» и сохранение в Markdown →
  строки `ru / uk`. Раздела «Списки» в 1.0 нет. Перед UI — скилл `ui-ux-pro-max`; эталон — «Системные настройки →
  Хранилище» и рисунок SPEC §3.
- В «Загрузки» войти отложенное из ревью: сохранение очереди между запусками; повторное разрешение bookmark с
  проверкой UUID тома при возобновлении.
- Pack 4: StoreKit 2, `unlock.full`, тесты на локальном файле StoreKit.

## Ждёт Di-kairos
Название (рабочее `OfflineKit`), вид экранов (без ответа — по рисунку SPEC §3), граница бесплатного режима и цена
(без ответа — SPEC §8), модели без фильтров.

## Готово, когда
`xcodebuild … build test` зелёный; приложение запущено, каждый раздел снят скриншотом; план для этого Mac совпадает с
фикстурой; реальная загрузка малого архива на внешний диск с обрывом и докачкой; покупка проходит на локальном StoreKit.
