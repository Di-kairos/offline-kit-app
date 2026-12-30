# App Store listing — English (U.S.) · воронка внимания

Поля для App Store Connect по этапам воронки niche-lab: показы → просмотры → загрузки. Лимиты Apple в скобках.
Статус: **v5 (S16): сверено с кодом и каталогом 2026-12-28 (D-033), проверку Di-kairos передал Claude.** Приложение
бесплатное целиком (D-009). Название — «Digital Ark» (ark-hub D-009). «Ключи» в описании есть; «Музыка» — нет: это
отдельное приложение вне Mac App Store.
Правила: Kiwix, Wikipedia, LM Studio — только текстом в описании как совместимость; в названии, подзаголовке, keywords и
в подписях скриншотов их нет (Guideline 2.3.7, SPEC §9); в самом интерфейсе на снимках они видны. Цену в тексты не пишем. Приватность — по SPEC §7.
Keywords не повторяют слова из Name и Subtitle — Apple ищет и по ним.

Как работает каждый этап:
- **Показ** (поиск: название, подзаголовок, скриншоты 1–3) — результат и ситуация, а не описание механизма.
- **Просмотр** (промо, первые строки описания) — метка ситуации вопросом читателя: «что влезет на мой диск и что
  потянет мой Mac?». Сразу честно: набор готовится заранее, пока есть интернет.
- **Загрузка** (описание) — аудит обвинений фактом: работает с бесплатными Kiwix и LM Studio; модель качает LM Studio;
  фильмы и книги — чек-лист, а не загрузки; докачка — там, где позволяет сервер. Человек узнаёт границы до установки.

---

## 1. Показ

### Name (30)

Digital Ark: Offline Kit

### Subtitle (30)

Plan your library and local AI

### Screenshot captions (1–3 видны в поиске)

1. See what fits on your drive — «This Mac»: чип, память, диск, ползунок места.
2. A model sized for your Mac's memory — «My Kit»: полоса места, модель, архивы.
3. Four steps to an offline kit — «Overview»: четыре шага и комнаты ковчега.
4. 4,600 works worth keeping — «Your Collection» (было «200 works»: в списках 4 600 позиций).
5. Turn off Wi‑Fi and check — «Offline Check».
6. Leave the downloads running — «Downloads» с идущей загрузкой.

Собраны 2026-12-28 (D-029, D-030): `store/screenshots/mac/`, 2880×1800, вторая строка подписи — в D-029.
На `6-downloads.png` старый текст о сервере (до D-031) — переснять при следующей загрузке.

## 2. Просмотр

### Promotional text (170)

Set it up while you're online. See what fits on your Mac or external drive, then download and verify the archives. Free, with no ads, accounts, or in-app purchases.

### Description (4000)

How much of an offline library fits on the drive you already have? Digital Ark measures your Mac, shows what fits, and downloads the archives for you while you're online. On supported Macs, it also recommends an AI model based on memory and disk space.

It works with free apps you install yourself: the archives open in Kiwix, the AI model runs in LM Studio. No Terminal commands needed.

YOUR MAC, MEASURED
Chip, memory, and free space on the system disk or an external drive. Set how much space to give, and the plan updates as you move the slider.

AN AI MODEL THAT FITS
One recommended model for your Mac's memory, with a sentence on why and its size on disk. A step-by-step guide to set it up in LM Studio, with the model link ready to copy. The model itself downloads in LM Studio. Model recommendations need Apple silicon, at least 16 GB of memory, and enough disk space; on other Macs you still plan the library.

KNOWLEDGE THAT FITS
Offline archives in order of what matters first: medicine, Wikipedia in your language (English when yours isn't available), home repair, dictionaries, books. Each shows its size. What doesn't fit stays on the list, and some archives offer a lighter version. Untick what you don't need: once you edit the selection, no other archives are added automatically.

DOWNLOADS YOU CAN LEAVE RUNNING
Large archives, some over 100 GB, one at a time, straight to the drive you chose. Close the window and they keep going. After a dropped connection or a restart, a download picks up where it stopped whenever the server allows it. Every finished archive is checked against its published checksum.

YOUR COLLECTION
Four lists, 4,600 works in all — world music, classical music, films, and books — sorted by genre. Titles, creators, years, and genres only: a checklist of what you own, not a source of downloads.

WHERE THE KEYS ARE
A note for your family on where important keys and documents are kept. Write where things are; the app asks you not to enter passwords or codes. It stays on this Mac, is not synced, and opens with Touch ID or your Mac password.

CHECK IT FOR REAL
Turn off Wi‑Fi, then open an article, ask your AI model a question if your kit has one, and build a route on your phone. Tick each one as it works.

FREE, ALL OF IT
Every feature is free. No ads, no accounts, no in-app purchases.

PRIVATE BY DESIGN
Your Mac's hardware details stay on your Mac. No accounts, no built-in analytics, no telemetry. The catalog and download servers see your IP address and what you request.

Medical archives are reference content, not medical advice.

Requires macOS 14 or later.

Kiwix, Wikipedia, and LM Studio are trademarks of their respective owners. Digital Ark is independent and is not affiliated with or endorsed by them.

### Keywords (100)

llm,internet,encyclopedia,knowledge,prepper,survival,emergency,blackout,checklist,medical,model,disk

## 3. Что вынесено из листинга

- Review Notes — `store/review-notes-en.md` (D-029): объяснение 4.2, сценарий по шагам, лицензии архивов.
- Support URL — https://di-kairos.github.io/offline-kit-site/ · Privacy Policy URL —
  https://di-kairos.github.io/offline-kit-site/privacy.html (D-028).
- Kiwix: согласие получено письмом 2026-12-30 (Ticket#166390; ark-hub D-014) — строка об этом в Review Notes. Оговорка
  о товарных знаках в описании остаётся: Kiwix её не требует, просит только не писать двусмысленно.
- Название: поиск в MAS (D-007) не проверяет права на знак — до Pack 6.
