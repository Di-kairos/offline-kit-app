// Тесты загрузчика (SPEC §6) на локальном HTTP-сервере и закладок папки на временной папке.
import CryptoKit
import Foundation
import Testing
@testable import KitCore

/// Двойник доступа к папке: временная папка, счётчик close().
final class FolderStub: FolderAccess, @unchecked Sendable {
    let url: URL
    let volumeUUID = "test-volume"
    private let n = NSLock()
    private var closes = 0
    var closeCount: Int { n.withLock { closes } }
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("ok-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func close() { n.withLock { closes += 1 } }
    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private let loopbackOnly: DownloadHopPolicy = { $0?.scheme == "http" && $0?.host == "127.0.0.1" }

private func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

private struct Rig {
    let server: TestHTTPServer, folder: FolderStub, data: Data
    var release: PinnedRelease

    static func make(size: Int = 3 << 20, mirrors: [String] = ["/file"]) async throws -> Rig {
        let data = Data((0..<size).map { _ in UInt8.random(in: 0...255) })
        let server = try TestHTTPServer(data: data)
        try await server.start()
        let rel = PinnedRelease(taskID: UUID(), fileName: "t_2026-11.zim", sizeBytes: Int64(size), sha256: sha(data),
                                mirrors: mirrors.map { server.url($0) }, lastModified: nil)
        server.setHandler { [server] r in server.file(r) }
        return Rig(server: server, folder: try FolderStub(), data: data, release: rel)
    }

    var zim: URL { folder.file(release.fileName) }
    var part: URL { folder.file(release.fileName + ".part") }
    var json: URL { folder.file(release.fileName + ".part.json") }

    /// Кладёт «наш» .part: первые `n` байт данных (или мусор) + .part.json с taskID.
    func seedPart(_ bytes: Data) throws {
        try bytes.write(to: part)
        try JSONEncoder().encode(release).write(to: json)
    }

    func partJSON() -> PinnedRelease? { (try? Data(contentsOf: json)).flatMap { try? JSONDecoder().decode(PinnedRelease.self, from: $0) } }

    /// Запускает загрузку и ждёт первую конечную фазу (done / failed / paused).
    func run(_ d: Downloader, timeout: Duration = .seconds(30)) async throws -> DownloadPhase? {
        let s = await d.phases()
        _ = try await d.enqueue(release, into: folder)
        return await terminal(s, timeout: timeout)
    }
}

private func isTerminal(_ p: DownloadPhase) -> Bool {
    switch p { case .done, .failed, .paused: true; default: false }
}

private func terminal(_ s: AsyncStream<(TaskID, DownloadPhase)>, timeout: Duration = .seconds(30)) async -> DownloadPhase? {
    await withTaskGroup(of: DownloadPhase?.self) { g in
        g.addTask { for await (_, p) in s where isTerminal(p) { return p }; return nil }
        g.addTask { try? await Task.sleep(for: timeout); return nil }
        let r = await g.next() ?? nil
        g.cancelAll()
        return r
    }
}

private func downloader(_ writer: PartWriter? = nil, max: Bytes? = nil) -> Downloader {
    Downloader(hopPolicy: loopbackOnly, configuration: .ephemeral, writer: writer ?? systemPartWriter, maxFileSize: { _ in max })
}

@Suite(.serialized) struct DownloaderTests {

    @Test func cleanDownloadMatchesAndReleasesResources() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader()
        let end = try await rig.run(d)
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(!FileManager.default.fileExists(atPath: rig.part.path))
        #expect(!FileManager.default.fileExists(atPath: rig.json.path))
        #expect(await !d.isHoldingActivity)
        #expect(rig.folder.closeCount == 1)
    }

    @Test func resumesAfterDroppedConnection() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in r.index == 0 ? s.file(r, dropAfter: 1 << 20) : s.file(r) }
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        let reqs = rig.server.requests
        #expect(reqs.count >= 2)
        let n = reqs[1].rangeStart ?? 0
        #expect(n > 0 && n <= 1 << 20)   // точка продолжения = размер .part на диске
        #expect(reqs[1].ifRange == TestHTTPServer.lastModified)   // If-Range из первого 206
    }

    @Test func rangeAnsweredWith200RestartsFromZero() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, ignoreRange: true) }
        try rig.seedPart(Data(repeating: 7, count: 500_000))   // мусор: дописывать в него нельзя
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.first?.rangeStart == 500_000)
    }

    @Test func range416AtFullSizeGoesStraightToVerification() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.count == 1)
    }

    @Test func range416BelowSizeRetriesOnceFromZero() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(Data(repeating: 1, count: 1000))
        rig.server.setHandler { [s = rig.server] r in r.index == 0 ? TestPlan(status: 416) : s.file(r) }
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.map(\.rangeStart) == [1000, 0])
    }

    @Test func repeated416MovesToNextMirror() async throws {
        let rig = try await Rig.make(mirrors: ["/bad", "/file"])
        defer { rig.server.stop() }
        try rig.seedPart(Data(repeating: 1, count: 1000))
        rig.server.setHandler { [s = rig.server] r in r.path == "/bad" ? TestPlan(status: 416) : s.file(r) }
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.map(\.path) == ["/bad", "/bad", "/file"])   // одна попытка с нуля, потом следующее
    }

    @Test func changedContentRangeIsReleaseChanged() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, totalOverride: s.data.count + 1) }
        let end = try await rig.run(downloader())
        #expect(end == .failed(.releaseChanged))
        #expect(!FileManager.default.fileExists(atPath: rig.zim.path))
    }

    @Test func changedContentLengthOn200IsReleaseChanged() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { _ in TestPlan(status: 200, body: Data(repeating: 0, count: 100)) }
        let end = try await rig.run(downloader())
        #expect(end == .failed(.releaseChanged))
    }

    @Test func wrongChecksumIsRejectedAndZimNotCreated() async throws {
        var rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.release.sha256 = String(repeating: "0", count: 64)
        let end = try await rig.run(downloader())
        #expect(end == .failed(.checksumMismatch))
        #expect(!FileManager.default.fileExists(atPath: rig.zim.path))
        #expect(!FileManager.default.fileExists(atPath: rig.part.path))   // свой битый .part убран, повтор пойдёт с нуля
    }

    @Test func noSpaceOnWritePausesAndKeepsPart() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader({ fd, buf, off in
            if off >= 100_000 { errno = ENOSPC; return -1 }
            return pwrite(fd, buf.baseAddress, buf.count, off_t(off))
        })
        let end = try await rig.run(d)
        #expect(end == .paused(.noSpace))
        #expect(!FileManager.default.fileExists(atPath: rig.zim.path))
        #expect(FileManager.default.fileExists(atPath: rig.part.path))
        #expect(await !d.isHoldingActivity)
    }

    @Test func foreignZimWithSameSumCountsAsDone() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.data.write(to: rig.zim)
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(rig.server.requests.isEmpty)   // по сети не ходили
    }

    @Test func foreignZimWithOtherSumIsNotTouched() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let other = Data("not yours".utf8)
        try other.write(to: rig.zim)
        let end = try await rig.run(downloader())
        #expect(end == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(try Data(contentsOf: rig.zim) == other)
    }

    @Test func zimAppearingDuringDownloadIsNotOverwritten() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.02) }
        let d = downloader()
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        for await (_, p) in s { if case .downloading = p { break } }
        let other = Data("appeared".utf8)
        try other.write(to: rig.zim)
        let end = await terminal(s)
        #expect(end == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(try Data(contentsOf: rig.zim) == other)
        #expect(FileManager.default.fileExists(atPath: rig.part.path))   // проверенный .part остаётся
    }

    @Test func partWithoutJSONIsLeftAlone() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let mine = Data("someone else's".utf8)
        try mine.write(to: rig.part)
        let end = try await rig.run(downloader())
        #expect(end == .failed(.foreignFileExists(rig.release.fileName + ".part")))
        #expect(try Data(contentsOf: rig.part) == mine)
        #expect(!FileManager.default.fileExists(atPath: rig.json.path))
        #expect(rig.server.requests.isEmpty)
    }

    @Test func partJSONOfAnotherTaskIsLeftAlone() async throws {
        var rig = try await Rig.make()
        defer { rig.server.stop() }
        let old = rig.release
        rig.release.taskID = UUID()
        try Data("x".utf8).write(to: rig.part)
        try JSONEncoder().encode(old).write(to: rig.json)
        let end = try await rig.run(downloader())
        #expect(end == .failed(.foreignFileExists(rig.release.fileName + ".part.json")))
        #expect(partJSONTaskID(rig) == old.taskID)
    }

    @Test func lastModifiedIsPersistedBeforeBodyEnds() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.03) }   // ~2 с на 3 МБ
        let d = downloader()
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        var seen = false
        for _ in 0..<400 {
            if rig.partJSON()?.lastModified == TestHTTPServer.lastModified { seen = true; break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(seen)
        #expect(!FileManager.default.fileExists(atPath: rig.zim.path))
        #expect(await d.isHoldingActivity)   // правило 7: пока качаем — не засыпаем
        #expect(await terminal(s) == .done(rig.zim))
    }

    @Test func redirectToForbiddenHostSkipsMirror() async throws {
        let rig = try await Rig.make(mirrors: ["/redir", "/file"])
        defer { rig.server.stop() }
        let target = rig.server.url("/file", host: "localhost").absoluteString   // politika пускает только 127.0.0.1
        rig.server.setHandler { [s = rig.server] r in
            r.path == "/redir" ? TestPlan(status: 302, headers: ["Location": target]) : s.file(r)
        }
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(rig.server.requests.map(\.path) == ["/redir", "/file"])   // на запрещённый хост не ходили
        #expect(rig.server.requests.allSatisfy { !($0.host ?? "").hasPrefix("localhost") })
    }

    @Test func allowedRedirectIsFollowed() async throws {
        let rig = try await Rig.make(mirrors: ["/redir"])
        defer { rig.server.stop() }
        let target = rig.server.url("/file").absoluteString
        rig.server.setHandler { [s = rig.server] r in
            r.path == "/redir" ? TestPlan(status: 302, headers: ["Location": target]) : s.file(r)
        }
        #expect(try await rig.run(downloader()) == .done(rig.zim))
    }

    @Test func redirectLoopStopsAtLimit() async throws {
        let rig = try await Rig.make(mirrors: ["/loop"])
        defer { rig.server.stop() }
        let target = rig.server.url("/loop").absoluteString
        rig.server.setHandler { _ in TestPlan(status: 302, headers: ["Location": target]) }
        let end = try await rig.run(downloader())
        guard case .failed(.allMirrorsFailed) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(rig.server.requests.count == NetworkPolicy.maxRedirects + 1)
    }

    @Test func secondMirrorAfterFirstFails() async throws {
        let rig = try await Rig.make(mirrors: ["/down", "/file"])
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in r.path == "/down" ? TestPlan(status: 500) : s.file(r) }
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(rig.server.requests.map(\.path) == ["/down", "/file"])
    }

    @Test func allMirrorsFailing() async throws {
        let rig = try await Rig.make(mirrors: ["/a", "/b"])
        defer { rig.server.stop() }
        rig.server.setHandler { _ in TestPlan(status: 503) }
        let end = try await rig.run(downloader())
        #expect(end == .failed(.allMirrorsFailed(lastError: "http 503")))
        #expect(rig.server.requests.count == 2)
    }

    @Test func fileLargerThanVolumeLimitIsRefusedAtEnqueue() async throws {
        let rig = try await Rig.make(size: 5000)
        defer { rig.server.stop() }
        let d = downloader(max: 1000)
        await #expect(throws: DownloadError.fileTooLargeForVolume(size: 5000, max: 1000)) {
            try await d.enqueue(rig.release, into: rig.folder)
        }
    }

    @Test func pauseThenResumeContinuesFromDisk() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.02) }
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        for await (_, p) in s { if case .downloading(let w, _, _) = p, w > 0 { break } }
        await d.pause(id)
        #expect(await terminal(s) == .paused(.user))
        #expect(await !d.isHoldingActivity)
        let partSize = (try FileManager.default.attributesOfItem(atPath: rig.part.path)[.size] as? NSNumber)?.int64Value ?? 0
        #expect(partSize > 0 && partSize < Int64(rig.data.count))
        rig.server.setHandler { [s = rig.server] r in s.file(r) }
        await d.resume(id)
        #expect(await terminal(s) == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.last?.rangeStart ?? 0 >= Int(partSize))
    }

    @Test func cancelRemovesOnlyOwnFiles() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.02) }
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        for await (_, p) in s { if case .downloading(let w, _, _) = p, w > 0 { break } }
        await d.cancel(id)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: rig.part.path) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!FileManager.default.fileExists(atPath: rig.part.path))
        #expect(!FileManager.default.fileExists(atPath: rig.json.path))
        #expect(rig.folder.closeCount == 1)
    }
}

private func partJSONTaskID(_ r: Rig) -> UUID? { r.partJSON()?.taskID }

@Suite(.serialized) struct BookmarkStoreTests {
    private func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "ok-test-\(UUID().uuidString)")!
        return d
    }

    private final class Counter: @unchecked Sendable {
        private let n = NSLock(); private var v = 0
        func bump() { n.withLock { v += 1 } }
        var value: Int { n.withLock { v } }
    }

    private func tempDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ok-bm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func saveOpenAndCloseTwiceStopsOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let stops = Counter()
        let store = BookmarkFolderStore(defaults: defaults(), stop: { _ in stops.bump() })
        try store.save(dir)
        let access = try store.open()
        #expect(access.url.resolvingSymlinksInPath().path == dir.resolvingSymlinksInPath().path)
        #expect(!access.volumeUUID.isEmpty)
        access.close(); access.close()
        #expect(stops.value == 1)
    }

    @Test func openWithoutSaveThrowsNoBookmark() {
        let store = BookmarkFolderStore(defaults: defaults(), stop: { _ in })
        #expect(throws: FolderAccessError.noBookmark) { try store.open() }
    }

    @Test func garbageBookmarkIsUnresolvable() {
        let d = defaults()
        d.set(Data("garbage".utf8), forKey: BookmarkFolderStore.bookmarkKey)
        d.set("some-uuid", forKey: BookmarkFolderStore.uuidKey)
        let store = BookmarkFolderStore(defaults: d, stop: { _ in })
        #expect(throws: FolderAccessError.unresolvable) { try store.open() }
    }

    @Test func otherVolumeUUIDIsRejectedAndAccessReleased() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let d = defaults()
        let stops = Counter()
        let store = BookmarkFolderStore(defaults: d, stop: { _ in stops.bump() })
        try store.save(dir)
        d.set("another-volume", forKey: BookmarkFolderStore.uuidKey)
        #expect(throws: FolderAccessError.differentVolume) { try store.open() }
        #expect(stops.value == 1)   // start без stop не оставляем
    }
}
