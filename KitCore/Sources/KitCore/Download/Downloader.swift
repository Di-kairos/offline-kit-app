// Загрузчик по SPEC §6 и правилам 1–7 контракта `DownloadManaging`. Один файл за раз; состоянием владеет актор,
// байты через него не идут (их пишет `Transfer` в колбэке делегата).
import CryptoKit
import Foundation
import os

public actor Downloader: DownloadManaging {
    private enum State { case queued, running, paused, finished }

    private final class Job {
        let id: TaskID, folder: FolderAccess
        var release: PinnedRelease
        var state = State.queued, phase = DownloadPhase.queued
        /// Поколение запуска: пауза/отмена увеличивают, устаревшие колбэки и Task выходят молча.
        var token = 0
        var transfer: Transfer?, task: Task<Void, Never>?
        let stopVerify = OSAllocatedUnfairLock(initialState: false)
        var lastT = Date(), lastW: Int64 = 0
        init(_ r: PinnedRelease, _ f: FolderAccess) { id = r.taskID; release = r; folder = f }
    }

    private let hopPolicy: DownloadHopPolicy
    private let configuration: URLSessionConfiguration
    private let writer: PartWriter
    private let maxFileSize: @Sendable (URL) -> Bytes?
    private var jobs: [TaskID: Job] = [:], order: [TaskID] = []
    private var current: TaskID?
    private var subscribers: [UUID: AsyncStream<(TaskID, DownloadPhase)>.Continuation] = [:]
    private var activity: NSObjectProtocol?

    /// Держит ли загрузчик assertion «не засыпать» (правило 7). Для тестов.
    var isHoldingActivity: Bool { activity != nil }

    public init(hopPolicy: @escaping DownloadHopPolicy = NetworkPolicy.isAllowedDownloadHop) {
        self.init(hopPolicy: hopPolicy, configuration: .ephemeral, writer: systemPartWriter, maxFileSize: Downloader.volumeMaxFileSize)
    }

    init(hopPolicy: @escaping DownloadHopPolicy, configuration: URLSessionConfiguration, writer: @escaping PartWriter,
         maxFileSize: @escaping @Sendable (URL) -> Bytes?) {
        self.hopPolicy = hopPolicy; self.configuration = configuration; self.writer = writer; self.maxFileSize = maxFileSize
    }

    static let volumeMaxFileSize: @Sendable (URL) -> Bytes? = {
        (try? $0.resourceValues(forKeys: [.volumeMaximumFileSizeKey]))?.volumeMaximumFileSize.map(Int64.init)
    }

    // MARK: DownloadManaging

    public func enqueue(_ release: PinnedRelease, into folder: FolderAccess) throws(DownloadError) -> TaskID {
        if let max = maxFileSize(folder.url), release.sizeBytes > max {
            throw .fileTooLargeForVolume(size: release.sizeBytes, max: max)
        }
        if jobs[release.taskID] != nil { return release.taskID }
        let job = Job(release, folder)
        jobs[job.id] = job; order.append(job.id)
        emit(job, .queued)
        pump()
        return job.id
    }

    public func pause(_ id: TaskID) {
        guard let job = jobs[id], job.state == .queued || job.state == .running else { return }
        halt(job)
        park(job, .user)
    }

    public func resume(_ id: TaskID) {
        guard let job = jobs[id], job.state == .paused else { return }
        job.state = .queued
        emit(job, .queued)
        pump()
    }

    public func cancel(_ id: TaskID) {
        guard let job = jobs.removeValue(forKey: id) else { return }
        order.removeAll { $0 == id }
        halt(job)
        let wasCurrent = current == id
        if wasCurrent { current = nil }
        // файлы трогаем только после того, как старый Task отпустил .part
        let prev = job.task, release = job.release, dir = job.folder.url, folder = job.folder
        Task { await prev?.value; Self.removeOwn(release, in: dir); folder.close() }
        if wasCurrent { endActivity() }
        pump()
    }

    public func phases() -> AsyncStream<(TaskID, DownloadPhase)> {
        let (stream, c) = AsyncStream.makeStream(of: (TaskID, DownloadPhase).self)
        let key = UUID()
        subscribers[key] = c
        c.onTermination = { [weak self] _ in Task { await self?.unsubscribe(key) } }
        return stream
    }

    // MARK: очередь

    private func unsubscribe(_ k: UUID) { subscribers[k] = nil }

    private func emit(_ job: Job, _ phase: DownloadPhase) {
        job.phase = phase
        for c in subscribers.values { c.yield((job.id, phase)) }
    }

    private func pump() {
        guard current == nil, let job = order.compactMap({ jobs[$0] }).first(where: { $0.state == .queued }) else { return }
        current = job.id
        job.state = .running; job.token += 1
        let token = job.token, prev = job.task
        job.task = Task { await prev?.value; await self.run(job, token: token) }
    }

    /// Останавливает идущую работу задачи (сеть, проверку); состояние выставляет вызывающий.
    private func halt(_ job: Job) {
        job.token += 1
        job.transfer?.cancel(); job.transfer = nil
        job.stopVerify.withLock { $0 = true }
    }

    private func park(_ job: Job, _ reason: PauseReason) {
        let wasCurrent = current == job.id
        if wasCurrent { current = nil; endActivity() }
        job.state = .paused
        emit(job, .paused(reason))
        pump()
    }

    private func finish(_ job: Job, _ phase: DownloadPhase) {
        if current == job.id { current = nil }
        endActivity()
        job.state = .finished
        job.folder.close()
        emit(job, phase)
        pump()
    }

    private func beginActivity() {
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Archive download")
        }
    }

    private func endActivity() {
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    private func onProgress(_ id: TaskID, _ token: Int, _ written: Int64) {
        guard let job = jobs[id], job.token == token, job.state == .running, case .downloading = job.phase else { return }
        emit(job, downloading(job, written))
    }

    private func downloading(_ job: Job, _ written: Int64) -> DownloadPhase {
        let now = Date(), dt = now.timeIntervalSince(job.lastT)
        let bps = dt > 0 && written >= job.lastW ? Double(written - job.lastW) / dt : 0
        job.lastT = now; job.lastW = written
        return .downloading(written: written, total: job.release.sizeBytes, bytesPerSecond: bps)
    }

    private func onVerify(_ id: TaskID, _ token: Int, _ read: Int64) {
        guard let job = jobs[id], job.token == token, job.state == .running, case .verifying = job.phase else { return }
        emit(job, .verifying(read: read, total: job.release.sizeBytes))
    }

    // MARK: задача

    private func run(_ job: Job, token: Int) async {
        guard job.token == token, job.state == .running else { return }
        let r = job.release, dir = job.folder.url, fm = FileManager.default
        let part = dir.appendingPathComponent(r.fileName + ".part"), json = dir.appendingPathComponent(r.fileName + ".part.json")
        let final = dir.appendingPathComponent(r.fileName)
        func alive() -> Bool { job.token == token }

        // п. 6: файл с конечным именем уже есть — сумма совпала = готово, нет = спрашиваем
        if fm.fileExists(atPath: final.path) {
            beginActivity()
            emit(job, .verifying(read: 0, total: r.sizeBytes))
            let sum = await checksum(final, job, token)
            guard alive() else { return }
            if sum == r.sha256 { Self.removeOwn(r, in: dir); return finish(job, .done(final)) }
            return finish(job, .failed(.foreignFileExists(r.fileName)))
        }

        // п. 6: .part наш, только если рядом .part.json с тем же taskID. Чужое не трогаем и не перезаписываем.
        if let d = try? Data(contentsOf: json) {
            guard let p = try? JSONDecoder().decode(PinnedRelease.self, from: d), p.taskID == r.taskID else {
                return finish(job, .failed(.foreignFileExists(r.fileName + ".part.json")))
            }
            if job.release.lastModified == nil { job.release.lastModified = p.lastModified }
        } else if fm.fileExists(atPath: part.path) || fm.fileExists(atPath: json.path) {
            return finish(job, .failed(.foreignFileExists(r.fileName + ".part")))
        } else {
            guard (try? JSONEncoder().encode(r).write(to: json, options: .atomic)) != nil else { return park(job, .diskMissing) }
        }

        beginActivity()
        emit(job, .downloading(written: Self.size(part), total: r.sizeBytes, bytesPerSecond: 0))
        job.lastT = Date(); job.lastW = Self.size(part)

        // п. 2, 4: зеркала по кругу. Сбой с продвижением (обрыв посреди докачки) отказом зеркала не считается.
        var i = 0, fails = 0, zeroRetried = false, lastError = ""
        while true {
            if Self.size(part) > r.sizeBytes { truncate(part.path, 0) }
            let start = Self.size(part), id = job.id, mirror = job.release.mirrors[i % job.release.mirrors.count]
            let rel = job.release, jsonURL = json
            let t = Transfer(part: part, size: r.sizeBytes, start: start, ifRange: rel.lastModified, hop: hopPolicy, writer: writer,
                             progress: { w in Task { await self.onProgress(id, token, w) } },
                             onLastModified: { lm in
                                 var p = rel; p.lastModified = lm
                                 try? JSONEncoder().encode(p).write(to: jsonURL, options: .atomic)
                             })
            job.transfer = t
            let res = await t.run(mirror, configuration: configuration)
            guard alive() else { return }
            job.transfer = nil
            if let lm = res.lastModified, job.release.lastModified == nil { job.release.lastModified = lm }

            switch res.outcome {
            case .done, .verifyOnly: break
            case .releaseChanged: return finish(job, .failed(.releaseChanged))   // молча не перезакрепляем (п. 4)
            case .noSpace: return park(job, .noSpace)
            case .diskMissing: return park(job, .diskMissing)
            case .noNetwork: return park(job, .noNetwork)
            case .restartFromZero where !zeroRetried:
                zeroRetried = true; continue
            case .restartFromZero, .failed, .cancelled:
                if case .failed(let m) = res.outcome { lastError = m } else { lastError = "http 416 after restart" }
                if res.progressed { fails = 0; continue }
                fails += 1; i += 1; zeroRetried = false
                if fails >= r.mirrors.count { return finish(job, .failed(.allMirrorsFailed(lastError: lastError))) }
                continue
            }
            break
        }

        // п. 5: размер → SHA-256 → renamex_np(RENAME_EXCL)
        guard Self.size(part) == r.sizeBytes else { return finish(job, .failed(.releaseChanged)) }
        emit(job, .verifying(read: 0, total: r.sizeBytes))
        let sum = await checksum(part, job, token)
        guard alive() else { return }
        guard let sum else { return finish(job, .failed(.folderAccessLost)) }   // не смогли прочитать — ничего не удаляем
        guard sum == r.sha256 else {
            Self.removeOwn(r, in: dir)   // чужим .part не стал: taskID проверен выше
            return finish(job, .failed(.checksumMismatch))
        }
        if Self.rename(excl: part, final) == 0 {
            try? fm.removeItem(at: json)
            return finish(job, .done(final))
        }
        switch errno {
        case EEXIST:
            let other = await checksum(final, job, token)
            guard alive() else { return }
            if other == r.sha256 { Self.removeOwn(r, in: dir); return finish(job, .done(final)) }
            return finish(job, .failed(.foreignFileExists(r.fileName)))
        case ENOENT, ENXIO, EIO: return park(job, .diskMissing)
        default: return finish(job, .failed(.folderAccessLost))
        }
    }

    private func checksum(_ url: URL, _ job: Job, _ token: Int) async -> String? {
        let id = job.id, total = job.release.sizeBytes
        job.stopVerify.withLock { $0 = false }
        return try? await Self.sha256Hex(of: url, cancelled: job.stopVerify) { read in
            Task { await self.onVerify(id, token, min(read, total)) }
        }
    }

    // MARK: файлы

    private static func size(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Удаляет `.part`/`.part.json` только если `.part.json` содержит этот taskID (правило 6).
    private static func removeOwn(_ r: PinnedRelease, in dir: URL) {
        let json = dir.appendingPathComponent(r.fileName + ".part.json")
        guard let d = try? Data(contentsOf: json), let p = try? JSONDecoder().decode(PinnedRelease.self, from: d),
              p.taskID == r.taskID else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(r.fileName + ".part"))
        try? FileManager.default.removeItem(at: json)
    }

    /// Переименование без перезаписи. Возвращает код как `rename`; errno выставлен.
    /// ponytail: на томах без RENAME_EXCL (FAT/exFAT, ENOTSUP) — проверка «нет файла» + обычный rename, окно гонки;
    /// не проверено на реальном FAT.
    private static func rename(excl from: URL, _ to: URL) -> Int32 {
        let rc = renamex_np(from.path, to.path, UInt32(RENAME_EXCL))
        guard rc != 0, errno == ENOTSUP || errno == EINVAL else { return rc }
        if FileManager.default.fileExists(atPath: to.path) { errno = EEXIST; return -1 }
        return Darwin.rename(from.path, to.path)
    }

    /// SHA-256 порциями по 8 МБ на фоновой очереди. `nil` — прервано.
    static func sha256Hex(of url: URL, cancelled: OSAllocatedUnfairLock<Bool>,
                          report: @escaping @Sendable (Int64) -> Void) async throws -> String? {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<String?, Error>) in
            DispatchQueue.global(qos: .utility).async {
                do {
                    let h = try FileHandle(forReadingFrom: url)
                    defer { try? h.close() }
                    var hasher = SHA256(), read: Int64 = 0, last: UInt64 = 0
                    var more = true
                    while more {
                        if cancelled.withLock({ $0 }) { c.resume(returning: nil); return }
                        try autoreleasepool {   // 8 МБ-куски не копятся до конца блока
                            let chunk = try h.read(upToCount: 8 << 20) ?? Data()
                            more = !chunk.isEmpty
                            hasher.update(data: chunk); read += Int64(chunk.count)
                        }
                        let now = DispatchTime.now().uptimeNanoseconds
                        if now - last >= 250_000_000 { last = now; report(read) }
                    }
                    c.resume(returning: hasher.finalize().map { String(format: "%02x", $0) }.joined())
                } catch { c.resume(throwing: error) }
            }
        }
    }
}
