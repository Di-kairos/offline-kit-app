# DECISIONS — offline-kit-app

## D-001 · 2026-11-29 · Di-kairos · Старт продукта

- Старт из niche-lab D-027 после проверки D-026. Mac + iPhone одним SwiftUI-кодом, сначала Mac. Бот, веб, Windows — не сейчас.
- Позиционирование — офлайн-приватность (как paranoid-tools), имя своё. Списки медиа — только названия.
- Модель — бесплатная загрузка + разовая покупка (D-023), kill — 30 дней без первого доллара.

## D-002 · 2026-11-29 · Claude (Fable) · Аудит плана в Codex и правки

Codex `gpt-6-astra` проверил `docs/SPEC.md` и `docs/PLAN.md`: вердикт NEEDS CHANGES, 25 замечаний, 2 блокирующих.
Отчёт — `tri-mozga-out/plan-audit-2026-11-29.md` (в git не идёт). Перепроверено запросами к Kiwix и по гайду.

Принято:
- Протокол докачки (SPEC §6): выпуск закрепляется из `.meta4` (размер, SHA-256, зеркала — проверено, файл есть);
  `Range` + `If-Range`, только `206`, `200` — с нуля; точка продолжения — размер файла на диске.
- iFixit убран из каталога 1.0: лицензия CC BY-NC-SA (проверено на ifixit.com). В каталоге только архивы с разрешённым
  коммерческим использованием, у каждой записи поле `license`.
- Модель лежит там, куда её кладёт LM Studio, — место считается по двум томам.
- Planner: байты, запас и медицинский минимум до модели, группы вариантов, ручные правки как вход.
- Строка 96+ ГБ гайда — версия heretic; обычная gpt-oss-120b идёт с `tested: false`.
- OPDS — `opds.library.kiwix.org` (проверено: старый адрес переадресует туда).
- Приватность — точная формулировка вместо «ничего не уходит с устройства».
- Контракты `KitCore` до параллельной работы; общие файлы правит только ведущий.
- Срок: 7 рабочих дней в четыре сессии вместо 5 дней в три; PDF убран из 1.0; итог — «готово к отправке».
- StoreKit: проверенные транзакции, права при запуске, цена из StoreKit.

Изменено против совета Codex:
- Жёсткий список хостов зеркал не вводим: `mirror.accum.se` переадресует на свой подхост (проверено). Правило —
  только `https`, до 5 переходов, без локальных адресов; доверие даёт SHA-256 от Kiwix.
- «Списки» не убраны сразу: это часть исходной идеи, данные дешёвые. Экран идёт последним и первым под нож;
  решение 1.0 / 1.1 — за Di-kairos.

Своё решение (Codex согласен): починка архива по блокам (`pieces`) — не в 1.0, хватает полной суммы и повторной загрузки.

Повторная сверка Codex (`tri-mozga-out/plan-audit-2026-11-29-pass2.md`): APPROVE для старта Pack 0, новых блокеров нет;
11 из 25 закрыты, 14 закрыты частично — уточнения контрактов, список в `docs/PLAN.md` Pack 0b. По зеркалам Codex согласен
с условием: запрет локальных адресов на каждом переходе, meta4 — только с хостов Kiwix.

Не проверено: всё, что требует запуска кода (песочница, bookmark, загрузка, покупка) — это Pack 0 и Pack 5.
Риск отказа App Review по 4.2 и 5.2.2 остаётся.

## D-003 · 2026-11-29 · Claude (Opus) · Pack 0a — spike в песочнице, факты

Стенд: `spike/` (`main.swift`, `build.sh`, `spike.entitlements`) — `OKSpike.app`, подпись Apple Development,
`--options runtime`, права: `app-sandbox`, `files.user-selected.read-write`, `files.bookmarks.app-scope`,
`network.client`. Песочница подтверждена: `sandbox	com.dikairos.offlinekit.spike`, домашняя папка —
`~/Library/Containers/com.dikairos.offlinekit.spike/Data`. Диски — тестовые образы `hdiutil` (APFS 1 ГБ ×2 с одним
именем `OKSpike`, FAT 200 МБ `OKFAT`); диски Di-kairos не размонтировались. Стоп-гейт не сработал: п. 1–3 работают.

**1. Скан — работает в песочнице.**
```
hw.memsize	137438953472          hw.optional.arm64	1     uname.machine	arm64   sysctl.proc_translated	0
machdep.cpu.brand_string	Apple M5 Max   hw.model	Mac17,6
vol.name	Macintosh HD  vol.total	1995165736960  vol.availableImportant	440334795176  vol.fstype	apfs
vol.name	OKFAT  vol.available	209305600  vol.availableImportant	0  vol.format	MS-DOS (FAT16)  vol.maxFileSize	4294967295
```
Выводы: `hw.model` — идентификатор, не маркетинговое имя (на экран — имя чипа или «Mac»). На FAT
`availableImportant = 0` → откат на `volumeAvailableCapacity`. `volumeMaximumFileSize` сам даёт предел FAT — проверяем
по нему, а не по имени ФС. Метаданные тома читаются в песочнице без закладки.

**2. Папка и bookmark — работает.** Выбор в NSOpenPanel (клик Di-kairos), app-scoped закладка 1484 байта.
```
перезапуск (и пересборка с той же подписью)   access.stale false  access.started true  access.sameVolume true  access.write ok
диск отключён                                 access.error Error Domain=NSCocoaErrorDomain Code=4 "The file doesn’t exist."
диск вернулся                                 access.stale false  access.sameVolume true  access.write ok
другой образ, то же имя OKSpike, другой UUID  access.error Error Domain=NSCocoaErrorDomain Code=4
том переименован                              access.path /Volumes/OKSpikeRenamed  access.stale false  access.write ok
```
Не воспроизведено: устаревшая закладка (`stale = true`) — переименование тома её не даёт; код освежения есть
в spike и в контракте. Проверить в Pack 5 на переносе папки.

**3. Загрузка по SPEC §6 — работает.** `wikipedia_en_100_full_2026-11.zim`, 364 603 062 байта.
```
pin	new … size=364603062 sha256=33b2b1da…edee07 mirrors=8
dl.response	206 url=https://laotzu.ftp.acc.umu.se/… content-range=bytes 0-364603061/364603062   (переход с mirror.accum.se)
dl.progress	100735856 footprintMB=12.1      dl.kill	exit(9) at 120015856
dl.start	mirror[1] https://mirrors.dotsrc.org/… from=120015856        (докачка с размера файла, другое зеркало)
dl.response	206 … content-range=bytes 120015856-364603061/364603062      dl.kill	exit(9) at 250055646
dl.start	mirror[2] https://ftp.nluug.nl/… from=250055646 if-range=Sun, 01 Jan 2023 00:00:00 GMT   (нарочно неверный)
dl.response	200 …    dl.200	truncate .part to 0, write from zero
dl.peakFootprintMB	15.1   (запись с задержкой 2 мс на кусок)   dl.seconds	28.6
verify.size	364603062 pinned=364603062 ok=true
verify.sha256	33b2b1da…edee07 ok=true seconds=0.2
finalize.rename	ok wikipedia_en_100_full_2026-11.zim   (renamex_np RENAME_EXCL)
```
Выводы: запись синхронно в колбэке делегата держит память на 11–18 МБ и при медленной записи — обратное давление
работает без своего буфера. Недочёт стенда: `Last-Modified` попадал в `.part.json` только в конце запроса, убитый
процесс его терял → в контракте пишется сразу после заголовков. SHA-256 0,2 с — файл из кэша; для 100+ ГБ — Pack 5.

Сеть (curl, 2026-11-29): у 6 зеркал `Last-Modified: Mon, 23 Nov 2026 08:45:28 GMT` одинаков и равен meta4
`<mtime>1795423528`; ETag у зеркал разный (`ftp.fau.de` — свой) → `If-Range` по дате, не по ETag. Все отдают `206` с
`Content-Range …/364603062`. `length` в OPDS = 364603392 (округлён вверх до КиБ), точный размер — только meta4.

**4. OPDS — работает.** `name=wikipedia_ru_all` → `totalResults 3`: maxi / nopic / mini, `issued=2026-10-01`, по одной
записи на вариант. `name=wikipedia_ru_all_maxi` → 0 записей (вариант в имя не входит). Ключ выпуска — (`name`,
`flavour`). Нашёл баг разбора: `<name>` в `<author>`/`<publisher>` затирал имя на «openZIM» — берём только ребёнка
`<entry>`. Страницы: `lang=rus&category=wikipedia&count=5` → `totalResults 31`, `start=30` → 1 запись;
`category=wikipedia&count=-1` → 1226 записей.

**5. Сон — работает.**
```
во время загрузки   pid 14427(OKSpike): … PreventUserIdleSystemSleep named: "Spike download"
после завершения    0 записей OKSpike
sleeptest t=3 с     pid 14987(OKSpike): … PreventUserIdleSystemSleep named: "Spike sleeptest"
t=11 с (процесс жив, активность снята)   no OKSpike assertion
```

**6. Название — проверено, выбор за Di-kairos.** iTunes Search API (us, macSoftware + software), плюс веб-поиск
товарных знаков (агрегаторы, не USPTO — не юридическое заключение). Точного совпадения в сторе нет ни у одного.

| Кандидат | Похожие в сторе | Знаки | Риск |
|---|---|---|---|
| Offline Shelf | приложения со словом Shelf (читалки) | SHELF (Shelf.com, ПО) | средний |
| Hearthkit | нет | HEARTH (кл. 9), HEATHKIT (электроника) — близко по звуку | средний |
| Larder | много «Larder: …», есть на Mac (Hello Code) | LARDER кл. 9/42 | высокий |
| Unplugged Kit | нет | UNPLUGGED рег. 4314304 | высокий |
| Stowaway Library | нет | STOWAWAY LIVE кл. 9, заявка на библиотечное ПО | высокий |

Рекомендация Claude: Offline Shelf или Hearthkit; перед выбором — ручная проверка USPTO в классах 9 и 42.

**7. App Store Connect — что завести Di-kairos (в аккаунте ничего не делалось).**
1. Bundle ID `com.dikairos.<name>` в Certificates, Identifiers & Profiles (после выбора названия); App Sandbox.
2. Запись приложения: платформа macOS (iOS — тем же bundle позже, «одна покупка на обе»), имя, основной язык English,
   SKU, категория — Utilities или Reference.
3. In-App Purchase: тип **Non-Consumable**, Product ID `unlock.full`, цена (рабочая $9.99), локализация названия и
   описания en/ru/uk, скриншот для ревью покупки.
4. Paid Applications Agreement — проверить, что действует (без него покупка внутри не продаётся), банковские и
   налоговые данные заполнены.
5. Доступность: 147 стран без ЕС и Китая (как Notebook PDF).
6. Sandbox-тестер — для проверки покупки в Pack 5.
7. App Privacy: «Data Not Collected»; URL Privacy Policy и Support — сайт Pack 6.

## D-004 · 2026-11-29 · Claude (Opus) · Pack 0b — контракты KitCore

`KitCore/` — Swift-пакет (macOS 14, iOS 17), `Sources/KitCore/Contracts/`: `Units`, `Hardware`, `Catalog`, `Kiwix`,
`Plan`, `Download`, `Network`. Реализации нет — только типы, ошибки, протоколы (`HardwareScanning`, `CatalogLoading`,
`KiwixResolving`, `Planning`, `DownloadManaging: Actor`, `FolderAccess`, `FolderAccessStoring`) и три функции с логикой
(`NetworkPolicy.isAllowedDownloadHop`, `defaultBudget`, `latestRelease`) под тестами. `swift test`: 4/4.

Остатки повторной сверки Codex закрыты, решения — в SPEC:
- докачка: `If-Range` = `Last-Modified` первого `206`, пишется сразу; `416` при N ≠ размеру → с нуля один раз, потом
  следующее зеркало; «выпуск изменился» — событие пользователю, молча не перезакрепляем (§6 п. 4);
- обратное давление: синхронная запись в колбэке делегата, актору только счётчики (§6 п. 3);
- `.part`: `taskID` в `.part.json`; `RENAME_EXCL`; сбой до переименования → повторная проверка (§6 п. 5–6);
- права песочницы — полный список, пара start/stop у одного `FolderAccess` (§6 п. 8);
- FAT32 — по `volumeMaximumFileSize` (§4 п. 7);
- каталог: неизвестный `schemaVersion` → отвергаем; OPDS — ключ (`name`, `flavour`), страницы, равные выпуски (§5);
- сеть: адрес каталога (ASSUMPTION `di-kairos.github.io/offline-kit-site`), meta4 только с хостов Kiwix, проверка на
  каждом переходе (§5, §6 п. 1–2). ponytail: DNS rebinding не ловим — доверие даёт SHA-256, качаем только `.zim`;
- модели: `tested` = версия LM Studio, контекст, Mac, дата; «самая быстрая» только при `tested` (§5);
- покупка: non-consumable, только проверенные транзакции, `currentEntitlements`, `AppStore.sync()` (§8).

Контракт `PurchaseStore` — в начале Pack 3, как в PLAN.

## D-005 · 2026-12-04 · Claude (Opus) · S02 — ядро KitCore, ревью загрузчика, данные каталога

**Ядро.** Pack 1a–1d в `main`: `SysctlScanner` + `RulePlanner`, `CatalogStore` (remote → last-good → встроенный,
`maxCatalogEntries = 500`), `OPDSClient` + meta4, `Downloader` + `BookmarkFolderStore`. `swift test` 98/98 ×3.

**Правки контрактов (ведущий):** `DownloadHopPolicy` — точка инъекции политики переходов для тестов;
`KiwixFlavour.none = ""` — у части архивов OPDS отдаёт пустой `<flavour>` (проверено curl), `id` без суффикса;
`DownloadError.invalidRelease`, `.cannotPublishSafely`. Ревизии моделей закреплены на проверенных SHA Hugging Face.

**Факт:** exFAT не поддерживает `RENAME_EXCL` (`ENOTSUP`, errno 45) — проверено на образе hdiutil. Публикация на таком
томе: `O_EXCL`-плейсхолдер + `rename`; конечный файл не удаляем никогда, пустой обычный файл = остаток плейсхолдера.
`DownloadTests` на exFAT (TMPDIR на образе) — 50/50.

**Ревью загрузчика (Codex gpt-6.2-astra, 3 прохода + доводка):** все блокеры закрыты. Последний PARTIAL — подмена
`.part` после проверки суммы: теперь загрузчик удаляет свой `.part.json`, при повторе `.part` чужой и не трогается
(`156a60c`, тест). Отклонено: миграция старых ключей UserDefaults, гонка сохранения UserDefaults, повтор того же зеркала
после попытки с ростом файла. Отложено в Pack 3 (слой приложения): сохранение очереди между запусками; повторное
разрешение bookmark с проверкой UUID тома при возобновлении.

**Данные.** 2b: 37/37 архивов найдены в OPDS, у всех SHA-256 (лицензий в OPDS нет — берём из каталога). 2c: 4/4 модели
совпали по размеру байт-в-байт, не gated, лицензии допускают коммерцию.

**«Списки» → 1.1 (решение Di-kairos после брейншторма с Codex и Antigravity).** Отбор по одному `sitelinks` дал
слабые списки: классика — только балеты (форма у симфоний и опер лежит в `P7937`, а не в `P31` — проверено на Q11985,
Q5064), фильмы — франшизы, музыка — Beatles ×14, книги — священные тексты по главам, Mein Kampf, Guinness. Риски для
1.0: вид «сырого» платного раздела, вопрос ревьюера о пиратстве (фильмы без легального источника), App Review 1.1.1 и
возрастной рейтинг. Для 1.1 предложено: считать только разделы Википедии (`wikiGroup "wikipedia"`); потолок 2 работы на
автора/исполнителя/серию (`P50`/`P175`/`P179`); классика — форма из `P7937|P31` с квотами по формам; книги —
положительный фильтр художественной формы (роман, повесть, пьеса…), без чёрных списков; при равенстве — en/ru/uk.
Черновик — ветка `pack2a-fixes` (`6858625`), в `main` не вливается.

## D-006 · 2026-12-04 · Claude (Opus) · «Списки» возвращены в 1.0

**Решение Di-kairos:** раздел «Списки» — в 1.0 (отменяет перенос из D-005). Свои пункты пользователя — не в 1.0 (кандидат 1.1).
Граница покупки — SPEC §8 как есть: без покупки видны первые 5 строк каждого списка, галочки — с покупкой.

**Обсуждение (Codex gpt-6.2-astra — ревью генератора; Antigravity — открытые источники, 2026-12-04):**
- отбор «по числу Википедий» годится только для кандидатов: пролезают сборники, франшизы, священные тексты
  (Q46802 «Бхагавадгита» — P7937 poem + P361) → окончательный состав утверждается вручную, по 25 строк на список;
- классика — из Open Opus (данные CC0, проверено по README репозитория `openopus-org/openopus_api`; флаги
  popular/recommended) вместо Wikidata; фильтр «композитор до 1900» снят (выкидывал Шостаковича);
- исправлено по ревью: квота форм больше не режет книги; франшиза (P179|P8345) — одна позиция; книги без автора и
  «части других произведений» (P361) — не кандидаты; старые снимки удаляются перед новым `--fetch`; второй ключ сортировки
  до `LIMIT`;
- App Review: текстовый чек-лист без ссылок, обложек и скачивания под 5.2.3 не подпадает; публичных отказов для такого
  формата не найдено (Antigravity, не проверено мной). Review Notes: «чек-лист своей коллекции»;
- спрос: в офлайн-сообществах медиа собирают «для морального духа», но чаще свои; готовый список — стартовый шаблон
  (Antigravity, Reddit 2023–2025, не проверено мной).

## D-007 — «Списки» = «Цифровой ковчег» (2026-12-04)

**Решение (Di-kairos):** списки показывают величие человеческой культуры — что показать детям, если интернета больше
нет (образ — Золотая пластинка «Вояджера»). Не рейтинги и не мода последних десятилетий.

- правила: все континенты и эпохи; «будут ли помнить через 500 лет»; одно произведение на автора; порядок от древнего
  к новому; поп-культура — только ставшая опорой; священные тексты не включаем (выбор семьи);
- «Музыка» → «Музыка мира» (World Music): традиции (сякухати, цинь, гамелан, «Чакруло», мугам — с пластинки
  «Вояджера»), блюз, джаз, фаду, танго, босса-нова, рок, хип-хоп;
- состав целиком ручной (`tools/lists_pick.json`); позиция вне Wikidata — `ark:<slug>`, данные задаются вручную;
- до этого (тот же день): сверка с Rolling Stone, Apple Music 100, AFI, Sight & Sound, Le Monde, Big Read, Classic FM и
  11 замен — состав D-006 заменён целиком;
- по 50 в списке (Di-kairos: «делай 50»): к 25 канонам добавлены пробелы старых эпох и современное, прожившее
  10+ лет (Эко, Мураками, Роулинг, Nirvana, Radiohead, Кендрик Ламар, «ВАЛЛ-И», «Паразиты», Рихтер, Дженкинс);
- «Цифровой ковчег» / Digital Ark — кандидат в название приложения (Di-kairos). В MAS совпадений нет (iTunes Search,
  2026-12-04); «ARK» — игры, не пересекается. Переименование — до Pack 6, по решению Di-kairos.
