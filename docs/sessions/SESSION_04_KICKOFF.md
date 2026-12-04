# SESSION_04_KICKOFF — offline-kit-app

## Читать
1. `CLAUDE.md`, `PROGRESS.md`, `DECISIONS.md` — D-006, D-007, D-008
2. `progress-report-session03.md`
3. `docs/SPEC.md` §3 (экраны, «Списки»), §8 (покупка), §9 (App Review)
4. `docs/PLAN.md` Pack 4, Pack 5, Pack 6, §5 (что ждёт Di-kairos)
5. `KitCore/Sources/KitCore/Contracts/Purchase.swift`, `OfflineKit/AppModel.swift`, `OfflineKit/ListsView.swift`, `OfflineKit/ArkPDF.swift`

## Состояние на старт
`main` `78fb331` (feat(lists): own items and printable Digital Ark PDF in the full version (D-008)) + handoff.
`swift test --package-path KitCore` 99/99; `xcodebuild -project OfflineKit.xcodeproj -scheme OfflineKit -destination
'platform=macOS' -derivedDataPath build/dd test` — 11 тестов зелёные. Экраны Mac готовы на английском.

## Фокус S04
1. **Pack 4 — StoreKit 2:** настоящий `PurchaseStore` по контракту, `unlock.full`, право только по
   `VerificationResult.verified`, `currentEntitlements` при запуске, `Transaction.updates`, «Восстановить» через
   `AppStore.sync()`, возврат снимает право, pending и отмена — не ошибки. Тесты на локальном файле `.storekit`.
2. **Перевод интерфейса ru / uk** (String Catalog); тексты — черновик Claude, финал за Di-kairos.
3. **Pack 5:** живой обрыв и докачка в приложении на внешнем диске; полное ревью Codex; PDF — пробная печать.
4. **Pack 6** — по готовности и только после явного «публикуй».

## Ждёт Di-kairos
- Утвердить состав «Цифрового ковчега» 4×50 (`tools/lists_pick.json`).
- Название приложения: кандидат «Цифровой ковчег» / Digital Ark — да или нет (bundle id меняется до Pack 6).
- Граница бесплатного режима и цена — без ответа остаётся SPEC §8 ($9.99).

## Готово, когда
Покупка проходит на локальном StoreKit (покупка, отмена, pending, восстановление, возврат); интерфейс на ru и uk;
приложение запущено, каждый раздел снят скриншотом; дедлайн выкладки Mac — 2026-12-13.
