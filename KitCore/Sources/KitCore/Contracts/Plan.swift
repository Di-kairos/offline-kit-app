// Контракт: Planner — чистая функция (SPEC §4). Реализация — Pack 1a.
import Foundation

/// Ручные правки поверх подбора (SPEC §4 п. 6).
public struct PlanOverrides: Codable, Sendable, Equatable {
    /// Выбранная руками модель; nil — по правилам. Пустая строка не допускается.
    public var modelID: String?
    /// Явно включённые/выключенные архивы по `KiwixEntry.id`.
    public var kiwixOn: Set<String>
    public var kiwixOff: Set<String>
    public init(modelID: String? = nil, kiwixOn: Set<String> = [], kiwixOff: Set<String> = []) {
        self.modelID = modelID; self.kiwixOn = kiwixOn; self.kiwixOff = kiwixOff
    }
}

public struct PlanInput: Sendable, Equatable {
    public var hardware: HardwareProfile
    /// Том для архивов (выбранный диск).
    public var archiveVolume: VolumeInfo
    /// Том для модели: системный, пока нет галочки «модели лежат на выбранном диске» (тогда == archiveVolume).
    public var modelVolume: VolumeInfo
    /// Бюджет выбранного диска с ползунка; nil — по умолчанию (`defaultBudget`).
    public var archiveBudget: Bytes?
    /// ISO 639-3 языка пользователя.
    public var language: String
    public var catalog: Catalog
    /// Живые размеры из OPDS/meta4 по `KiwixEntry.id`; нет записи — `snapshotSizeBytes`.
    public var liveSizes: [String: Bytes]
    public var overrides: PlanOverrides

    public init(hardware: HardwareProfile, archiveVolume: VolumeInfo, modelVolume: VolumeInfo, archiveBudget: Bytes?,
                language: String, catalog: Catalog, liveSizes: [String: Bytes], overrides: PlanOverrides) {
        self.hardware = hardware; self.archiveVolume = archiveVolume; self.modelVolume = modelVolume
        self.archiveBudget = archiveBudget; self.language = language; self.catalog = catalog
        self.liveSizes = liveSizes; self.overrides = overrides
    }
}

public enum PlanItemStatus: Sendable, Equatable {
    case included
    /// Видна серым с пометкой «не влезает» (ручная правка или жадный подбор не уместил).
    case doesNotFit
    /// Файл больше `maxFileSizeBytes` тома (FAT32).
    case blockedByFileSystem
    case excludedByUser
}

public struct PlannedArchive: Sendable, Equatable {
    public var entry: KiwixEntry
    public var sizeBytes: Bytes
    public var status: PlanItemStatus
    /// Более лёгкий вариант той же группы, если есть («без картинок»).
    public var lighterAlternative: KiwixEntry?
}

public enum NoModelReason: Sendable, Equatable { case memoryBelow16GB, intel, nothingFitsBudget }

public enum ModelPick: Sendable, Equatable {
    case model(ModelEntry, status: PlanItemStatus, lighter: ModelEntry?, stronger: ModelEntry?)
    case none(NoModelReason)
}

public struct Plan: Sendable, Equatable {
    public var model: ModelPick
    public var archives: [PlannedArchive]
    /// Запас (10 % бюджета) по томам: uuid → байты.
    public var reserveBytes: [String: Bytes]
    /// Использовано из бюджета: uuid → байты.
    public var usedBytes: [String: Bytes]
    public var budgetBytes: [String: Bytes]
}

public enum PlanError: Error, Sendable, Equatable {
    /// Бюджет меньше минимального набора (медицинский минимум + запас) — сообщение вместо плана.
    case budgetBelowMinimum(needed: Bytes, budget: Bytes)
}

public protocol Planning: Sendable {
    /// Детерминирована: одинаковый вход → одинаковый выход (фикстуры Pack 1a).
    func plan(_ input: PlanInput) -> Result<Plan, PlanError>
}

/// Бюджет тома по умолчанию: `clamp(свободно − max(50 ГБ, 15 % тома), 0, свободно)` (SPEC §4 п. 1).
public func defaultBudget(_ v: VolumeInfo) -> Bytes {
    let keep = max(50 * Bytes.gigabyte, v.totalBytes * 15 / 100)
    return min(max(v.availableBytes - keep, 0), v.availableBytes)
}
