// Контракт: разовая покупка `unlock.full` (SPEC §8). Экраны Pack 3 зависят только от него;
// реализация на StoreKit 2 — Pack 4, до неё — `StubPurchaseStore`.
import Foundation
import Observation

public enum PurchaseProduct {
    public static let unlockFull = "unlock.full"
}

/// Итог нажатия «Купить». Отмена и «ждёт одобрения» (Ask to Buy) — не ошибки.
public enum PurchaseOutcome: Sendable, Equatable {
    case purchased, pending, cancelled
}

public enum PurchaseError: Error, Sendable, Equatable {
    /// StoreKit не вернул продукт (нет сети при первом запуске, продукт не заведён).
    case productUnavailable
    /// Транзакция не прошла проверку подписи — право не даём.
    case failedVerification
    case store(String)
}

/// Владелец права на полный режим. Право — только по проверенной транзакции; купленное работает без сети.
@MainActor
public protocol PurchaseStore: AnyObject, Observable {
    /// Куплено ли. `false`, пока `refresh()` не отработал.
    var isUnlocked: Bool { get }
    /// Цена строкой из StoreKit (`Product.displayPrice`); `nil`, пока продукт не загружен. В коде числа нет.
    var displayPrice: String? { get }
    /// При запуске: `Transaction.currentEntitlements` + загрузка продукта; слушатель `Transaction.updates`.
    func refresh() async
    func purchase() async throws -> PurchaseOutcome
    /// «Восстановить покупки» — `AppStore.sync()`, затем `refresh()`.
    func restore() async throws
}

/// Заглушка для экранов и превью до Pack 4.
@MainActor @Observable
public final class StubPurchaseStore: PurchaseStore {
    public var isUnlocked: Bool
    public var displayPrice: String?
    /// Что вернёт следующая `purchase()`.
    public var nextOutcome: PurchaseOutcome = .purchased

    public init(isUnlocked: Bool = false, displayPrice: String? = "$9.99") {
        self.isUnlocked = isUnlocked
        self.displayPrice = displayPrice
    }

    public func refresh() async {}

    public func purchase() async throws -> PurchaseOutcome {
        if nextOutcome == .purchased { isUnlocked = true }
        return nextOutcome
    }

    public func restore() async throws {}
}
