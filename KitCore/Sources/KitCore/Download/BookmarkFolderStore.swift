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
    static let bookmarkKey = "folderBookmark", uuidKey = "folderVolumeUUID"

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
        defaults.set(data, forKey: Self.bookmarkKey)
        defaults.set(uuid, forKey: Self.uuidKey)
    }

    public func open() throws(FolderAccessError) -> FolderAccess {
        guard let data = defaults.data(forKey: Self.bookmarkKey), let saved = defaults.string(forKey: Self.uuidKey) else { throw .noBookmark }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        else { throw .unresolvable }
        guard url.startAccessingSecurityScopedResource() else { throw .accessDenied }
        guard let now = Self.volumeUUID(url), now == saved else { stop(url); throw .differentVolume }
        if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Self.bookmarkKey)   // освежаем, пока доступ открыт
        }
        return BookmarkFolderAccess(url: url, volumeUUID: now, stop: stop)
    }

    private static func volumeUUID(_ url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }
}
