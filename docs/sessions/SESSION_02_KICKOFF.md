# SESSION_02_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-003 (факты spike), D-004 (контракты)
2. `docs/SPEC.md` §4–§6 — правила подбора, каталог, загрузка (обновлены в S01)
3. `docs/PLAN.md` Pack 1, Pack 2, правила оркестрации §1
4. `KitCore/Sources/KitCore/Contracts/` — все семь файлов; `spike/main.swift` — рабочий образец загрузки и OPDS
5. Контент каталога: `/Volumes/X10 Pro/projects/offline-kit/` (README — таблица «память → модель», `kiwix.txt`)

## Состояние на старт
`main` `60e9c10` (docs(sessions): S01 progress report); последний код — `b303a79` (feat: Pack 0 — sandbox spike facts and KitCore contracts). `swift test --package-path KitCore` 4/4.
Pack 0 закрыт, стоп-гейт не сработал.

## Фокус S02 — Pack 1 + Pack 2
Ведущий (Opus): раздаёт задачи, сам сводит, сам запускает проверку, коммитит после каждой задачи.
Контракты правит только ведущий; исполнителю нужен тип/поле → запрос ведущему.
Тесты пишутся до кода (TDD). Каждая задача: свои папки, свой раздел SPEC, команда проверки, отчёт «что сделано / что
проверено / что не проверено» с фактическим выводом.

### Pack 1 — Sonnet ×4, параллельно (папки не пересекаются)
| # | Папка | SPEC | Что | Проверка |
|---|---|---|---|---|
| 1a | `Sources/KitCore/Hardware/`, `Planner/`, `Tests/…/PlannerTests.swift`, `Fixtures/planner/` | §3 «Мой Mac», §4 | `SysctlScanner: HardwareScanning` (откат `availableImportant`→`available`, `maxFileSize`); `RulePlanner: Planning` | фикстуры 8/16/24/32/64/96/128 ГБ, Intel, FAT32, бюджет 0 и < минимума, модель ровно в бюджет, равный `rank`, правка не влезает, нет архива на языке → eng, варианты maxi→nopic→mini, модель на системном томе |
| 1b | `Catalog/`, `catalog/catalog.json`, `Tests/…/CatalogTests.swift`, `Fixtures/catalog/` | §5 | разбор, проверка смысла, last-good в Application Support, встроенный | битый JSON; дубли id; размер ≤ 0; `schemaVersion` 2; ссылка не из белого списка; лицензия NC; > лимита записей |
| 1c | `Kiwix/`, `Tests/…/KiwixTests.swift`, `Fixtures/kiwix/` | §5, §6 п. 1 | `OPDSClient: KiwixResolving` (разбор — как в spike, с исправленным `<name>`), разбор meta4 | сохранённые ответы (снять curl-ом из spike: `name=wikipedia_ru_all`, `wikipedia_en_100`, страница `start=30`, meta4 с суммой и без) |
| 1d | `Download/`, `Tests/…/DownloadTests.swift` | §6 целиком | `Downloader: DownloadManaging`, `BookmarkFolderStore: FolderAccessStoring` | локальный HTTP-сервер в тесте (`Network.framework` `NWListener`, без зависимостей): обрыв и докачка, `200` на Range, `416` оба случая, смена размера, неверная сумма, нет места, чужой `.zim` с тем же именем, `.part` без `.part.json` не трогаем, `lastModified` в json до тела |

Нюанс 1d для теста: `isAllowedDownloadHop` запрещает `localhost` и `http`. Ведущий до старта 1d добавляет в контракт
точку инъекции политики переходов (протокол или замыкание в `init`), продакшн — `NetworkPolicy`. Это правка контракта —
делает ведущий, не исполнитель.

После 1d — ревью загрузчика в Codex `gpt-6-astra` (единственное место, где можно потерять данные).

### Pack 2 — Haiku ×3, параллельно с Pack 1
| # | Результат | Проверка |
|---|---|---|
| 2a | `tools/build_lists.py` + `tools/snapshots/wikidata_*.json` + `catalog/lists/{music,classical,films,books}.json`, по 50–100 строк, отбор — число языковых разделов Википедии | из снимка тот же файл байт-в-байт; у каждой строки QID |
| 2b | `tools/kiwix_check.py` + отчёт по записям `kiwix` из `catalog/catalog.json` | имя найдено в OPDS, у выпуска meta4 с SHA-256, лицензия разрешает коммерческое использование |
| 2c | проверка строк моделей | страница Hugging Face открывается, `license` и `gated` записаны, размер совпадает |

2b и 2c ждут, пока 1b положит `catalog/catalog.json` (набор записей — из гайда `../offline-kit/`). Opus сам проверяет
по 10 строк каждого списка.

## Ждёт Di-kairos (не блокирует S02)
- Название: кандидаты и риски — D-003 п. 6 (рекомендация: Offline Shelf или Hearthkit).
- Модели без фильтров (нужно к 1b; без ответа — не включаем, 96+ ГБ — обычная gpt-oss-120b с `tested: nil`).
- Остальное — `docs/PLAN.md` §5.

## Готово, когда
`swift test --package-path KitCore` зелёный со всеми тестами 1a–1d; Codex-ревью загрузчика пройдено, подтверждённое
исправлено; данные Pack 2 закоммичены; push; `SESSION_03_KICKOFF.md` — экраны и покупка.
