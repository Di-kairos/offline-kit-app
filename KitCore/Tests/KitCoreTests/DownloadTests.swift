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

private func downloader(_ tweak: (inout DownloaderHooks) -> Void = { _ in }) -> Downloader {
    var h = DownloaderHooks()
    h.maxFileSize = { _ in nil }
    tweak(&h)
    return Downloader(hopPolicy: loopbackOnly, configuration: .ephemeral, hooks: h)
}

private final class Box<T: Sendable>: @unchecked Sendable {
    private let l = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { l.withLock { v } } set { l.withLock { v = newValue } } }
    /// Возвращает прежнее значение и меняет на новое.
    func swap(_ n: T) -> T { l.withLock { let o = v; v = n; return o } }
}

private func bytes(_ u: URL) -> Data? { try? Data(contentsOf: u) }
private func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

@Suite(.serialized) struct DownloaderTests {

    @Test func reenqueuedTaskKeepsCountingSoLateCallbacksOfTheOldRunAreIgnored() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader()
        #expect(try await rig.run(d) == .done(rig.zim))
        let old = try #require(await d.generation(rig.release.taskID))
        _ = try await d.enqueue(rig.release, into: rig.folder)   // завершённую задачу с тем же id — заново
        let new = try #require(await d.generation(rig.release.taskID))
        #expect(new.token > old.token && new.attempt >= old.attempt)
        await d.cancel(rig.release.taskID)
    }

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

    @Test func downloadingPhaseNamesTheServingHost() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.02) }
        let d = downloader()
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        var host: String?
        for await (_, p) in s {
            if case .downloading(_, _, _, let h?) = p { host = h; break }
            if isTerminal(p) { break }
        }
        #expect(host == "127.0.0.1")
    }

    @Test func sha256OfFinishedFileMatchesAndMissingFileThrows() async throws {
        let rig = try await Rig.make(size: 20 << 20)   // больше порции 8 МБ — проверяем склейку порций
        defer { rig.server.stop() }
        #expect(try await rig.run(downloader()) == .done(rig.zim))
        #expect(try await Downloader.sha256(of: rig.zim) == rig.release.sha256)
        await #expect(throws: (any Error).self) { try await Downloader.sha256(of: rig.folder.file("absent.zim")) }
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

    @Test func fullOwnPartIsVerifiedLocallyWithoutNetwork() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.isEmpty)
    }

    @Test func fullOwnPartWithWrongContentIsTruncatedAndRedownloaded() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(Data(repeating: 9, count: rig.data.count))
        let end = try await rig.run(downloader())
        #expect(end == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.first?.rangeStart == 0)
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
        let d = downloader { $0.writer = { fd, buf, off in
            if off >= 100_000 { errno = ENOSPC; return -1 }
            return pwrite(fd, buf.baseAddress, buf.count, off_t(off))
        } }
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
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        let end = await terminal(s)
        #expect(end == .failed(.foreignFileExists(rig.release.fileName + ".part")))
        #expect(rig.server.requests.isEmpty)
        await d.cancel(id)
        try await Task.sleep(for: .milliseconds(200))
        #expect(bytes(rig.part) == mine)   // после отказа и после cancel — байты те же, файл на месте
        #expect(!exists(rig.json))
    }

    @Test func partJSONOfAnotherTaskIsLeftAlone() async throws {
        var rig = try await Rig.make()
        defer { rig.server.stop() }
        let old = rig.release
        rig.release.taskID = UUID()
        try Data("x".utf8).write(to: rig.part)
        let oldJSON = try JSONEncoder().encode(old)
        try oldJSON.write(to: rig.json)
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        let end = await terminal(s)
        #expect(end == .failed(.foreignFileExists(rig.release.fileName + ".part.json")))
        await d.cancel(id)
        try await Task.sleep(for: .milliseconds(200))
        #expect(bytes(rig.json) == oldJSON)
        #expect(bytes(rig.part) == Data("x".utf8))
    }

    @Test func lastModifiedIsPersistedBeforeBodyEnds() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.03) }   // ~2 с на 3 МБ
        let atFirstWrite = Box<String?>(nil), wrote = Box(false)
        let jsonURL = rig.json
        let d = downloader { $0.writer = { fd, buf, off in
            if !wrote.swap(true) {   // первый байт тела: .part.json уже должен содержать Last-Modified
                atFirstWrite.value = (try? Data(contentsOf: jsonURL)).flatMap { try? JSONDecoder().decode(PinnedRelease.self, from: $0) }?.lastModified
            }
            return pwrite(fd, buf.baseAddress, buf.count, off_t(off))
        } }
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
        #expect(atFirstWrite.value == TestHTTPServer.lastModified)
    }

    @Test func failedMetadataWriteMeansNoBodyBytes() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data.prefix(1000))   // свой .part.json без Last-Modified
        chmod(rig.folder.url.path, 0o555)   // атомарная запись .part.json в папку невозможна
        defer { chmod(rig.folder.url.path, 0o755) }
        let end = try await rig.run(downloader())
        guard case .failed(.allMirrorsFailed) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(bytes(rig.part) == rig.data.prefix(1000))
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

    @Test func hostIsTheServerAfterRedirect() async throws {
        let rig = try await Rig.make(mirrors: ["/redir"])
        defer { rig.server.stop() }
        let target = rig.server.url("/file", host: "localhost").absoluteString
        rig.server.setHandler { [s = rig.server] r in
            r.path == "/redir" ? TestPlan(status: 302, headers: ["Location": target]) : s.file(r, delay: 0.02)
        }
        let policy: DownloadHopPolicy = { $0?.scheme == "http" && ["127.0.0.1", "localhost"].contains($0?.host ?? "") }
        var h = DownloaderHooks(); h.maxFileSize = { _ in nil }
        let d = Downloader(hopPolicy: policy, configuration: .ephemeral, hooks: h)
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        var hosts: Set<String> = []
        for await (_, p) in s {
            if case .downloading(_, _, _, let h?) = p { hosts.insert(h) }
            if isTerminal(p) { break }
        }
        #expect(hosts == ["localhost"])   // хост перенаправления, а не исходного зеркала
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
        let d = downloader { $0.maxFileSize = { _ in 1000 } }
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
        for await (_, p) in s { if case .downloading(let w, _, _, _) = p, w > 0 { break } }
        await d.pause(id)
        #expect(await terminal(s) == .paused(.user))
        #expect(await !d.isHoldingActivity)
        let partSize = (try FileManager.default.attributesOfItem(atPath: rig.part.path)[.size] as? NSNumber)?.int64Value ?? 0
        #expect(partSize > 0 && partSize < Int64(rig.data.count))
        // укорачиваем .part до известного префикса: следующий Range обязан равняться его длине
        let keep = Int(partSize) / 2
        let fh = try FileHandle(forWritingTo: rig.part)
        try fh.truncate(atOffset: UInt64(keep)); try fh.close()
        rig.server.setHandler { [s = rig.server] r in s.file(r) }
        await d.resume(id)
        #expect(await terminal(s) == .done(rig.zim))
        #expect(try Data(contentsOf: rig.zim) == rig.data)
        #expect(rig.server.requests.last?.rangeStart == keep)
    }

    @Test func cancelRemovesOnlyOwnFiles() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        rig.server.setHandler { [s = rig.server] r in s.file(r, delay: 0.02) }
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        for await (_, p) in s { if case .downloading(let w, _, _, _) = p, w > 0 { break } }
        await d.cancel(id)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: rig.part.path) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!FileManager.default.fileExists(atPath: rig.part.path))
        #expect(!FileManager.default.fileExists(atPath: rig.json.path))
        #expect(rig.folder.closeCount == 1)
    }

    // MARK: ревью: безопасная публикация и строгий возобновляемый протокол

    @Test func zimAppearingAfterChecksumIsNotOverwrittenAndResumeFinishesLocally() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let other = Data("appeared".utf8), first = Box(true)
        let zim = rig.zim
        let d = downloader { $0.beforePublish = { _, _ in if first.swap(false) { try? other.write(to: zim) } } }
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        #expect(await terminal(s) == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(bytes(rig.zim) == other)
        #expect(bytes(rig.part) == rig.data)   // проверенный .part сохранён
        let requests = rig.server.requests.count
        try FileManager.default.removeItem(at: rig.zim)
        await d.resume(id)   // повторяет только локальную финализацию
        #expect(await terminal(s) == .done(rig.zim))
        #expect(bytes(rig.zim) == rig.data)
        #expect(rig.server.requests.count == requests)
    }

    @Test func cancelAfterNameConflictKeepsVerifiedPart() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let zim = rig.zim
        let d = downloader { $0.beforePublish = { _, _ in try? Data("x".utf8).write(to: zim) } }
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        #expect(await terminal(s) == .failed(.foreignFileExists(rig.release.fileName)))
        let partBefore = bytes(rig.part), jsonBefore = bytes(rig.json)
        await d.cancel(id)
        try await Task.sleep(for: .milliseconds(200))
        #expect(partBefore == rig.data && bytes(rig.part) == partBefore && bytes(rig.json) == jsonBefore)
        #expect(bytes(rig.zim) == Data("x".utf8))
    }

    @Test func partReplacedBetweenChecksumAndPublishIsNotPublished() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let first = Box(true), n = rig.data.count
        let d = downloader { $0.beforePublish = { part, _ in
            if first.swap(false) {   // другой inode с другим содержимым под тем же именем
                try? FileManager.default.removeItem(at: part)
                try? Data(repeating: 1, count: n).write(to: part)
            }
        } }
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        let end = await terminal(s)
        guard case .failed(.cannotPublishSafely) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(!exists(rig.zim))
        #expect(bytes(rig.part) == Data(repeating: 1, count: n))   // подставленный файл не удалён и не обрезан
        #expect(!exists(rig.json))   // от .part отказались: он больше не наш
        await d.resume(id)   // повтор не трогает подставленный файл
        #expect(await terminal(s) == .failed(.foreignFileExists(rig.release.fileName + ".part")))
        #expect(bytes(rig.part) == Data(repeating: 1, count: n))
    }

    @Test func publishWithoutExclRenameUsesPlaceholder() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        #expect(try await rig.run(d) == .done(rig.zim))
        #expect(bytes(rig.zim) == rig.data)
        #expect(!exists(rig.part))
    }

    @Test func placeholderPathNeverOverwritesForeignFile() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let zim = rig.zim, other = Data("late".utf8)
        let d = downloader {
            $0.exclRename = { _, _ in errno = ENOTSUP; return -1 }
            $0.beforePublish = { _, _ in try? other.write(to: zim) }
        }
        #expect(try await rig.run(d) == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(bytes(rig.zim) == other)
        #expect(bytes(rig.part) == rig.data)
    }

    @Test func invalidReleasesAreRefusedBeforeAnyWrite() async throws {
        let rig = try await Rig.make(size: 2000)
        defer { rig.server.stop() }
        var cases: [PinnedRelease] = []
        for name in ["../x.zim", "a/b.zim", ".hidden.zim", "x.txt", "", ".zim", ".."] {
            var r = rig.release; r.fileName = name; cases.append(r)
        }
        var r = rig.release; r.mirrors = []; cases.append(r)
        r = rig.release; r.sizeBytes = 0; cases.append(r)
        r = rig.release; r.sha256 = "ABC"; cases.append(r)
        r = rig.release; r.sha256 = String(repeating: "A", count: 64); cases.append(r)
        let d = downloader()
        for c in cases {
            do { _ = try await d.enqueue(c, into: rig.folder); Issue.record("accepted \(c.fileName)") }
            catch { if case .invalidRelease = error {} else { Issue.record("wrong error \(error)") } }
        }
        #expect((try FileManager.default.contentsOfDirectory(atPath: rig.folder.url.path)).isEmpty)
    }

    @Test func partJSONOfSameTaskButOtherReleaseIsInvalidAndUntouched() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        var other = rig.release; other.sha256 = String(repeating: "0", count: 64)
        let json = try JSONEncoder().encode(other)
        try json.write(to: rig.json); try Data("p".utf8).write(to: rig.part)
        let end = try await rig.run(downloader())
        guard case .failed(.invalidRelease) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(bytes(rig.json) == json && bytes(rig.part) == Data("p".utf8))
        #expect(rig.server.requests.isEmpty)
    }

    @Test func fsyncErrorPausesAndKeepsPart() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader { $0.syncFD = { _ in errno = EIO; return -1 } }
        #expect(try await rig.run(d) == .paused(.diskMissing))
        #expect(!exists(rig.zim))
        #expect(exists(rig.part))
    }

    @Test func zeroByteWriterDoesNotHang() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let d = downloader { $0.writer = { _, _, _ in 0 } }
        #expect(try await rig.run(d, timeout: .seconds(10)) == .paused(.diskMissing))
    }

    @Test func malformedContentRangeIsReleaseChanged() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        let n = rig.data.count
        rig.server.setHandler { [s = rig.server] r in s.file(r, contentRange: "bytes 0/\(n - 1)-\(n)") }   // числа верные, разделители нет
        #expect(try await rig.run(downloader()) == .failed(.releaseChanged))
        #expect(rig.server.requests.count == 1)
    }

    @Test func attemptWithoutGrowthCountsAsMirrorFailure() async throws {
        let rig = try await Rig.make(mirrors: ["/a"])
        defer { rig.server.stop() }
        try rig.seedPart(rig.data.prefix(500_000))
        // 200 + обрыв: .part обнулён и дорос только до 300 КБ (< 500 КБ до попытки) — отказ зеркала, не цикл
        rig.server.setHandler { [s = rig.server] r in s.file(r, ignoreRange: true, dropAfter: 300_000) }
        let end = try await rig.run(downloader(), timeout: .seconds(15))
        guard case .failed(.allMirrorsFailed) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(rig.server.requests.count == 1)
    }

    @Test func attemptWithoutGrowthMovesToNextMirror() async throws {
        let rig = try await Rig.make(mirrors: ["/a", "/b"])
        defer { rig.server.stop() }
        try rig.seedPart(rig.data.prefix(500_000))
        rig.server.setHandler { [s = rig.server] r in r.path == "/a" ? s.file(r, ignoreRange: true, dropAfter: 300_000) : s.file(r) }
        #expect(try await rig.run(downloader()) == .done(rig.zim))
        #expect(bytes(rig.zim) == rig.data)
        #expect(rig.server.requests.map(\.path) == ["/a", "/b"])
    }

    @Test func sharedFolderIsClosedByLastTask() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        var second = rig.release
        second.taskID = UUID(); second.fileName = "u_2026-11.zim"
        let d = downloader()
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        _ = try await d.enqueue(second, into: rig.folder)
        #expect(await terminal(s) == .done(rig.zim))
        #expect(rig.folder.closeCount == 0)   // вторая задача ещё держит папку
        #expect(await terminal(s) == .done(rig.folder.file("u_2026-11.zim")))
        #expect(rig.folder.closeCount == 1)
    }

    // MARK: повторное ревью

    @Test func ownPlaceholderLeftoverIsReused() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        try Downloader.placeholderMarker(rig.release.taskID).write(to: rig.zim)
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        #expect(try await rig.run(d) == .done(rig.zim))
        #expect(bytes(rig.zim) == rig.data)
        #expect(rig.server.requests.isEmpty)
    }

    @Test func emptyZimWithoutOwnTaskIsForeign() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try Data().write(to: rig.zim)   // .part.json этой задачи нет — файл чужой, хоть и пустой
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        #expect(try await rig.run(d) == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(bytes(rig.zim) == Data())
    }

    @Test func truncatedOwnMarkerBesideOwnPartIsReused() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        try Downloader.placeholderMarker(rig.release.taskID).prefix(5).write(to: rig.zim)   // сбой посреди записи метки
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        #expect(try await rig.run(d) == .done(rig.zim))
        #expect(bytes(rig.zim) == rig.data)
    }

    @Test func nonEmptyZimBesideVerifiedPartIsForeign() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        try Data("mine".utf8).write(to: rig.zim)
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        #expect(try await rig.run(d) == .failed(.foreignFileExists(rig.release.fileName)))
        #expect(bytes(rig.zim) == Data("mine".utf8))
        #expect(bytes(rig.part) == rig.data)
    }

    @Test func failedRenameLeavesFinalAndPartInPlace() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        let marker = Downloader.placeholderMarker(rig.release.taskID)
        try marker.write(to: rig.zim)
        chmod(rig.folder.url.path, 0o555)   // rename в папке невозможен
        defer { chmod(rig.folder.url.path, 0o755) }
        let d = downloader { $0.exclRename = { _, _ in errno = ENOTSUP; return -1 } }
        let end = try await rig.run(d)
        guard case .failed(.cannotPublishSafely) = end else { Issue.record("got \(String(describing: end))"); return }
        #expect(exists(rig.zim) && bytes(rig.zim) == marker)   // final не удаляем никогда
        #expect(bytes(rig.part) == rig.data)
    }

    @Test func conflictOfOtherReleaseSurvivesResumeAndCancel() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        var other = rig.release; other.mirrors = [rig.server.url("/elsewhere")]   // тот же taskID, другие зеркала
        let json = try JSONEncoder().encode(other)
        try json.write(to: rig.json); try Data("p".utf8).write(to: rig.part)
        let d = downloader()
        let s = await d.phases()
        let id = try await d.enqueue(rig.release, into: rig.folder)
        guard case .failed(.invalidRelease) = await terminal(s) else { Issue.record("not invalid"); return }
        await d.resume(id)
        guard case .failed(.invalidRelease) = await terminal(s) else { Issue.record("not invalid after resume"); return }
        await d.cancel(id)
        try await Task.sleep(for: .milliseconds(200))
        #expect(bytes(rig.json) == json && bytes(rig.part) == Data("p".utf8))
    }

    @Test func jsonWriteNoSpaceDuringTransferPauses() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data.prefix(1000))
        let d = downloader { $0.writeJSON = { _, _ in ENOSPC } }
        #expect(try await rig.run(d) == .paused(.noSpace))
        #expect(bytes(rig.part) == rig.data.prefix(1000))
    }

    @Test func fsyncFailureBeforeLocalVerificationPauses() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(rig.data)
        let d = downloader { $0.syncFD = { _ in errno = EIO; return -1 } }
        #expect(try await rig.run(d) == .paused(.diskMissing))
        #expect(!exists(rig.zim))
    }

    @Test func counterResetsAfterFailedLocalVerification() async throws {
        let rig = try await Rig.make()
        defer { rig.server.stop() }
        try rig.seedPart(Data(repeating: 9, count: rig.data.count))
        let d = downloader()
        let s = await d.phases()
        _ = try await d.enqueue(rig.release, into: rig.folder)
        var sawZero = false
        for await (_, p) in s {
            if case .downloading(let w, _, _, _) = p, w == 0 { sawZero = true }
            if isTerminal(p) { break }
        }
        #expect(sawZero)
    }
}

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
        let store = BookmarkFolderStore(defaults: defaults(), stop: { stops.bump(); $0.stopAccessingSecurityScopedResource() })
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
        d.set(BookmarkFolderStore.encode(bookmark: Data("garbage".utf8), volumeUUID: "some-uuid"), forKey: BookmarkFolderStore.recordKey)
        let store = BookmarkFolderStore(defaults: d, stop: { _ in })
        #expect(throws: FolderAccessError.unresolvable) { try store.open() }
    }

    @Test func otherVolumeUUIDIsRejectedAndAccessReleased() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let d = defaults()
        let stops = Counter()
        let store = BookmarkFolderStore(defaults: d, stop: { stops.bump(); $0.stopAccessingSecurityScopedResource() })
        try store.save(dir)
        // закладка и UUID — одна запись: подменяем UUID внутри неё
        var rec = try JSONDecoder().decode(BookmarkFolderStore.Record.self, from: d.data(forKey: BookmarkFolderStore.recordKey)!)
        rec.volumeUUID = "another-volume"
        d.set(try JSONEncoder().encode(rec), forKey: BookmarkFolderStore.recordKey)
        #expect(throws: FolderAccessError.differentVolume) { try store.open() }
        #expect(stops.value == 1)   // start без stop не оставляем
    }
}
