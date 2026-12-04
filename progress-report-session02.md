# Progress report — S02 (2026-11-30 … 2026-12-04)

## Сделано
- **Pack 1 (KitCore) — в `main`, `swift test` 98/98 ×3.**
  - 1a `SysctlScanner`, `RulePlanner` + фикстуры памяти 8–128 ГБ.
  - 1b `CatalogValidation`, `CatalogStore` (remote → last-good → встроенный); `catalog/catalog.json`: 4 модели, 37 архивов.
  - 1c `OPDSClient` + разбор meta4 на сохранённых ответах Kiwix.
  - 1d `Downloader`, `Transfer`, `BookmarkFolderStore`; тесты на локальном `NWListener`, прогон на exFAT-образе.
- **Ревью загрузчика в Codex** — 3 прохода; финальный PARTIAL закрыт `156a60c` (отказ от `.part` после подмены).
- **Pack 2b/2c** — `tools/kiwix_check.py`, `tools/models_check.py` + отчёты: 37/37 и 4/4 проверены.
- **Контракты:** `DownloadHopPolicy`, `KiwixFlavour.none`, `DownloadError.invalidRelease/.cannotPublishSafely`.
- **Брейншторм «Списки»** с Codex и Antigravity → решение Di-kairos: раздел в 1.1 (D-005).

## В процессе
- Pack 2a — ветка `pack2a-fixes` (`6858625`, запушена): метки `en`→`mul` (фильмы 60/60), классика по формам, но только
  через `P31`. Критерии на 1.1 — в D-005.

## Осталось / открыто
- Отложено из ревью в Pack 3: сохранение очереди загрузок между запусками; повторное разрешение bookmark с проверкой UUID.
- Планировщик, ASSUMPTION 4: медицинский резерв остаётся, даже если медицина выключена.
- Нет модели в каталоге для строки 128 ГБ из гайда (Qwen3.8).
- Лицензии архивов Kiwix не сверены с метаданными ZIM; названия и `rightsHolder` — черновики.
- Ждёт Di-kairos: название, вид экранов, граница бесплатного режима и цена, модели без фильтров.

## Ключевые решения
D-005: ядро, контракты, факт exFAT ENOTSUP, итог ревью, «Списки» → 1.1.
