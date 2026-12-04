# App Store listing — English (U.S.) · воронка внимания

Поля для App Store Connect по этапам воронки niche-lab: показы → просмотры → загрузки → покупки. Лимиты Apple в скобках.
Статус: **черновик v3 (S04) после двух проходов критики Codex и независимого research; финал за Di-kairos.** Название — кандидат D-007.
Правила: Kiwix, Wikipedia, LM Studio — только текстом в описании как совместимость; в названии, подзаголовке, keywords и
на скриншотах их нет (Guideline 2.3.7, SPEC §9). Цену в тексты не пишем. Приватность — по SPEC §7.
Keywords не повторяют слова из Name и Subtitle — Apple ищет и по ним.

Как работает каждый этап:
- **Показ** (поиск: название, подзаголовок, скриншоты 1–3) — результат и ситуация, а не описание механизма.
- **Просмотр** (промо, первые строки описания) — метка ситуации вопросом читателя: «что влезет на мой диск и что
  потянет мой Mac?». Сразу честно: набор готовится заранее, пока есть интернет.
- **Загрузка** (описание) — аудит обвинений фактом: работает с бесплатными Kiwix и LM Studio; модель качает LM Studio;
  фильмы и книги — чек-лист, а не загрузки; докачка — там, где позволяет сервер. Человек узнаёт границы до установки.
- **Покупка** — точная граница бесплатного и полного; без «whole kit», без давления. Платное на скриншотах помечено.

---

## 1. Показ

### Name (30)

Digital Ark: Offline Kit

### Subtitle (30)

Library and AI for no internet

### Screenshot captions (1–3 видны в поиске; платное помечено — Guideline 2.3.2)

1. See what fits on your drive — «Мой Mac»: выбранный диск, бюджет, полоса места.
2. A model sized for your Mac's memory — «План»: модель, почему она, размер; архивы «входит / не влезает».
3. Download one medical archive free — «Загрузки»: медицинский архив, полоса, проверка суммы.
4. Full version · 200 works worth keeping — «Цифровой ковчег».
5. Full version · Turn off Wi‑Fi and check — «Проверка».

## 2. Просмотр

### Promotional text (170)

Set it up while you're online. See what fits on your Mac or external drive, then download and verify a medical reference for free. A one-time purchase queues the rest.

### Description (4000)

How much of an offline library fits on the drive you already have? Digital Ark measures your Mac, shows what fits, and downloads the archives for you while you're online. On supported Macs, it also recommends an AI model based on memory and disk space.

It works with free apps you install yourself: the archives open in Kiwix, the AI model runs in LM Studio. No Terminal commands.

YOUR MAC, MEASURED
Chip, memory, and free space on the system disk or an external drive. Set how much space to give, and the plan updates as you move the slider.

AN AI MODEL THAT FITS
One recommended model for your Mac's memory, with a sentence on why and its size on disk. A step-by-step guide to set it up in LM Studio, with the model link ready to copy. Model recommendations need Apple silicon and at least 16 GB of memory; on other Macs you still plan the library.

KNOWLEDGE THAT FITS
Offline archives in order of what matters first: medicine, Wikipedia in your language (English when yours isn't available), home repair, dictionaries, books. Each shows its size. What doesn't fit stays on the list, with a lighter version when one exists.

DOWNLOADS YOU CAN LEAVE RUNNING
Archives up to 127 GB, one at a time, straight to the drive you chose. Close the window and they keep going. After a dropped connection or a restart, a download picks up where it stopped whenever the server allows it. Every finished archive is checked against its published checksum.

THE DIGITAL ARK
Four lists of 50 — world music, classical music, films, and books — arranged by date, from ancient to modern. Titles and creators only: a checklist of what you own, not a source of downloads. The free version previews five from each list.

CHECK IT FOR REAL
Turn off Wi‑Fi, then open an article, ask your model a question, and get directions on your phone. Tick each one as it works.

FREE AND FULL VERSION
Free: the scan, your whole plan, the AI setup guide, and one medical archive downloaded and verified. Links to every archive's page stay free.
Full version, a one-time purchase: queue all the archives you choose, edit and save the plan, the offline Check, and the full Digital Ark with your own titles and a printable PDF.
The AI model downloads in LM Studio, not in Digital Ark.

PRIVATE BY DESIGN
Your Mac's hardware details stay on your Mac. No accounts, no built-in analytics, no telemetry. The catalog and download servers see your IP address and what you request; Apple handles the purchase.

Medical archives are reference content, not medical advice.

Requires macOS 14 or later.

Kiwix, Wikipedia, and LM Studio are trademarks of their respective owners. Digital Ark is independent and is not affiliated with or endorsed by them.

### Keywords (100)

llm,ai,local,encyclopedia,library,prepper,survival,checklist,medical,reference,storage,model,privacy

## 3. Покупка (в приложении)

### In-App Purchase · Display Name (30)

Full Toolkit

### In-App Purchase · Description (45)

Queue archives, edit plans, and export lists

### Экран «План», блок покупки (`UnlockSection`)

Заголовок: Full version

Текст: Choose the archives you want and download them in one queue. Edit and save your plan, run the offline Check, and add your own titles to the Digital Ark with a printable PDF.

Кнопки: Unlock for {цена из StoreKit} · Restore Purchases

Строка под кнопками: One-time purchase. No subscription.

## 4. Что вынесено из листинга

- Review Notes (Pack 6): объяснение 4.2 (скан, раскладка места, загрузчик с проверкой — не список ссылок), бесплатный
  сценарий по шагам, лицензии архивов, «медицина — справочник».
- Privacy Policy URL — сайт Pack 6 (Guideline 5.1.1), ссылка и в приложении.
- Письмо Kiwix (contact@kiwix.org) — вежливое согласие на упоминание; решение Di-kairos.
- Название: поиск в MAS (D-007) не проверяет права на знак — до Pack 6.
