---
project: offline-kit-app
ecosystem: standalone
repo: https://github.com/Di-kairos/offline-kit-app
status: active
stack: [Swift 6, SwiftUI, Xcode]
hosting: "Mac App Store (iOS вторым шагом); код только локально + GitHub"
head: "b343323"
tests: "swift test KitCore 98/98"
last_session: 01
last_reviewed: 2026-11-30
keywords: [offline, local-ai, kiwix, privacy, mac-app-store, ios, niche-lab]
links:
  decisions: DECISIONS.md
  spec: docs/SPEC.md
  build_plan: docs/PLAN.md
  latest_kickoff: docs/sessions/SESSION_02_KICKOFF.md
  plan: "/Volumes/X10 Pro/NEW PROJECTS/02-experiments/offline-kit-app/PLAN.md"
  check: "/Volumes/X10 Pro/NEW PROJECTS/01-directions/offline-kit.data/CHECK.md"
  content_source: ../offline-kit/
  reference_release_pipeline: ../notebook-pdf/
next_actions:
  - "S02: Pack 1 (KitCore, Sonnet ×4) + Pack 2 (данные, Haiku ×3) — docs/sessions/SESSION_02_KICKOFF.md"
  - "Ждёт Di-kairos: название (D-003 п. 6), вид экранов, граница бесплатного режима и цена, модели без фильтров, «Списки» в 1.0 или 1.1 (docs/PLAN.md §5)"
  - "Дедлайн выкладки Mac: 2026-12-13 (старт + 14)"
---

# offline-kit-app — живое состояние

## Что это
План офлайн-набора под железо для Mac и iPhone. Продукт niche-lab (D-027). Спецификация — `docs/SPEC.md`.

## Текущее состояние
S00 (2026-11-29): фундамент, спецификация и план сборки после аудита Codex (D-002).
S01 (2026-11-29): Pack 0 закрыт — spike в песочнице подтвердил скан, bookmark, загрузку по SPEC §6, OPDS, сон (D-003);
контракты KitCore и решения по остаткам Codex (D-004); кандидаты названия ждут выбора.
HEAD `b343323` (fix(kitcore): downloader re-review — no destructive publish fallback, ownership-checked cleanup).
