// Доступ к выбранной папке (SPEC §6 п. 8): app-scoped закладка + UUID тома в UserDefaults. Образец — spike.
import Foundation
import os

/// Держит открытый доступ к папке; `close()` вызывает stopAccessing ровно один раз.
public final class BookmarkFolderAccess: FolderAccess, @unchecked Sendable {
    public let url: URL
    public let volumeUUID: String
    private let stop: @Sendable (URL) -> Void
    private let closed = OSAllocatedUnfairLock(initialState: false)

    init(url: URL, volumeUUID: String, stop: @escaping @Sendable (URL) -> Void) {
        self.url = url; self.volumeUUID = volumeUUID; self.stop = stop
    }

    public func close() {
        if !closed.withLock({ let was = $0; $0 = true; return was }) { stop(url) }
    }

    deinit { close() }
}

/// UserDefaults потокобезопасен, поэтому `@unchecked Sendable`.
public struct BookmarkFolderStore: FolderAccessStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let stop: @Sendable (URL) -> Void
    /// Закладка и UUID тома — одной записью, чтобы не разъехались.
    static let recordKey = "folderAccessRecord"
    struct Record: Codable { var bookmark: Data; var volumeUUID: String }
    /// save и «сравнить и освежить» в open — под одной блокировкой: open идёт и из фона (пересчёт), и выбор
    /// другой папки между сравнением и записью не должен затираться старой закладкой.
    private static let lock = NSLock()

    static func encode(bookmark: Data, volumeUUID: String) -> Data {
        (try? JSONEncoder().encode(Record(bookmark: bookmark, volumeUUID: volumeUUID))) ?? Data()
    }

    /// `stop` подменяется только в тестах (подсчёт вызовов).
    public init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, stop: { $0.stopAccessingSecurityScopedResource() })
    }

    init(defaults: UserDefaults, stop: @escaping @Sendable (URL) -> Void) {
        self.defaults = defaults; self.stop = stop
    }

    public func save(_ url: URL) throws(FolderAccessError) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil),
              let uuid = Self.volumeUUID(url) else { throw .accessDenied }
        Self.lock.withLock { defaults.set(Self.encode(bookmark: data, volumeUUID: uuid), forKey: Self.recordKey) }
    }

    public func open() throws(FolderAccessError) -> FolderAccess {
        guard let raw = defaults.data(forKey: Self.recordKey), let rec = try? JSONDecoder().decode(Record.self, from: raw) else { throw .noBookmark }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: rec.bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        else { throw .unresolvable }
        guard url.startAccessingSecurityScopedResource() else { throw .accessDenied }
        guard let now = Self.volumeUUID(url), now == rec.volumeUUID else { stop(url); throw .differentVolume }
        // освежаем, пока доступ открыт, и только если запись всё ещё та, что прочитана (не затираем чужое save)
        if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            Self.lock.withLock {
                if defaults.data(forKey: Self.recordKey) == raw { defaults.set(Self.encode(bookmark: fresh, volumeUUID: now), forKey: Self.recordKey) }
            }
        }
        return BookmarkFolderAccess(url: url, volumeUUID: now, stop: stop)
    }

    public func savedURL() -> URL? {
        guard let raw = defaults.data(forKey: Self.recordKey), let rec = try? JSONDecoder().decode(Record.self, from: raw) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: rec.bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private static func volumeUUID(_ url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }
}
