// Контракт: OPDS и meta4 (SPEC §5, §6 п. 1; факты D-003).
import Foundation

/// Запись OPDS. Разбор: `<name>` берётся только как прямой ребёнок `<entry>` — в `<author>`/`<publisher>` тоже есть
/// `<name>` (факт D-003: иначе имя затирается на «openZIM»).
public struct OPDSEntry: Sendable, Equatable {
    public var name: String
    public var flavour: String
    public var language: String
    /// `dc:issued`.
    public var issued: Date
    /// Ссылка `rel=…/acquisition/open-access type=application/x-zim`; ведёт на `.zim.meta4`.
    public var meta4URL: URL
    /// `length` из OPDS — округлён вверх до КиБ (факт D-003), только для плана. Точный размер — из meta4.
    public var approxSizeBytes: Bytes

    public init(name: String, flavour: String, language: String, issued: Date, meta4URL: URL, approxSizeBytes: Bytes) {
        self.name = name; self.flavour = flavour; self.language = language; self.issued = issued
        self.meta4URL = meta4URL; self.approxSizeBytes = approxSizeBytes
    }
}

/// Выбор выпуска: ключ (`name`, `flavour`); внутри — самый свежий `issued`; равенство → больший `meta4URL`
/// (в имени файла дата выпуска). Запросы — по `name=` на запись своего отбора; если выдача больше страницы,
/// листаем `start=` до `totalResults` (факт D-003: `count=-1` тоже отдаёт всё, но на него не полагаемся).
public func latestRelease(_ entries: [OPDSEntry], name: String, flavour: String) -> OPDSEntry? {
    entries.filter { $0.name == name && $0.flavour == flavour }
        .max { ($0.issued, $0.meta4URL.absoluteString) < ($1.issued, $1.meta4URL.absoluteString) }
}

/// Закреплённый выпуск (SPEC §6 п. 1). Пишется в `<имя>.zim.part.json` и не меняется до конца задачи.
public struct PinnedRelease: Codable, Sendable, Equatable {
    /// Идентификатор задачи: `.part` наш, только если рядом `.part.json` с тем же `taskID`, что в очереди.
    public var taskID: UUID
    /// Имя файла с датой выпуска, напр. `wikipedia_en_100_full_2026-11.zim`.
    public var fileName: String
    /// Точный размер из meta4 `<size>`.
    public var sizeBytes: Bytes
    /// meta4 `<hash type="sha-256">`, нижний регистр. Нет суммы → задача не создаётся.
    public var sha256: String
    /// meta4 `<url>` по `priority`, только https.
    public var mirrors: [URL]
    /// `Last-Modified` первого ответа 206; идёт в `If-Range`. Пишется в `.part.json` СРАЗУ после заголовков ответа,
    /// до тела (факт D-003: иначе убитый процесс его теряет). У всех зеркал одинаков и равен meta4 `<mtime>`.
    public var lastModified: String?

    public init(taskID: UUID, fileName: String, sizeBytes: Bytes, sha256: String, mirrors: [URL], lastModified: String? = nil) {
        self.taskID = taskID; self.fileName = fileName; self.sizeBytes = sizeBytes; self.sha256 = sha256
        self.mirrors = mirrors; self.lastModified = lastModified
    }
}

public enum KiwixError: Error, Sendable, Equatable {
    case noNetwork
    case notFound(name: String, flavour: String)
    case meta4Invalid(String)
    /// В meta4 нет SHA-256 → загрузку не начинаем.
    case noChecksum
    case meta4HostNotAllowed(String)
}

public protocol KiwixResolving: Sendable {
    func releases(name: String) async throws(KiwixError) -> [OPDSEntry]
    func pin(_ entry: OPDSEntry, taskID: UUID) async throws(KiwixError) -> PinnedRelease
}
