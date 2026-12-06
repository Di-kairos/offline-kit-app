// Контракт: каталог (SPEC §5). Разбор и проверка смысла — Pack 1b; здесь только формы и правила.
import Foundation

/// Тексты на трёх языках интерфейса.
public struct Localized: Codable, Sendable, Equatable {
    public var en: String, ru: String, uk: String
    public init(en: String, ru: String, uk: String) { self.en = en; self.ru = ru; self.uk = uk }
}

public enum ModelRuntime: String, Codable, Sendable { case lmStudio = "lmstudio" }

/// Условия, на которых модель проверена руками (SPEC §5; остаток Codex «модели»).
public struct ModelTest: Codable, Sendable, Equatable {
    public var lmStudioVersion: String
    public var contextTokens: Int
    /// Mac, на котором проверено, напр. «Mac17,6 · 128 GB».
    public var machine: String
    /// ISO-дата «2026-11-29».
    public var date: String
}

public struct ModelEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// Точное имя для поиска в LM Studio (шаги установки).
    public var name: String
    /// Имя для экрана, напр. «Gemma 4 — лёгкая». Необязательное: старые каталоги без него читаются, на экране тогда `name`.
    public var title: Localized?
    public var runtime: ModelRuntime
    public var hfURL: URL
    public var revision: String
    public var variant: String
    public var sizeBytes: Bytes
    public var minMemoryBytes: Bytes
    /// Больше — лучше. Равенство → меньший размер → `id` (SPEC §4 п. 4).
    public var rank: Int
    public var license: String
    /// Требует входа на Hugging Face → в рекомендации не попадает.
    public var gated: Bool
    public var why: Localized
    /// nil — не проверена. Фраза «самая быстрая» и отметка «проверено» — только при не-nil.
    public var tested: ModelTest?
}

public enum KiwixFlavour: String, Codable, Sendable, CaseIterable {
    case maxi, nopic, mini
    /// Архив без вариантов: OPDS отдаёт пустой `<flavour>` (Stack Exchange, Gutenberg — факт 2026-12-03).
    case none = ""
    /// Порядок отступления, когда полный вариант не влез (SPEC §4 п. 5). `none` всегда один в группе.
    public static let fallbackOrder: [KiwixFlavour] = [.maxi, .nopic, .mini, .none]
}

public enum KiwixCategory: String, Codable, Sendable { case medicine, wikipedia, howto, dictionary, books }

/// Запись своего отбора. Ключ выпуска в OPDS — пара (`name`, `flavour`): OPDS отдаёт по одной свежей записи на пару
/// (факт D-003). Группа вариантов — записи с одинаковым `name`.
public struct KiwixEntry: Codable, Sendable, Equatable, Identifiable {
    /// `name/flavour`; у архива без вариантов — просто `name`.
    public var id: String { flavour == .none ? name : "\(name)/\(flavour.rawValue)" }
    /// Имя без варианта, вида `wikipedia_ru_all` (поле `<name>` в OPDS).
    public var name: String
    public var flavour: KiwixFlavour
    /// ISO 639-3, как в OPDS (`rus`, `eng`, `ukr`).
    public var language: String
    public var category: KiwixCategory
    /// Меньше — раньше. Медицина — 0.
    public var priority: Int
    /// Должна разрешать коммерческое использование (SPEC §5, D-002). Проверка — в Catalog и tools/kiwix_check.py.
    public var license: String
    public var rightsHolder: String
    public var title: Localized
    /// Размер из встроенного снимка; живой — из OPDS/meta4.
    public var snapshotSizeBytes: Bytes
}

/// Версия формата каталога, которую понимает эта сборка.
public let supportedCatalogSchemaVersion = 1

public struct Catalog: Codable, Sendable, Equatable {
    /// Целое. Больше `supportedCatalogSchemaVersion` → каталог отвергается целиком, берём последнюю исправную копию
    /// (решение остатка Codex «неизвестный schemaVersion»). Меньше — читаем, если поля совпадают.
    public var schemaVersion: Int
    public var models: [ModelEntry]
    public var kiwix: [KiwixEntry]
}

/// Почему каталог не принят (SPEC §5 «проверка смысла»).
public enum CatalogError: Error, Sendable, Equatable {
    case malformed(String)
    case unsupportedSchema(found: Int)
    case duplicateID(String)
    case nonPositiveSize(id: String)
    case linkNotAllowed(String)
    case disallowedLicense(id: String)
    case tooManyEntries(Int)
}

/// Откуда взят каталог, который сейчас в работе.
public enum CatalogSource: Sendable, Equatable { case remote, lastGood, builtIn }

public protocol CatalogLoading: Sendable {
    /// Сеть → проверка → сохранение как последней исправной; сбой на любом шаге → lastGood → builtIn. Не бросает.
    func load() async -> (Catalog, CatalogSource)
    /// Без сети: last-good → встроенный. Не бросает.
    func cached() -> (Catalog, CatalogSource)
}
