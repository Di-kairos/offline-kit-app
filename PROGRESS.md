---
project: offline-kit-app
ecosystem: ark (hub ../ark-hub)
repo: https://github.com/Di-kairos/offline-kit-app
status: active
stack: [Swift 6, SwiftUI, Xcode]
hosting: "Mac App Store (iOS вторым шагом); код только локально + GitHub"
head: "32e5f76"
tests: KitCore 136/136, OfflineKit 98/98
last_session: 15
last_reviewed: 2026-12-28
keywords: [offline, local-ai, kiwix, privacy, mac-app-store, ios, niche-lab]
links:
  decisions: DECISIONS.md
  spec: docs/SPEC.md
  build_plan: docs/PLAN.md
  latest_kickoff: docs/sessions/SESSION_16_KICKOFF.md
  plan: "/Volumes/X10 Pro/NEW PROJECTS/02-experiments/offline-kit-app/PLAN.md"
  check: "/Volumes/X10 Pro/NEW PROJECTS/01-directions/offline-kit.data/CHECK.md"
  content_source: ../offline-kit/
  reference_release_pipeline: ../notebook-pdf/
next_actions:
  - "ark-hub S19 (2026-12-30): Kiwix ответил — упоминать имя и качать через каталог и зеркала можно (Ticket#166390, ark-hub D-014 дополнение). В Review Notes добавлена строка о письме, пункт в листинге закрыт; тексты приложения, описания и README не менялись. До подачи остаётся: сон с закрытой крышкой, второй Mac, «публикуй»"
  - "ark-hub S19 (2026-12-30): вопрос из нескольких строк в «Ключах» хранится и печатается одной строкой (32e5f76 fix(keys): pasted multi-line question is stored as one line; D-037, дополнение). OfflineKit 98/98; ревью Codex gpt-6.2-sol: R1 1 P0 внесён, R2 1 P0 отклонён с причиной. Вживую вставка и печать не проверены"
  - "ark-hub S18 (2026-12-29): D-038 — проверки на macOS 14 не будет (Di-kairos); минимум 14.0 и строка листинга остаются, на 14–26 приложение не запускалось. Остаток Pack 5: сон с закрытой крышкой, второй Mac, бумага"
  - "ark-hub S18 (2026-12-29, MacBook): D-037 — «Новий запис» окном (ca9d5c0, ревью Sonnet три раунда: 3 P1 → 1 P1 → чисто по P0/P1) и печать памятки с верха листа (3bcd451); OfflineKit 98/98, живьём проверено окно и превью печати. Запись ниже про «НЕ ЗАКОММИЧЕНО: KeysView.swift» закрыта. Не внесено: перенос строки внутри своего вопроса на печати (P2). Не проверено: бумага, сон с закрытой крышкой, macOS 14, второй Mac"
  - "ark-hub S16 (2026-12-28): сайт Digital Ark опубликован по «публикуй» Di-kairos — D-028; исходники страниц в site/, ревью текстов Codex gpt-6.3-astra high три прохода (Block → Needs changes → Approve). Код приложения не менялся, тесты не запускались. Не проверено: каталог из сети живым приложением. Ждёт Di-kairos: слово по текстам страниц, ru/uk версии сайта. Попутно: README называет разделы по-старому (My Mac, Plan, Check)"
  - "S15 (2026-12-23): ручная проверка «Ключів» — Touch ID, длина вопроса, «Збережено», печать до диалога работают; f8b54df fix: English system gets the English interface, not Ukrainian (D-027, Codex Approve, OfflineKit 97/97). НЕ ЗАКОММИЧЕНО: OfflineKit/KeysView.swift — «Новий запис» окном вместо alert (решение Di-kairos; тесты 97/97, живьём не открывалось, ревью не было). Дальше: живая проверка окна с отпечатком Di-kairos → ревью Codex → коммит; затем печать памятки в PDF и на бумаге"
  - "S14 (2026-12-22): бэклог CSV/PDF закрыт — 9fbaea0 fix: CSV formula guard catches a leading line break; a section title never ends a contents page (Codex gpt-6.2-sol medium: Approve с третьего прохода; OfflineKit 96/96). Дальше: ручная проверка Touch ID и печати «Ключів» с Di-kairos, заодно правки Pack 2.5 живьём"
  - "S13 (2026-12-21): повторное ревью «Ключів» в Codex gpt-6.3-astra xhigh — 7e3f9f9 fix: Keys keep the draft and the new question when a save fails (четыре прохода, Approve; OfflineKit 93/93). Состязательную часть Codex не провёл — только сверка инвариантов по коду (D-020, Pack 2.5). Дальше: ручная проверка Touch ID и печати с Di-kairos (заодно — правки S13 живьём), затем бэклог CSV/PDF"
  - "ark-hub S11 (2026-12-21): Pack 5A.5, часть без второго Mac — d2a3930 test: папка «Digital Ark» после переезда в другое место открывается по тем же относительным путям, в collection.json нет абсолютных путей и следов старого расположения (OfflineKit 88/88). Ревью Codex пакетов 5A.3 и 5A.4 пройдено (Approve). Осталась живая проверка руками Di-kairos: папку ковчега на другой Mac без сети — файлы открываются"
  - "ark-hub S11 (2026-12-21, Mac Mini): Pack 5A.4 готов — 756528e feat: choose the AI model (радио-группа «Автоподбор» / «Выбрать модель и версию» / «Без модели ИИ» в блоке модели на «Моём наборе»; причины ModelBlocker отдаёт планировщик — ручной выбор на Intel, ниже 16 ГБ, сверх предела ФС или места виден, но не «подходит», «Как поставить» только у подходящей; выбор хранится в UserDefaults отдельно для «этого Mac» и «другого компьютера»; Lighter/Stronger теперь тоже запоминаются). Ревью Codex gpt-6.2-sol medium три прохода: Block → Needs changes → Approve. Живьём на Debug через дерево доступности: три режима переключаются, причины показываются. Принятый предел: пустой каталог молча возвращает автоподбор. Не проверено: вид глазами, клавиатура, VoiceOver на слух, юзабилити с персоной 70 лет. Тексты 5A.4 (en/uk/ru) ждут Di-kairos. Дальше 5A.5: живая проверка — папку ковчега на другой Mac без сети"
  - "ark-hub S11 (2026-12-21, Mac Mini): Pack 5A.3 готов — 2350a31 feat: Find in Apple Music / Spotify for music items (меню «Найти онлайн» в строке и в контекстном меню, только music и classical; MusicSearch в KitCore + 4 теста; «Перевір сам» и README называют, что уходит в ссылку; ревью Codex gpt-6.2-sol medium три прохода: Needs changes → Needs changes → Approve). afa25da fix: карточки разделов не нажимались через VoiceOver (children: .ignore снимал действие) — найдено проходом экрана через дерево доступности. Живьём на Debug: меню открывается, Spotify открылся в браузере, у книг кнопки нет. Не проверено: качество выдачи с локализованным именем исполнителя, вид строки в узком окне. Тексты ноты (en/uk/ru) и правка фразы «Только в трёх случаях. В них…» ждут Di-kairos. Дальше 5A.4"
  - "ark-hub S04, контракт честности Pack 1 (ark-hub D-008): экран «Перевір сам» готов — fb12bc5 (тексты uk/en утверждены Di-kairos 2026-12-15; SHA-256 + дата + «Перевірити ще раз», хост зеркала в «Завантаженнях», список соединений из NetworkPolicy, README). Ревью Codex 3 круга (потолок): Block закрыт, Needs changes. (1) СДЕЛАНО ark-hub S05 33f5ae2 — единый статус QueueItem.checkedOK на «Завантаженнях»/«Огляді». (2) СДЕЛАНО b764eee — «перевірку перервано» пишется до пересчёта (новая строка uk ждёт взгляда Di-kairos). (3) СДЕЛАНО 58503ab — UUID тома в QueueItem, пересчёт на другом диске → «диск не подключён» (OfflineKit 70/70). (4) СДЕЛАНО d2908de — проба файла вне MainActor, O_NONBLOCK+fstat в пробе и хеше, FIFO → «не удалось прочитать» (OfflineKit 71/71). minor: инструкция перезагрузки и редирект вне списка зеркал — СДЕЛАНО 756601c (строки утверждены Di-kairos 2026-12-17; OfflineKit 73/73), Job token/attempt с нуля при том же TaskID — СДЕЛАНО 5a5053b (KitCore 117/117), тесты причин noDiskChosen/noFolderAccess/noFileAccess — СДЕЛАНО 66acf8b (OfflineKit 72/72). Дальше — ru-локаль всего приложения (D-007), юзабилити-проход «для бабушки» по итоговому экрану, правки текста после ревью ждут взгляда Di-kairos"
  - "Связка 2 Rubis → ковчег (ark-hub D-006): импорт готов — 496b8e9 (KitCore) + 2739756 (UI «Імпортувати з Rubis…», предпросмотр); ревью Codex 3 круга (потолок): Block/Major закрыты, последние Minor внесены без 4-го круга; юзабилити-walkthrough — Codex + Antigravity (тексты и порядок f53f5de). Осталось: ручная проверка Di-kairos (экспорт из Rubis → импорт → сколько нашлось); тексты импорта (en+uk, f53f5de) утверждены Di-kairos 2026-12-09; aliases в каталоге — 7fa309e (20 позиций, вручную в lists_pick.json; новым полкам — добавлять там же, если тег альбома не совпадает с title/creator)"
  - "Экосистема «Ковчег»: хаб — ../ark-hub (docs/ECOSYSTEM.md); первая связка «Ключі»: Pack 1 (модель + Keychain, D-020) Pack 1.1–1.3 (ревью Codex) и Pack 2A/2B/2.1–2.4 (UI за Touch ID, печать, ревью Codex, редизайн строки, юзабилити) готовы; дальше — повторное ревью Codex и ручная проверка Touch ID/печати"
  - "Pack 5B закрыт: полки заполнены (4600), PDF и CSV по жанрам — 85e0753 (D-025). Ждёт Di-kairos: подзаголовок обложки PDF «По сто произведений в каждом разделе», выбор объёма печати (160 страниц), строка «Каждый жанр идёт…»"
  - "Pack 5A (D-011): 5A.5 перенос папки ковчега на другой Mac без сети (нужен второй Mac)"
  - "Остаток Pack 5: первый запуск без сети, сон с закрытой крышкой (с Di-kairos), macOS 14 (нужна VM), печать PDF"
  - "Ждёт Di-kairos: удалить тестовые архивы с Fortress (~41 ГБ); название приложения (OfflineKit — рабочее); финал листинга v4"
  - "Pack 6: сайт опубликован 2026-12-28 (D-028) — https://di-kairos.github.io/offline-kit-site/ (поддержка, privacy.html, catalog/v1/catalog.json; адрес каталога больше не 404). Скриншоты (5 шт., store/screenshots/mac/, только X10) и Review Notes (store/review-notes-en.md) готовы 2026-12-28 (D-029), иконка — D-021. Шаги Review Notes пройдены живьём, скриншот Downloads снят (D-030). Остаток Pack 6 — слово Di-kairos по текстам (в т.ч. «100 / 200 works» против 4 600), запись в App Store Connect и отправка — только по «публикуй»"
---

# offline-kit-app — живое состояние

## Что это
План офлайн-набора под железо для Mac и iPhone. Продукт niche-lab (D-027). Спецификация — `docs/SPEC.md`.

## Текущее состояние
S00 (2026-11-29): фундамент, спецификация и план сборки после аудита Codex (D-002).
S01 (2026-11-29): Pack 0 закрыт — spike в песочнице подтвердил скан, bookmark, загрузку по SPEC §6, OPDS, сон (D-003);
контракты KitCore и решения по остаткам Codex (D-004); кандидаты названия ждут выбора.
S02 (2026-12-04): Pack 1 (KitCore) и 2b/2c в `main`, ревью загрузчика в Codex закрыто, `swift test` 98/98;
«Списки» перенесены в 1.1 (D-005).
S03 (2026-12-04): Pack 3 — экраны Mac (Мой Mac, План, Загрузки, Проверка, Списки) на английском; реальная загрузка
медицинского архива на внешний диск сверена по SHA-256. «Списки» вернулись в 1.0 (D-006) и стали «Цифровым ковчегом»
4×50 (D-007); свои позиции и PDF в полной версии (D-008). Pack 4 (покупка) и перевод ru/uk — в S04.
S04 (2026-12-04): Pack 4 — StoreKit 2 (`StoreKitPurchaseStore`), тесты на `StoreKit/OfflineKit.storekit`.
Черновик листинга App Store по воронке (`store/listing-en.md`, два прохода Codex + research) ждёт Di-kairos.
S04: исследование спроса с коллегами → D-009: приложение бесплатное целиком, покупка удалена.
D-010: открытый код MIT, обмен коллекцией файлом, таблица CSV.
Интерфейс ru/uk (String Catalog, 149 строк).
Pack 5: ревью Codex (17 замечаний) и аудит интерфейса — подтверждённое исправлено; PrivacyInfo.
Pack 5 живые проверки (Release, песочница, exFAT-образ 8 ГБ): 4 архива скачаны и совпали по SHA-256 с meta4; плейсхолдер на exFAT; kill -9 посреди записи → докачка с 589 МБ; отключение диска → пауза, Resume после подключения; RSS 145 МБ; временных файлов на системном диске нет. Fortress (APFS, USB): wikipedia_ru_all_maxi 37,1 ГБ за ~10 мин (~64 МБ/с), SHA-256 совпал; RSS 161 МБ. S05 (Release, песочница): во время загрузки держится PreventUserIdleSystemSleep «Archive download», после загрузки снят; wikibooks_ru 130 МБ, SHA-256 совпал. Не проверено: закрытая крышка (сон по команде), первый запуск без сети, macOS 14, печать PDF на бумаге.
S05: диск вернулся → загрузки продолжаются сами; место под набор запоминается для каждого диска; баннер диска обновляется при подключении.
D-011: личный ковчег в 1.0 до публикации (Pack 5A). 5A.1 — свои главы, скрыть/вернуть встроенные позиции, коллекция v2.
D-012: интерфейс — украинский (основной) и английский, русского нет.
Русские архивы Kiwix убраны (13), язык архивов следует интерфейсу. «+ Новий розділ» вместо меню. 5A.2 — свои файлы в `Digital Ark/<раздел>/` + `collection.json`.
S05 (2026-12-07): закрыта, отчёт — `progress-report-session05.md`.
D-013: ковчег — по 100 в списке (черновик +50 — Claude, утверждает Di-kairos). D-014: дизайн «Золотая пластинка» — шаг 1 (тема, экран ковчега).
D-015: шампанское золото Rubis.
D-016: меню — «Огляд», группы «Офлайн-набір» и «Ковчег»; `-section overview|myMac|kit|downloads|check|ark`, `-appearance dark|light`.
D-013 закрыт: ковчег 4×100.
S07: D-019 — жанры ковчега утверждены (59, ~4 600 позиций); HEAD `8595e89` feat: Ark genres catalog and genre for every list item (D-019).
S07: Pack 5B.2 — жанры в разделах ковчега свёрнутыми группами; HEAD `a6800d7` feat: Ark sections grouped into collapsible genres (Pack 5B.2).
S07: первый полный жанр — «Рок» 50/50 (музыка 134 позиции); HEAD `252bc0b` feat: Ark rock shelf filled to 50 albums.
S07: «Джаз і регтайм» 50/50 (музыка 173); HEAD `5c09cb9` feat: Ark jazz shelf filled to 50 albums.
S07: «Традиційна музика світу» 50/50 (музыка 201); `33d23b8` feat: Ark traditional shelf filled to 50 albums.
S07: «Поп і естрада» 50/50 (музыка 241); HEAD `280650e` feat: Ark pop shelf filled to 50 albums.
S07: «Соул, фанк, R&B» 50/50 (музыка 284); HEAD `f829c8a` feat: Ark soul, funk and R&B shelf filled to 50 albums.
S07: «Латиноамериканська музика» 50/50 (музыка 326); HEAD `ba0cd58` feat: Ark Latin American shelf filled to 50 albums.
S07: D-021 — иконка «Ковчег» в AppIcon; HEAD `bcd17bf` feat: Ark app icon rendered into AppIcon asset (D-021).
S07: «Блюз» 50/50 (музыка 372); HEAD `d3e375a` feat: Ark blues shelf filled to 50 albums.
S07: «Метал» 50/50 (музыка 422); HEAD `7194c20` feat: Ark metal shelf filled to 50 albums.
S07 (2026-12-09): закрыта, отчёт — `progress-report-session07.md`.
S07: «Ключі» Pack 1 — модель карты в Keychain этого Mac (D-020); `a9a9a1b` feat: Keys map model in device-only Keychain (Pack 1).
S07: «Ключі» Pack 1.1 — 5 пунктов ревью Codex; `b319343` fix: Keys Pack 1.1 after Codex review.
S07: «Ключі» Pack 1.2 — повторное ревью Codex; `8dbd16e` fix: Keys Pack 1.2 after second Codex review.
S07: «Ключі» Pack 1.3 — отдельная служба Keychain для тестов; `ceea6c1` fix: Keys Pack 1.3 — separate Keychain service for tests. `90dffd2` fix: Keys tests no longer read the production Keychain record.
S07: «Ключі» Pack 2A `0da233e` feat: Keys section UI behind Touch ID; `c196af7` feat: print the Keys map via the system dialog (Pack 2B). `351976e` fix: Keys Pack 2.1 after Codex review. `71b1e59` fix: Keys Pack 2.2 after second Codex review. `3c616b0` feat: clearer Keys rows (Pack 2.3). `2b0d19a` feat: Keys note for non-technical users (Pack 2.4). `5739213` fix: Keys draft lives in the session; reject over-long locations. `a705ba3` feat: Keys questions in plain words (Pack 2.4, item 9). HEAD `4a84a2f` fix: Keys "Saved" timer holds only its own indicator.
S08: «Електроніка» 50/50 (музыка 469); HEAD `a42a20d` feat: Ark electronic shelf filled to 50 albums. Antigravity недоступен по региону (FAILED_PRECONDITION) — факты сверены через Wikidata и веб. `xcodebuild test`: 9 тестов «Ключів» падают с -25308 (errSecInteractionNotAllowed) и на чистом `4a84a2f` — Keychain недоступен при прогоне, не код.
S08: «Хіп-хоп» 50/50 (музыка 516); HEAD `5a0d23b` feat: Ark hip-hop shelf filled to 50 albums. Antigravity снова доступен.
D-022: идеи из all-uncensored-ai — проверка порогов памяти `1543f73`, Context Length в плане `c28ca31`, правило iPhone в SPEC §10; HEAD `3bfd6ee` docs(spec): iPhone model rule. Тесты: KitCore 113/113, OfflineKit 59/59.
S08 (2026-12-14): закрыта, отчёт — `progress-report-session08.md`; падение «Ключів» -25308 — заблокированный Mac, на разблокированном 59/59.
ark-hub S04 (2026-12-15): «Огляд» с тремя комнатами ковчега — Знання (архіви на диску), Цифровий ковчег, Ключі («під замком», без данных); шевроны и контур под курсором у строк. HEAD `236c01c` feat: Overview shows the three rooms of the Ark. Codex Approve ×2, юзабилити Antigravity; OfflineKit 59/59.
ark-hub S05 (2026-12-15): HEAD `33f5ae2` fix: Downloads and Overview never show a failed re-check as checked (Codex major 1 Pack 1); OfflineKit 66/66.
ark-hub S05 (2026-12-15): HEAD `b764eee` fix: a re-check that can't be saved never brings back the old result (Codex major 2); OfflineKit 68/68.
S10: «Авторська пісня і фолк-відродження» 50/50 (музыка 561); HEAD `705f169` feat: Ark singer-songwriter shelf filled to 50 albums. Bob Dylan остался в роке (одно произведение на автора) — вместо него Phil Ochs. Тесты: KitCore 113/113, OfflineKit 59/59.
S10: «Сцена та екран» 50/50 (музыка 607); HEAD `4971b1a` feat: Ark stage and screen shelf filled to 50 albums. Композиторы из классики (Morricone, Hisaishi, Williams, Bernstein, Скорик) не повторяются. Тесты: KitCore 117/117, OfflineKit 72/72.
S09 (2026-12-16): закрыта после сбоя ноутбука, отчёт — `progress-report-session09.md`; HEAD `b764eee`, KitCore 116/116, OfflineKit 68/68.

ark-hub S06 (2026-12-16): HEAD `58503ab` fix: a re-check on another disk under the same path never clears a mismatch (Codex major 3); OfflineKit 70/70.
ark-hub S06: HEAD `d2908de` fix: re-check never blocks the interface on a hung disk or a FIFO (Codex major 4); KitCore 116/116, OfflineKit 71/71.
ark-hub S07: HEAD `66acf8b` test: name each reason a re-check could not run; OfflineKit 72/72.
ark-hub S07: HEAD `5a5053b` fix: a re-queued task keeps counting so the old run's late callbacks are ignored; KitCore 117/117.

D-017: одна дизайн-система с Rubis — Огляд, сайдбар, ковчег.
Шапка ковчега: «Сто творів, які варто зберегти» + принцип отбора и «ваш ковчег — ваша спадщина».
Все экраны в стиле Rubis (D-017).
«Завантаження» — только ход загрузки, выбор и запуск — в «Мій набір» (кнопка закреплена внизу).
Экран «Маніфест» в группе «Про застосунок». D-018: ковчег по жанрам (Pack 5B).
S06 (2026-12-08): закрыта, отчёт — `progress-report-session06.md`.
HEAD `e5f1c5d` (feat: pin the download bar to the bottom of My Kit).
ark-hub S07: HEAD `756601c` feat: say how to download a failed archive again and flag an off-list server; OfflineKit 73/73. Все minor Pack 1 закрыты; дальше ревью Codex.
ark-hub S07: ревью Codex остатка Pack 1 (круг 1, Needs changes: 5 major + 4 minor). Major 1–5 — `fe0ed30` fix: re-check and counting stay tied to the archive's own disk; OfflineKit 76/76. Minor 7 отклонён (после cancel приложение ставит новый TaskID); minor 6 (удаление не отменяет пересчёт), 8 (детерминированный тест запоздалого колбэка), 9 (тесты A→B→A, отказ итогового save) — бэклог.
ark-hub S07: ревью Codex круг 2 — major 1–5 закрыты; новые major (гонка освежения закладки, постановка удалённой записи) и minor (остаток пачки при потере доступа, тесты пачки) — `b76e796`; KitCore 117/117, OfflineKit 78/78. Дальше круг 3 (потолок).
ark-hub S07: ревью Codex круг 3 (потолок) — major 1–2 круга 2 закрыты, новых block нет. Major «затирание фаз при повторном start()» — корень: .task окна перезапускает start() при каждом открытии окна; `9e2fc2d` start() однократный; OfflineKit 79/79. Бэклог Pack 1: повторная авторизация той же папки при accessDenied (заблокирована hasUnfinished — решение UX за Di-kairos), удаление не отменяет пересчёт, тест отмены после await различать от remove, детерминированный тест запоздалого колбэка, тесты A→B→A и отказа итогового save.
- ark-hub S07: повторный выбор той же папки при незаконченных загрузках возвращает доступ и продолжает их (8fa8c8a).
- ark-hub S07: панель «Мій набір» показывает причину отказа в смене диска (7398534).
- ark-hub S07: русский интерфейс, 376 строк + шаблон «Ключі» (47b7811, D-023); формулировки ждут Di-kairos; ru-поля данных списков — отдельный пакет.
- ark-hub S07: русские названия в списках ковчега, 752 поля, сверка Antigravity (7084883). Тесты Keychain (9) не перепроверены: экран был заблокирован.
S10 (2026-12-17): закрыта, отчёт — `progress-report-session10.md`; полки «Авторська пісня» и «Сцена та екран» 50/50, музыка 607 (12/15). Тесты на `c1e8946`: KitCore 117/117, OfflineKit 80/80.
- ark-hub S08: юзабилити «понятно бабушке» — кнопки со словами, вопрос перед отменой, «Завантажити заново…», ручные характеристики без блокировки загрузки (e5c94b3); тексты — таблица у Di-kairos.
- ark-hub S08: ревью Codex «Завантажити заново…» — 3 круга (997a1fd, 1f89cc3, b7944f8); бэклог: macDone при ручных характеристиках, VoiceOver-метки с названием архива, тесты сети/save/параллельного add и лимита replacing, разные причины отказа Корзины.
- ark-hub S08: тексты «понятно бабушке» (пункты 9–21) утверждены Di-kairos и внесены в uk/ru (9fa59fc); «архіви» оставлены. en не менялся.
- ark-hub S08: приложение → «Digital Ark» / «Ковчег» (ark-hub D-009), bundle ID com.dikairos.digitalark, раздел → «Твоя колекція» (e24099e). Пакет A из трёх. Пакет B — «Огляд»: комната «Музика» (Rubis установлен → открыть, нет → страница загрузки) и строка о Paranoid Tools в «Ключах» (153bdbe); ревью Codex Needs changes → 95e8f34 (сбой запуска Rubis, VoiceOver, тест ссылок); Keychain-карта старых сборок не мигрирует — пользователей нет. Дальше C — документы и README.
- ark-hub S09: пакет C — README (команда `codesign` под `Digital Ark.app`, «Your Collection», «Overview») (e0b5049), листинг и D-024 (c0cef3a).
S11: «Африканська популярна музика» 50/50 (музыка 653); HEAD `a2bc4ed` feat: Ark African popular shelf filled to 50 albums. KitCore 117/117, OfflineKit 82/82.
S11: «Реггі та Кариби» и «Кантрі» 50/50 — музыка заполнена, 750; HEAD `e689555` feat: Ark reggae & Caribbean and country shelves filled to 50 albums. KitCore 117/117, OfflineKit 82/82.
S11: классика заполнена — 11 жанров × 50 = 550; HEAD `3af025d` feat: Ark classical shelves filled to 50 works each (11 genres, 550). KitCore 117/117, OfflineKit 82/82.
S11: книги заполнены — 17 жанров × 100 = 1700; HEAD `a65150d` feat: Ark book shelves filled to 100 works each (17 genres, 1700). KitCore 117/117; OfflineKit 68/82 — 14 падений KeysMapTests на Keychain (-25308, Mac заблокирован), перепроверить на разблокированном.
S11: фильмы заполнены — 16 жанров × 100 = 1600; HEAD `990d41e` feat: Ark film shelves filled to 100 films each (16 genres, 1600). KitCore 117/117; OfflineKit 68/82 — те же 14 падений KeysMapTests на Keychain (-25308, Mac заблокирован).
S11 закрыта (2026-12-21): ковчег заполнен — 4600 позиций; код `990d41e`. KitCore 117/117, OfflineKit 82/82 (перепрогон на разблокированном Mac). Отчёт — `progress-report-session11.md`, старт S12 — `docs/sessions/SESSION_12_KICKOFF.md`.
S12: PDF и CSV ковчега по жанрам (D-025); HEAD `85e0753` feat: Ark PDF and CSV grouped by genre, with a genre contents page (D-025). Ревью Codex Approve (2 круга). KitCore 117/117, OfflineKit 84/84.
S12: полная сверка книг и фильмов с Wikidata (D-026); HEAD `201002a` fix: Ark films and books checked against Wikidata — 4 wrong film ids, 13 titles, 6 years (D-026). KitCore 117/117, OfflineKit 84/84.
S12 закрыта (2026-12-21): PDF и CSV по жанрам (D-025), сверка книг и фильмов с Wikidata (D-026); код `d2a3930` (Pack 5A.5 из параллельной сессии ark-hub S11). KitCore 131/131, OfflineKit 88/88. Отчёт — `progress-report-session12.md`, старт S13 — `docs/sessions/SESSION_13_KICKOFF.md`.
S13: повторное ревью «Ключів» (D-020, Pack 2.5); HEAD `7e3f9f9` fix: Keys keep the draft and the new question when a save fails (Codex review, S13). KitCore 131/131 (не перепрогонялся), OfflineKit 93/93.
S13 закрыта (2026-12-21): повторное ревью «Ключів» и правки (D-020, Pack 2.5, `7e3f9f9`); код `64e9084` (тексты «Перевір сам» из параллельной сессии). OfflineKit 93/93 на `7e3f9f9`. Отчёт — `progress-report-session13.md`, старт S14 — `docs/sessions/SESSION_14_KICKOFF.md`.
S14: бэклог CSV/PDF (D-025); HEAD `9fbaea0` fix: CSV formula guard catches a leading line break; a section title never ends a contents page. Ревью Codex `gpt-6.2-sol` medium: Needs changes ×2 (тесты) → Approve. KitCore 131/131 (не перепрогонялся), OfflineKit 96/96.
Из ark-hub S13 (2026-12-22): HEAD `4159296` fix(check-it-yourself): mark Terminal disclosures as for experts — пометка «(для опытных)» у двух раскрытий экрана «Перевір сам», en/ru/uk; OfflineKit 96/96; ревью Codex `gpt-6.2-sol` medium: Approve.
S14 закрыта (2026-12-22): бэклог CSV/PDF (D-025, `9fbaea0`); код `4159296` (пометка «для опытных» из параллельной сессии). OfflineKit 96/96. Отчёт — `progress-report-session14.md`, старт S15 — `docs/sessions/SESSION_15_KICKOFF.md`.
S15: английская система получает английский интерфейс (D-027); HEAD `f8b54df` fix: English system gets the English interface, not Ukrainian. Найдено на ручной проверке «Ключів»: меню украинское, вопросы английские. Ревью Codex `gpt-6.2-sol` medium: Needs changes → Approve. OfflineKit 97/97.
S15 закрыта (2026-12-26): ручная проверка «Ключів», D-027 (`f8b54df`); в рабочем дереве незакоммиченная правка окна «Новий запис» (D-020, дополнение S15). OfflineKit 97/97. Отчёт — `progress-report-session15.md`, старт S16 — `docs/sessions/SESSION_16_KICKOFF.md`.
Из ark-hub S16 (2026-12-28): сайт опубликован (D-028) — Support, Privacy Policy и каталог на `di-kairos.github.io/offline-kit-site`.
HEAD `2be8b59` docs(site): support and privacy pages published with the catalog (D-028); код приложения — `f8b54df`.
S16: D-029 — скриншоты стора и Review Notes; Codex три прохода, содержательных замечаний не осталось. Код приложения не менялся, тесты не запускались.
S16: число произведений в текстах — 4 600 (приложение en/ru/uk, PDF, листинг); HEAD `5dd5ede`. Сборка Debug прошла, тесты не запускались (тесты «Ключей» вызывают окна связки ключей).
S16: D-030 — живой проход Review Notes: загрузка, докачка после перезапуска, пауза, сумма совпала; тесты 97/97 и 131/131; README — названия разделов как в приложении.
S16: D-031 — кнопка «Download 1 Archive», строка про сервер, строка «Folder» на This Mac. Галочки My Kit не исправлены: три прохода ревью не сошлись, нужна развилка Di-kairos (D-031).
S16: D-032 — ручной набор: после правки галочки в наборе ровно отмеченное, место само не дозаполняется. KitCore 136/136, OfflineKit 98/98, Codex Approve.
S19 (ark-hub, 2026-12-30): вопрос из нескольких строк в «Ключах» — одной строкой; HEAD `32e5f76` fix(keys): pasted multi-line question is stored as one line. OfflineKit 98/98.
