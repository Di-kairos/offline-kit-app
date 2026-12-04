import Foundation
import KitCore
import Observation
import StoreKit

/// Покупка `unlock.full` на StoreKit 2 (SPEC §8). Право — только по проверенной транзакции без возврата;
/// `currentEntitlements` StoreKit хранит локально, поэтому купленное работает без сети.
@MainActor @Observable
final class StoreKitPurchaseStore: PurchaseStore {
    private(set) var isUnlocked = false
    private(set) var displayPrice: String?
    @ObservationIgnored private var product: Product?
    @ObservationIgnored private var updates: Task<Void, Never>?

    func refresh() async {
        // Слушатель — один на жизнь приложения: ловит Ask to Buy, покупки с другого устройства и возвраты.
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let t) = result { await t.finish() }
                    await self?.updateEntitlement()
                }
            }
        }
        await updateEntitlement()
        if product == nil { await loadProduct() }
    }

    func purchase() async throws -> PurchaseOutcome {
        if product == nil { await loadProduct() }
        guard let product else { throw PurchaseError.productUnavailable }
        let result: Product.PurchaseResult
        do { result = try await product.purchase() } catch { throw PurchaseError.store(error.localizedDescription) }
        switch result {
        case .success(.verified(let t)):
            await t.finish()
            await updateEntitlement()
            return .purchased
        case .success(.unverified):
            throw PurchaseError.failedVerification
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    func restore() async throws {
        do { try await AppStore.sync() } catch { throw PurchaseError.store(error.localizedDescription) }
        await refresh()
    }

    private func loadProduct() async {
        product = try? await Product.products(for: [PurchaseProduct.unlockFull]).first
        displayPrice = product?.displayPrice
    }

    private func updateEntitlement() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == PurchaseProduct.unlockFull, t.revocationDate == nil {
                owned = true
            }
        }
        isUnlocked = owned
    }
}
