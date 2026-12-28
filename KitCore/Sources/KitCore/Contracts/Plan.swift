// Контракт: Planner — чистая функция (SPEC §4). Реализация — Pack 1a.
import Foundation

/// Ручные правки поверх подбора (SPEC §4 п. 6).
public struct PlanOverrides: Codable, Sendable, Equatable {
    /// Выбранная руками модель; nil — по правилам. Пустая строка не допускается.
    public var modelID: String?
    /// Явно включённые/выключенные архивы по `KiwixEntry.id`.
    public var kiwixOn: Set<String>
    public var kiwixOff: Set<String>
    /// Ручной набор (D-032): не nil — в плане ровно эти архивы (`KiwixEntry.id`, вариант закреплён), свободное место
    /// само не дозаполняется; `kiwixOn` и `kiwixOff` тогда не читаются. nil — подбор по правилам.
    public var kiwixOnly: Set<String>?
    /// «Без модели» (D-011): план без нейросети, место модели свободно. Сильнее `modelID`.
    public var noModel: Bool
    public init(modelID: String? = nil, kiwixOn: Set<String> = [], kiwixOff: Set<String> = [], kiwixOnly: Set<String>? = nil,
                noModel: Bool = false) {
        self.modelID = modelID; self.kiwixOn = kiwixOn; self.kiwixOff = kiwixOff; self.kiwixOnly = kiwixOnly
        self.noModel = noModel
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

public enum NoModelReason: Sendable, Equatable { case memoryBelow16GB, intel, nothingFitsBudget, userChoice }

/// Почему выбранная руками модель не может войти в набор (D-011). Причины отдаёт планировщик — экран и Markdown их только показывают.
public enum ModelBlocker: Sendable, Hashable {
    /// Intel: рекомендованный способ запуска (LM Studio) на этом Mac не работает.
    case intel
    /// Памяти Mac меньше проверенного минимума (16 ГБ).
    case memoryBelowMinimum
    /// Самой модели нужно больше памяти, чем есть.
    case modelNeedsMoreMemory
    /// Файл модели больше предела файловой системы тома (FAT32).
    case fileSystem
    /// Файл модели больше места, оставшегося для неё.
    case space
}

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
    /// Выбранной руками модели больше нет в каталоге (или она gated): подбор пошёл по правилам, экран это показывает.
    public var modelChoiceMissing = false
    /// Сколько места на томе модели у неё есть: бюджет − запас (− медицинский минимум на общем томе). Экран сравнивает с ним размер.
    public var modelRoomBytes: Bytes = 0
    /// Причины, по которым выбранная руками модель не `.included` (пусто у автоподбора и у модели, которая подходит).
    public var modelBlockers: [ModelBlocker] = []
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
