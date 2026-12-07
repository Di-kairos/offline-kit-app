import Foundation
import Testing
@testable import OfflineKit
import KitCore

private actor FakeDownloader: DownloadManaging {
    var enqueued: [TaskID] = []
    func enqueue(_ release: PinnedRelease, into folder: FolderAccess) throws(DownloadError) -> TaskID {
        enqueued.append(release.taskID); return release.taskID
    }
    func pause(_ id: TaskID) {}
    func resume(_ id: TaskID) {}
    func cancel(_ id: TaskID) {}
    nonisolated func phases() -> AsyncStream<(TaskID, DownloadPhase)> { AsyncStream { _ in } }
}

private struct FakeResolver: KiwixResolving {
    func releases(name: String) async throws(KiwixError) -> [OPDSEntry] {
        [OPDSEntry(name: name, flavour: "maxi", language: "rus", issued: .now,
                   meta4URL: URL(string: "https://download.kiwix.org/zim/\(name).zim.meta4")!, approxSizeBytes: 1000)]
    }
    func pin(_ entry: OPDSEntry, taskID: UUID) async throws(KiwixError) -> PinnedRelease {
        PinnedRelease(taskID: taskID, fileName: "\(entry.name)_2026-11.zim", sizeBytes: 1000,
                      sha256: String(repeating: "a", count: 64), mirrors: [URL(string: "https://download.kiwix.org/x.zim")!])
    }
}

private final class FakeAccess: FolderAccess, @unchecked Sendable {
    let url = URL(fileURLWithPath: "/tmp"), volumeUUID = "ext"
    func close() {}
}

private struct FakeFolders: FolderAccessStoring {
    var error: FolderAccessError?
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess {
        if let error { throw error }
        return FakeAccess()
    }
}

/// Медицинский архив из встроенного каталога приложения (сеть не трогаем).
private func medicineEntry() async throws -> KiwixEntry {
    let (catalog, _) = await AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) }).load()
    return try #require(catalog.kiwix.first { $0.category == .medicine })
}

private func tempQueueFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("queue-\(UUID().uuidString).json")
}

@MainActor @Test func queueSurvivesRelaunchAndResumesUnfinished() async throws {
    let medicine = try await medicineEntry()
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([medicine])
    #expect(first.items.count == 1)

    let d = FakeDownloader()
    let second = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await second.start()
    #expect(second.items == first.items)
    #expect(await d.enqueued == [first.items[0].id])   // та же задача → загрузчик продолжит свой .part
}

@MainActor @Test func otherDiskStopsResumeWithMessage() async throws {
    let medicine = try await medicineEntry()
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([medicine])

    let d = FakeDownloader()
    let second = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(error: .differentVolume), file: file)
    await second.start()
    #expect(await d.enqueued.isEmpty)
    #expect(second.problem != nil)
    #expect(second.items.count == 1)   // очередь не теряется
}

@MainActor @Test func userPauseSurvivesRelaunchAndResumeRequeues() async throws {
    let medicine = try await medicineEntry()
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([medicine])
    first.pause(first.items[0])

    let d = FakeDownloader()
    let second = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await second.start()
    #expect(await d.enqueued.isEmpty)
    #expect(second.phases[second.items[0].id] == .paused(.user))
    second.resume(second.items[0])
    try await Task.sleep(for: .milliseconds(100))
    #expect(await d.enqueued == [second.items[0].id])
}

@MainActor @Test func grownArchivesOverLimitAreNotQueued() async throws {
    let medicine = try await medicineEntry()
    let d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(), file: tempQueueFile())
    await q.start()
    await q.add([medicine], limit: 999)   // FakeResolver закрепляет 1000 байт
    #expect(q.items.isEmpty)
    #expect(q.problem != nil)
    #expect(await d.enqueued.isEmpty)
}

@MainActor @Test func unsavableQueueDoesNotStartTransfer() async throws {
    let medicine = try await medicineEntry()
    let d = FakeDownloader()
    let blocked = URL(fileURLWithPath: "/dev/null/queue.json")   // папку не создать
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(), file: blocked)
    await q.start()
    await q.add([medicine])
    #expect(q.items.isEmpty)
    #expect(q.problem != nil)
    #expect(await d.enqueued.isEmpty)
}

/// Диск, который можно «подключить» посреди теста.
private final class SwitchableFolders: FolderAccessStoring, @unchecked Sendable {
    var connected = false
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess {
        guard connected else { throw .unresolvable }
        return FakeAccess()
    }
}

@MainActor @Test func diskReturnedContinuesWhatStalledAtLaunch() async throws {
    let medicine = try await medicineEntry()
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([medicine])

    let folders = SwitchableFolders()
    let d = FakeDownloader()
    let second = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: folders, file: file)
    await second.start()
    #expect(await d.enqueued.isEmpty)
    #expect(second.problem != nil)

    folders.connected = true
    await second.diskReturned()
    #expect(await d.enqueued == [first.items[0].id])
    #expect(second.problem == nil)
}
