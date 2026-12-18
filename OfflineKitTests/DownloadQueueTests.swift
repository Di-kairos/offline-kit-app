import Foundation
import Testing
@testable import OfflineKit
import KitCore

private actor FakeDownloader: DownloadManaging {
    var enqueued: [TaskID] = []
    var folders: [any FolderAccess] = []   // держим объекты: иначе адрес освобождённого переиспользуется
    func enqueue(_ release: PinnedRelease, into folder: FolderAccess) throws(DownloadError) -> TaskID {
        enqueued.append(release.taskID); folders.append(folder); return release.taskID
    }
    func pause(_ id: TaskID) {}
    func resume(_ id: TaskID) {}
    var cancelled: [TaskID] = []
    func cancel(_ id: TaskID) { cancelled.append(id) }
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

// MARK: «Перевір сам» — пересчёт суммы готового архива (контракт честности v1)

/// Папка-заглушка в произвольном каталоге (у `FakeAccess` — /tmp).
private final class DirAccess: FolderAccess, @unchecked Sendable {
    let url: URL, volumeUUID = "ext"
    init(_ url: URL) { self.url = url }
    func close() {}
}
private struct DirFolders: FolderAccessStoring {
    let dir: URL
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess { DirAccess(dir) }
}

/// Очередь с одним готовым архивом `data` в папке `dir`, сумма в выпуске — `sha`. Возвращает и файл очереди.
@MainActor private func finishedQueue(data: Data?, sha: String, folders: (any FolderAccessStoring)? = nil,
                                      fileIn other: URL? = nil, entryID: String = "e") async throws -> (DownloadQueue, QueueItem, URL, URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kit-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = (other ?? dir).appendingPathComponent("check.zim")
    if let data { try data.write(to: file) }
    let release = PinnedRelease(taskID: UUID(), fileName: file.lastPathComponent, sizeBytes: 3, sha256: sha,
                                mirrors: [URL(string: "https://download.kiwix.org/x.zim")!])
    let item = QueueItem(entryID: entryID, title: Localized(en: "Test", ru: "Тест", uk: "Тест"), release: release, finished: file)
    let qf = tempQueueFile()
    try JSONEncoder().encode([item]).write(to: qf)
    let q = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: folders ?? DirFolders(dir: dir), file: qf)
    await q.start()
    return (q, try #require(q.items.first), qf, dir)
}

@MainActor private func reloaded(_ qf: URL) async -> DownloadQueue {
    let q = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: qf)
    await q.start()
    return q
}

private let abcSHA = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"   // SHA-256("abc")

@MainActor @Test func recheckRecordsMatchWithDateAndSurvivesRelaunch() async throws {
    let (q, item, qf, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    #expect(item.checked == nil)   // старый файл очереди без поля читается
    await q.recheck(item)
    let c = try #require(q.items.first?.checked)
    #expect(c.outcome == .matched && abs(c.date.timeIntervalSinceNow) < 60 && q.rechecking.isEmpty)
    #expect(await reloaded(qf).items.first?.checked == c)
}

@MainActor @Test func mismatchIsRecordedAndMarksTheArchiveFailed() async throws {
    let (q, item, qf, _) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA)
    await q.recheck(item)
    #expect(q.items.first?.checked?.outcome == .mismatch)
    #expect(await reloaded(qf).items.first?.failedCheck == true)
}

@MainActor @Test func failedCheckIsClearedOnlyByANewMatch() async throws {
    let (q, item, qf, dir) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA)
    let file = dir.appendingPathComponent("check.zim")
    await q.recheck(item)                                   // не совпало
    await q.recheck(item, hash: { _ in throw CocoaError(.fileReadUnknown) })   // проверить не удалось
    #expect(q.items.first?.checked?.outcome == .unavailable(.unreadable))
    #expect(await reloaded(qf).items.first?.failedCheck == true)   // несовпадение не снято
    try Data("abc".utf8).write(to: file)
    await q.recheck(item)                                   // новый файл совпал
    #expect(q.items.first?.failedCheck == false)
}

@MainActor @Test func successThenFailureThenRelaunchDoesNotBringBackTheCheckmark() async throws {
    let (q, item, qf, dir) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    await q.recheck(item)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("check.zim"))
    await q.recheck(item)
    guard case .unavailable? = await reloaded(qf).items.first?.checked?.outcome else {
        Issue.record("последняя неудачная проверка должна пережить перезапуск"); return
    }
}

@MainActor @Test func failedRecheckIsNotShownOrCountedAsChecked() async throws {
    let (q, item, qf, dir) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    #expect(q.items.first?.checkedOK == true)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("check.zim"))
    await q.recheck(item)                                   // проверить не удалось
    let after = try #require(await reloaded(qf).items.first)
    #expect(after.lastCheckUnavailable && !after.checkedOK && !after.failedCheck)
}

@MainActor @Test func checkIsMarkedInterruptedOnDiskBeforeHashing() async throws {
    let (q, item, qf, _) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA)
    await q.recheck(item)
    await q.recheck(q.items[0]) { url in
        // итог ещё не записан: если он не сохранится, после перезапуска — «прервано», а не прежний результат
        let onDisk = try JSONDecoder().decode([QueueItem].self, from: Data(contentsOf: qf))
        #expect(onDisk.first?.checked?.outcome == .unavailable(.interrupted))
        return try await Downloader.sha256(of: url)
    }
    #expect(await reloaded(qf).items.first?.checked?.outcome == .mismatch)
}

@MainActor @Test func checkDoesNotRunWhenTheQueueCannotBeSaved() async throws {
    let (q, item, qf, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    try FileManager.default.removeItem(at: qf)
    try FileManager.default.createDirectory(at: qf, withIntermediateDirectories: true)   // запись файла очереди упадёт
    nonisolated(unsafe) var hashed = false
    await q.recheck(item) { _ in hashed = true; return abcSHA }
    // проверка не идёт, прежний успех не возвращается и в памяти
    #expect(!hashed && q.items.first?.checked?.outcome == .unavailable(.interrupted) && q.items.first?.checkedOK == false && q.problem != nil)
}

@MainActor @Test func couldNotCheckIsNeverSuccess() async throws {
    // диск не подключён
    let (q1, i1, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA, folders: FakeFolders(error: .differentVolume))
    await q1.recheck(i1)
    // архив вне выбранной сейчас папки (папку сменили)
    let elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("old-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    let (q2, i2, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA, fileIn: elsewhere)
    await q2.recheck(i2)
    // чтение упало (в т. ч. файл подменили во время чтения)
    let (q3, i3, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    await q3.recheck(i3, hash: { _ in throw CocoaError(.fileReadUnknown) })
    // файла нет
    let (q4, i4, _, _) = try await finishedQueue(data: nil, sha: abcSHA)
    await q4.recheck(i4)
    let got = [q1, q2, q3, q4].map { $0.items.first?.checked?.outcome }
    #expect(got == [.unavailable(.diskNotConnected), .unavailable(.outsideFolder), .unavailable(.unreadable), .unavailable(.fileMissing)])
}

@MainActor @Test func sameFolderPathOnAnotherDiskNeitherChecksNorClearsAMismatch() async throws {
    // архив скачан на том «old», не совпал; теперь под тем же путём смонтирован другой диск («ext») с правильным файлом
    let (q, item, qf, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    var onDisk = q.items
    onDisk[0].volumeUUID = "old"; onDisk[0].verified = false
    try JSONEncoder().encode(onDisk).write(to: qf)
    let dir = item.finished!.deletingLastPathComponent()
    let q2 = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: DirFolders(dir: dir), file: qf)
    await q2.start()
    nonisolated(unsafe) var hashed = false
    await q2.recheck(q2.items[0]) { _ in hashed = true; return abcSHA }
    #expect(!hashed && q2.items.first?.checked?.outcome == .unavailable(.diskNotConnected))
    #expect(await reloaded(qf).items.first?.failedCheck == true)
}

@MainActor @Test func queuedDownloadRemembersItsDiskAndOldEntriesGetItOnRecheck() async throws {
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: tempQueueFile())
    await first.start()
    await first.add([try await medicineEntry()])
    #expect(first.items.first?.volumeUUID == "ext")
    let (q, item, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    #expect(item.volumeUUID == nil)   // старый файл очереди без поля читается
    await q.recheck(item)
    #expect(q.items.first?.volumeUUID == "ext" && q.items.first?.checked?.outcome == .matched)
}

@MainActor @Test(.timeLimit(.minutes(1))) func aFIFOInPlaceOfTheArchiveIsUnreadableNotAHang() async throws {
    let (q, item, _, dir) = try await finishedQueue(data: nil, sha: abcSHA)
    let fifo = dir.appendingPathComponent("check.zim")
    #expect(mkfifo(fifo.path, 0o600) == 0)
    await q.recheck(item)                                   // проверка до хеша: open без писателя не висит
    #expect(q.items.first?.checked?.outcome == .unavailable(.unreadable))
    await #expect(throws: (any Error).self) { try await Downloader.sha256(of: fifo) }   // и сам хеш не висит
}

@MainActor @Test func eachReasonForACheckThatCouldNotRunIsNamed() async throws {
    // диск не выбран
    let (q1, i1, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA, folders: FakeFolders(error: .noBookmark))
    await q1.recheck(i1)
    // нет доступа к папке
    let (q2, i2, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA, folders: FakeFolders(error: .accessDenied))
    await q2.recheck(i2)
    // нет доступа к файлу
    let (q3, i3, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA)
    let file = try #require(i3.finished)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
    await q3.recheck(i3)
    let got = [q1, q2, q3].map { $0.items.first?.checked?.outcome }
    #expect(got == [.unavailable(.noDiskChosen), .unavailable(.noFolderAccess), .unavailable(.noFileAccess)])
}

@Test func aServerOffTheMirrorListIsFlagged() {
    let release = PinnedRelease(taskID: UUID(), fileName: "x.zim", sizeBytes: 1, sha256: abcSHA,
                                mirrors: [URL(string: "https://Mirror.example.org/x.zim")!])
    let item = QueueItem(entryID: "e", title: Localized(en: "T", ru: "Т", uk: "Т"), release: release)
    #expect(item.isListedMirror("mirror.example.org"))
    #expect(!item.isListedMirror("redirected.example.net"))
}

@MainActor @Test func oldEntryIsTiedToADiskOnlyWhenTheCheckReachedTheFile() async throws {
    // архив вне выбранной сейчас папки (выбран другой диск): к этому диску старую запись не привязываем
    let elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("old-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    let (q, item, _, _) = try await finishedQueue(data: Data("abc".utf8), sha: abcSHA, fileIn: elsewhere)
    await q.recheck(item)
    #expect(q.items.first?.checked?.outcome == .unavailable(.outsideFolder) && q.items.first?.volumeUUID == nil)
}

@Test func archiveOnAnotherDiskIsNotCountedOrOpened() {
    var item = QueueItem(entryID: "e", title: Localized(en: "T", ru: "Т", uk: "Т"),
                         release: PinnedRelease(taskID: UUID(), fileName: "x.zim", sizeBytes: 1, sha256: abcSHA,
                                                mirrors: [URL(string: "https://download.kiwix.org/x.zim")!]))
    #expect(item.isOn(volume: "B"))   // старая запись: том неизвестен
    item.volumeUUID = "A"
    #expect(item.isOn(volume: "A") && !item.isOn(volume: "B") && !item.isOn(volume: nil))
}

/// Каждое open() — новый объект доступа.
private struct FreshFolders: FolderAccessStoring {
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess { FakeAccess() }
}

@MainActor @Test func eachQueuedDownloadGetsItsOwnFolderAccess() async throws {
    let (catalog, _) = await AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) }).load()
    let d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FreshFolders(), file: tempQueueFile())
    await q.start()
    await q.add(Array(catalog.kiwix.filter { $0.flavour.rawValue == "maxi" }.prefix(2)))   // FakeResolver отдаёт только maxi
    let used = await d.folders
    #expect(used.count == 2 && used[0] !== used[1])   // быстро завершившаяся первая не закроет доступ второй
}

/// open() по счёту: `fail` — на каком вызове отказать, `hook` — что сделать при вызове (на MainActor очереди).
private final class ScriptedFolders: FolderAccessStoring, @unchecked Sendable {
    var calls = 0, fail: (Int, FolderAccessError)?, hook: ((Int) -> Void)?
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess {
        calls += 1
        hook?(calls)
        if let (n, e) = fail, n == calls { throw e }
        return FakeAccess()
    }
}

@MainActor private func twoMaxi() async -> [KiwixEntry] {
    let (catalog, _) = await AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) }).load()
    return Array(catalog.kiwix.filter { $0.flavour.rawValue == "maxi" }.prefix(2))   // FakeResolver отдаёт только maxi
}

@MainActor @Test func accessLostMidBatchLeavesTheRestResumable() async throws {
    let folders = ScriptedFolders()
    folders.fail = (3, .accessDenied)   // 1 — проверка в add, 2 — первая задача, 3 — вторая
    let d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: folders, file: tempQueueFile())
    await q.start()
    await q.add(await twoMaxi())
    #expect(await d.enqueued.count == 1 && q.problem != nil)
    #expect(q.phases[q.items[1].id] == .failed(.folderAccessLost))
}

@MainActor @Test func anEntryRemovedWhileTheBatchIsQueuedIsNotDownloaded() async throws {
    let folders = ScriptedFolders(), d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: folders, file: tempQueueFile())
    await q.start()
    folders.hook = { n in
        guard n == 2 else { return }   // первая задача: пока она ставится, пользователь убирает обе записи
        MainActor.assumeIsolated { for i in q.items { q.remove(i) } }
    }
    await q.add(await twoMaxi())
    let enqueued = await d.enqueued, cancelled = await d.cancelled
    #expect(enqueued.count == 1 && cancelled.contains(enqueued[0]) && q.items.isEmpty)
}

@MainActor @Test func reopeningTheWindowDoesNotRestartTheQueue() async throws {
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([try await medicineEntry()])
    let d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await q.start()
    await q.start()   // окно открыли ещё раз
    #expect(await d.enqueued.count == 1)
}

@MainActor @Test func checkYourselfListsEveryHostTheAppContacts() {
    let shown = Set(CheckYourselfView.connections.flatMap(\.hosts))
    #expect(NetworkPolicy.metadataHosts.isSubset(of: shown))
    #expect(NetworkPolicy.userLinkHosts.isSubset(of: Set(CheckYourselfView.linkHosts)))
    // фиксированные ссылки приложения, включая «Ключі» (github.com)
    let fixed = [Links.lmStudio, Links.organicMaps, Links.kiwixIOS, Links.paranoidVault, Links.paranoidDrill, Links.rubisDownload]
    #expect(Set(fixed.compactMap(\.host)).isSubset(of: Set(CheckYourselfView.linkHosts)))
}

/// Папка, к которой macOS не даёт доступа, пока её не выбрали заново.
private final class DeniedFolders: FolderAccessStoring, @unchecked Sendable {
    let saved = URL(fileURLWithPath: "/Volumes/Kit/Ark")
    var granted = false, saves = 0
    func save(_ url: URL) throws(FolderAccessError) { saves += 1; granted = true }
    func open() throws(FolderAccessError) -> FolderAccess {
        guard granted else { throw .accessDenied }
        return FakeAccess()
    }
    func savedURL() -> URL? { saved }
}

@MainActor @Test func choosingTheSameFolderAgainRestoresAccessAndResumes() async throws {
    let medicine = try await medicineEntry()
    let file = tempQueueFile()
    let first = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: FakeFolders(), file: file)
    await first.start()
    await first.add([medicine])

    let folders = DeniedFolders(), d = FakeDownloader()
    let q = DownloadQueue(downloader: d, resolver: FakeResolver(), folders: folders, file: file)
    await q.start()
    #expect(await d.enqueued.isEmpty)
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: folders, downloads: q, defaults: freshDefaults())

    await m.choose(folder: URL(fileURLWithPath: "/Volumes/Other/Ark"))   // другая папка — нельзя, .part в старой
    #expect(folders.saves == 0)
    #expect(m.diskProblem != nil)

    await m.choose(folder: folders.saved)
    #expect(folders.saves == 1)
    #expect(m.diskProblem == nil)
    #expect(await d.enqueued == [first.items[0].id])
}

@MainActor @Test func downloadAgainTrashesOnlyTheDamagedFileAndQueuesTheSameArchive() async throws {
    let medicine = try await medicineEntry()
    let (q, item, _, dir) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA, entryID: medicine.id)
    let neighbour = dir.appendingPathComponent("other.zim")
    try Data("x".utf8).write(to: neighbour)
    await q.redownload(item, entry: medicine)
    #expect(q.items.first?.id == item.id)                  // несовпадения не было — ничего не делаем
    await q.recheck(item)                                  // не совпало
    let other = try #require(await AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
        .load().0.kiwix.first { $0.id != medicine.id })
    await q.redownload(item, entry: other)                 // чужой архив по этой записи не ставим
    #expect(q.items.first?.id == item.id)
    await q.redownload(item, entry: medicine)
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("check.zim").path))
    #expect(FileManager.default.fileExists(atPath: neighbour.path))
    #expect(q.items.map(\.entryID) == [medicine.id] && q.items.first?.finished == nil && q.items.first?.id != item.id)
}

@MainActor @Test func downloadAgainLeavesADirectoryOrAFileOutsideTheKitFolder() async throws {
    let medicine = try await medicineEntry()
    // каталог на месте файла: рекурсивно не удаляем
    let (q, item, _, dir) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA, entryID: medicine.id)
    await q.recheck(item)
    let file = dir.appendingPathComponent("check.zim")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    try Data("keep".utf8).write(to: file.appendingPathComponent("inside"))
    await q.redownload(item, entry: medicine)
    #expect(FileManager.default.fileExists(atPath: file.appendingPathComponent("inside").path))
    #expect(q.items.first?.id == item.id && q.problem != nil)
    // несовпадение в прежней папке, а выбрана другая на том же диске: файл прежней папки не трогаем
    let (q1, item1, qf, dir1) = try await finishedQueue(data: Data("abd".utf8), sha: abcSHA, entryID: medicine.id)
    await q1.recheck(item1)
    #expect(q1.items.first?.failedCheck == true && q1.items.first?.volumeUUID == "ext")
    let other = FileManager.default.temporaryDirectory.appendingPathComponent("else-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let q2 = DownloadQueue(downloader: FakeDownloader(), resolver: FakeResolver(), folders: DirFolders(dir: other), file: qf)
    await q2.start()
    await q2.redownload(try #require(q2.items.first), entry: medicine)
    #expect(FileManager.default.fileExists(atPath: dir1.appendingPathComponent("check.zim").path))
    #expect(q2.items.first?.id == item1.id && q2.problem != nil)
}
