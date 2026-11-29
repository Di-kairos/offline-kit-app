# CLAUDE.md — offline-kit-app
# Mac + iPhone: план офлайн-набора под твоё железо | Mac App Store

Глобальные правила: `/Volumes/X10 Pro/projects/CLAUDE.md`. Здесь — только специфика проекта.

---

## 0. Context

**Продукт:** приложение считывает чип, память и свободное место (или их вводят руками) и выдаёт готовый план
офлайн-набора: какую модель ИИ и квант брать, чем запускать (LM Studio / Ollama), как настроить; какие вики и
справочники Kiwix скачать под выбранный объём; списки «что иметь офлайн» — музыка, классика, фильмы, книги.
**Не является:** чатом с моделью (это Locally AI, LM Studio) и читалкой Kiwix — приложение планирует и скачивает ZIM,
читают и запускают другие программы.
**Обещание:** характеристики Mac никуда не отправляются; своей аналитики, аккаунтов и телеметрии нет (позиционирование
как у paranoid-tools). Точная формулировка и список соединений — `docs/SPEC.md` §7.
**Списки медиа — только названия произведений**, без источников скачивания. Списки свои или из открытых данных
(Wikidata, MusicBrainz — CC0); чужие подборки целиком не копируем.
**Цена:** бесплатная загрузка + разовая покупка внутри (niche-lab D-023); граница и цена — `docs/SPEC.md` §8.
**Откуда:** niche-lab `/Volumes/X10 Pro/NEW PROJECTS/` — D-026, D-027, `01-directions/offline-kit.data/CHECK.md`,
`02-experiments/offline-kit-app/PLAN.md`.
**Контент:** публичный гайд Di-kairos `/Volumes/X10 Pro/projects/offline-kit/` (таблица «память → модель», `full-kit.md`,
`kiwix.txt`) — первоисточник каталога.
**Repo:** github.com/Di-kairos/offline-kit-app (private)
**Критерий успеха:** proceeds ≥ $1 в App Store Connect за 30 дней с выхода. Нет — KILL, пост-мортем в niche-lab
`02-experiments/offline-kit-app/RESULT.md`.

## 1. Stack

- Xcode, Swift 6, SwiftUI multiplatform (macOS сначала, iOS вторым шагом), `project.yml` → `xcodegen generate`.
- Железо: `sysctl` (`hw.memsize`, `machdep.cpu.brand_string`), свободное место — `volumeAvailableCapacityForImportantUsage`.
  Обязательные данные скана — память, архитектура, ёмкость; названия — по возможности.
- Каталоги: Kiwix OPDS `opds.library.kiwix.org/catalog/v2/entries`, выпуск и SHA-256 — из `.meta4` на `download.kiwix.org`;
  каталог моделей — свой JSON на GitHub Pages.
- Образец подписи, выкладки и support-страницы: `/Volumes/X10 Pro/projects/notebook-pdf/` (`site/`, `store/`).
- Bundle id: `com.dikairos.<name>` после выбора названия.

## 2. Scope MVP (заморожен до первого доллара)

Полностью — `docs/SPEC.md` §3. Сборка — 7 рабочих дней в четыре сессии, `docs/PLAN.md`. Не делаем: Telegram-бот, веб, Windows, запуск
моделей внутри приложения, источники скачивания медиа, аккаунты.

## 3. Правила

- `docs/SPEC.md` — единственная живая спецификация. Загрузчик — строго по SPEC §6.
- В каталог Kiwix — только архивы с лицензией, разрешающей коммерческое использование (iFixit — нет, D-002).
- App Review 4.2: приложение не должно быть «списком ссылок» — скан железа, раскладка диска и загрузка ZIM обязательны в MVP.
- Название — без чужих товарных знаков (Kiwix, Wikipedia, LM Studio, Ollama — только в описании как совместимость);
  коллизии в MAS проверить до первой строки кода.
- ЕС в доступности исключён (DSA), как у Notebook PDF.
- Публикация в App Store — только по явному «публикуй» от Di-kairos.
- Продвижение — только после фразы Di-kairos «начинаем продвижение» (глобальный §3.3).

## 4. Навигация

- `PROGRESS.md` — состояние · `DECISIONS.md` — D-XXX · `docs/SPEC.md` — спецификация · `docs/PLAN.md` — план сборки · `docs/sessions/` — kickoff/отчёты
- niche-lab: `/Volumes/X10 Pro/NEW PROJECTS/` — рамка, проверка идеи, выдача стора
