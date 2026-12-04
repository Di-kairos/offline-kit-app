import Foundation
import StoreKitTest
import Testing
@testable import OfflineKit
import KitCore

/// Pack 4: StoreKit 2 на локальном `OfflineKit.storekit`. Сессия StoreKit общая на процесс — тесты по очереди.
/// `product.purchase()` и `AppStore.sync()` в тесте открывают системное окно и блокируют StoreKit (грабли jsonl-workbench
/// D-011), поэтому покупка — через `SKTestSession.buyProduct`; ветки `purchase()` (pending / Ask to Buy, отмена) проверяются в sandbox (Pack 5):
/// `buyProduct` Ask to Buy обходит.
@MainActor @Suite(.serialized) struct PurchaseTests {
    let session: SKTestSession

    init() throws {
        let url = try #require(Bundle(for: Marker.self).url(forResource: "OfflineKit", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        session.resetToDefaultState()
        session.clearTransactions()
    }

    @Test func priceComesFromStoreAndNothingIsOwnedAtStart() async {
        let store = StoreKitPurchaseStore()
        await store.refresh()
        #expect(store.displayPrice == "$9.99")
        #expect(!store.isUnlocked)
    }

    /// Покупка прошлого запуска или с другого Mac — из `currentEntitlements` при запуске.
    @Test func earlierPurchaseUnlocksOnLaunch() async throws {
        _ = try await session.buyProduct(identifier: PurchaseProduct.unlockFull)
        let store = StoreKitPurchaseStore()
        #expect(await refreshed(store) { store.isUnlocked })
    }

    /// Возврат приходит через `Transaction.updates` — без повторного `refresh()`.
    @Test func refundRevokesAccess() async throws {
        _ = try await session.buyProduct(identifier: PurchaseProduct.unlockFull)
        let store = StoreKitPurchaseStore()
        #expect(await refreshed(store) { store.isUnlocked })
        let t = try #require(session.allTransactions().first { $0.productIdentifier == PurchaseProduct.unlockFull })
        try session.refundTransaction(identifier: t.identifier)
        #expect(await eventually { !store.isUnlocked })
    }

    /// `currentEntitlements` в тестовой сессии отстаёт от `buyProduct` на доли секунды — обновляем, пока не сойдётся (до 5 с).
    private func refreshed(_ store: StoreKitPurchaseStore, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<50 {
            await store.refresh()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<50 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }
}

private final class Marker {}
