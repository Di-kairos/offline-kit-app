// Загрузчик по SPEC §6 и правилам 1–7 контракта `DownloadManaging`. Один файл за раз; состоянием владеет актор,
// байты через него не идут (их пишет `Transfer` в колбэке делегата).
import CryptoKit
import Foundation
import os

/// Точки подмены для тестов; по умолчанию — боевое поведение.
struct DownloaderHooks: Sendable {
    var writer: PartWriter = systemPartWriter
    var syncFD: @Sendable (Int32) -> Int32 = { fsync($0) }
    var maxFileSize: @Sendable (URL) -> Bytes? = Downloader.volumeMaxFileSize
    /// `rename` без замены; −1 + errno при отказе.
    var exclRename: @Sendable (String, String) -> Int32 = { renamex_np($0, $1, UInt32(RENAME_EXCL)) }
    /// Пишет `.part.json`; 0 — успех, иначе errno (ENOSPC → пауза «нет места»).
    var writeJSON: @Sendable (PinnedRelease, URL) -> Int32 = { r, url in
        do { try JSONEncoder().encode(r).write(to: url, options: .atomic); return 0 }
        catch {
            let e = error as NSError
            if e.domain == NSCocoaErrorDomain {
                switch e.code { case NSFileWriteOutOfSpaceError: return ENOSPC; case NSFileWriteNoPermissionError: return EACCES; default: break }
            }
            if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain { return Int32(u.code) }
            return EIO
        }
    }
    /// Вызывается после сверки суммы и до публикации (точка финализации).
    var beforePublish: (@Sendable (URL, URL) async -> Void)?
}

public actor Downloader: DownloadManaging {
    private enum State { case queued, running, paused, finished, conflict }

    private final class Job {
        let id: TaskID, folder: FolderAccess
        var release: PinnedRelease
        var state = State.queued, phase = DownloadPhase.queued
        /// Поколение запуска: пауза/отмена увеличивают, устаревшие колбэки и Task выходят молча.
        var token = 0
        var transfer: Transfer?, task: Task<Void, Never>?
        let stopVerify = OSAllocatedUnfairLock(initialState: false)
        var lastT = Date(), lastW: Int64 = 0
        /// Хост текущего зеркала после перенаправлений (из ответа); nil до первого ответа.
        var host: String?
        /// Номер попытки (Transfer): запоздалый колбэк прошлого зеркала не перезапишет хост текущего.
        var attempt = 0
        /// Конфликт имён / чужие файлы / не тот выпуск: ничего из файлов на диске не удаляем, даже при cancel.
        var keepFiles = false
        var cancelRequested = false, folderReleased = false
        init(_ r: PinnedRelease, _ f: FolderAccess) { id = r.taskID; release = r; folder = f }
    }

    private let hopPolicy: DownloadHopPolicy
    private let configuration: URLSessionConfiguration
    private let hooks: DownloaderHooks
    private var jobs: [TaskID: Job] = [:], order: [TaskID] = []
    private var folderRefs: [ObjectIdentifier: Int] = [:]
    /// Пока идёт задача (включая остановку после pause/cancel) — её id; следующая стартует после `runEnded`.
    private var current: TaskID?
    private var subscribers: [UUID: AsyncStream<(TaskID, DownloadPhase)>.Continuation] = [:]
    private var activity: NSObjectProtocol?

    /// Держит ли загрузчик assertion «не засыпать» (правило 7). Для тестов.
    var isHoldingActivity: Bool { activity != nil }
    /// Поколение запуска и номер попытки задачи. Для тестов.
    func generation(_ id: TaskID) -> (token: Int, attempt: Int)? { jobs[id].map { ($0.token, $0.attempt) } }

    public init(hopPolicy: @escaping DownloadHopPolicy = NetworkPolicy.isAllowedDownloadHop) {
        self.init(hopPolicy: hopPolicy, configuration: .ephemeral, hooks: DownloaderHooks())
    }

    init(hopPolicy: @escaping DownloadHopPolicy, configuration: URLSessionConfiguration, hooks: DownloaderHooks) {
        self.hopPolicy = hopPolicy; self.configuration = configuration; self.hooks = hooks
    }

    static let volumeMaxFileSize: @Sendable (URL) -> Bytes? = {
        (try? $0.resourceValues(forKeys: [.volumeMaximumFileSizeKey]))?.volumeMaximumFileSize.map(Int64.init)
    }

    // MARK: DownloadManaging

    public func enqueue(_ release: PinnedRelease, into folder: FolderAccess) throws(DownloadError) -> TaskID {
        try Self.validate(release)
        if let max = hooks.maxFileSize(folder.url), release.sizeBytes > max {
            throw .fileTooLargeForVolume(size: release.sizeBytes, max: max)
        }
        let old = jobs[release.taskID]
        if let old {
            if old.cancelRequested { throw .invalidRelease("task is still being cancelled") }
            if old.state != .finished { return release.taskID }
            jobs[old.id] = nil; order.removeAll { $0 == old.id }   // завершённую задачу с тем же id можно поставить заново
        }
        let job = Job(release, folder)
        // Счёт продолжается с прошлой задачи с тем же id: её запоздалые колбэки находят новую задачу по id
        // и не должны пройти сверку token/attempt.
        if let old { job.token = old.token; job.attempt = old.attempt }
        jobs[job.id] = job; order.append(job.id)
        folderRefs[ObjectIdentifier(folder), default: 0] += 1
        emit(job, .queued)
        pump()
        return job.id
    }

    public func pause(_ id: TaskID) {
        guard let job = jobs[id], !job.cancelRequested, job.state == .queued || job.state == .running else { return }
        halt(job)
        park(job, .user)
    }

    public func resume(_ id: TaskID) {
        guard let job = jobs[id], !job.cancelRequested, job.state == .paused || job.state == .conflict else { return }
        job.state = .queued   // keepFiles снимается только после повторной проверки владения (в run)
        emit(job, .queued)
        pump()
    }

    public func cancel(_ id: TaskID) {
        guard let job = jobs[id], !job.cancelRequested else { return }
        job.cancelRequested = true
        halt(job)
        if current == id { return }   // уборка — в runEnded, когда делегат отпустит .part
        cleanup(job)
    }

    public func phases() -> AsyncStream<(TaskID, DownloadPhase)> {
        let (stream, c) = AsyncStream.makeStream(of: (TaskID, DownloadPhase).self)
        let key = UUID()
        subscribers[key] = c
        c.onTermination = { [weak self] _ in Task { await self?.unsubscribe(key) } }
        return stream
    }

    // MARK: проверка выпуска

    /// До любой записи на диск: имя — один компонент `.zim`, есть зеркала, размер > 0, сумма — 64 hex.
    private static func validate(_ r: PinnedRelease) throws(DownloadError) {
        let n = r.fileName
        guard !n.isEmpty, n.utf8.count <= 200, !n.contains("/"), !n.contains("\0"), !n.hasPrefix("."), n.hasSuffix(".zim"),
              n != ".zim" else { throw .invalidRelease("fileName") }
        guard !r.mirrors.isEmpty else { throw .invalidRelease("mirrors") }
        guard r.sizeBytes > 0 else { throw .invalidRelease("sizeBytes") }
        guard r.sha256.utf8.count == 64, r.sha256.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw .invalidRelease("sha256") }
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
        let token = job.token
        job.task = Task { await self.run(job, token: token); self.runEnded(job) }
    }

    /// Делегат и фоновые чтения этой задачи завершены: можно убирать и стартовать следующую.
    private func runEnded(_ job: Job) {
        if current == job.id { current = nil }
        if job.cancelRequested { cleanup(job) }
        pump()
    }

    private func cleanup(_ job: Job) {
        if !job.keepFiles { Self.removeOwn(job.release, in: job.folder.url) }
        releaseFolder(job)
        jobs[job.id] = nil; order.removeAll { $0 == job.id }
    }

    /// Останавливает идущую работу задачи (сеть, проверку); состояние выставляет вызывающий.
    private func halt(_ job: Job) {
        job.token += 1
        job.transfer?.cancel(); job.transfer = nil
        job.stopVerify.withLock { $0 = true }
    }

    /// `close()` у общего `FolderAccess` — когда закончилась последняя задача с этим объектом.
    private func releaseFolder(_ job: Job) {
        guard !job.folderReleased else { return }
        job.folderReleased = true
        let k = ObjectIdentifier(job.folder), n = (folderRefs[k] ?? 1) - 1
        if n <= 0 { folderRefs[k] = nil; job.folder.close() } else { folderRefs[k] = n }
    }

    private func park(_ job: Job, _ reason: PauseReason) {
        if current == job.id { endActivity() }
        job.state = .paused
        emit(job, .paused(reason))
    }

    private func finish(_ job: Job, _ phase: DownloadPhase) {
        if current == job.id { endActivity() }
        job.state = .finished
        releaseFolder(job)
        emit(job, phase)
    }

    /// Остановка с сохранением всех файлов: доступ к папке остаётся, `resume` повторит проверку.
    private func finishKeep(_ job: Job, _ phase: DownloadPhase) {
        if current == job.id { endActivity() }
        job.state = .conflict; job.keepFiles = true
        emit(job, phase)
    }

    private func beginActivity() {
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Archive download")
        }
    }

    private func endActivity() {
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    private func onHost(_ id: TaskID, _ token: Int, _ attempt: Int, _ host: String) {
        guard let job = jobs[id], job.token == token, job.attempt == attempt, job.state == .running else { return }
        job.host = host
        if case .downloading(let w, let t, let bps, _) = job.phase { emit(job, .downloading(written: w, total: t, bytesPerSecond: bps, host: host)) }
    }

    private func onProgress(_ id: TaskID, _ token: Int, _ attempt: Int, _ written: Int64) {
        guard let job = jobs[id], job.token == token, job.attempt == attempt, job.state == .running, case .downloading = job.phase else { return }
        emit(job, downloading(job, written))
    }

    private func downloading(_ job: Job, _ written: Int64) -> DownloadPhase {
        let now = Date(), dt = now.timeIntervalSince(job.lastT)
        let bps = dt > 0 && written >= job.lastW ? Double(written - job.lastW) / dt : 0
        job.lastT = now; job.lastW = written
        return .downloading(written: written, total: job.release.sizeBytes, bytesPerSecond: bps, host: job.host)
    }

    private func onVerify(_ id: TaskID, _ token: Int, _ read: Int64) {
        guard let job = jobs[id], job.token == token, job.state == .running, case .verifying = job.phase else { return }
        emit(job, .verifying(read: read, total: job.release.sizeBytes))
    }

    // MARK: задача

    private func run(_ job: Job, token: Int) async {
        guard job.token == token, job.state == .running else { return }
        let r = job.release, dir = job.folder.url
        let part = dir.appendingPathComponent(r.fileName + ".part"), json = dir.appendingPathComponent(r.fileName + ".part.json")
        let final = dir.appendingPathComponent(r.fileName)
        func alive() -> Bool { job.token == token }

        // п. 6: файл с конечным именем уже есть — сумма совпала = готово, нет = спрашиваем (проверенный .part не трогаем)
        if FS.lstatInfo(final) != nil, !Self.isOwnPlaceholder(final, r.taskID) {   // свой плейсхолдер — остаток (см. publish)
            beginActivity()
            emit(job, .verifying(read: 0, total: r.sizeBytes))
            let h = (try? await hash(final, job, token)) ?? nil
            guard alive() else { return }
            if h?.hex == r.sha256 { Self.removeOwn(r, in: dir); return finish(job, .done(final)) }
            return finishKeep(job, .failed(.foreignFileExists(r.fileName)))
        }

        // п. 6: .part наш, только если рядом .part.json с тем же taskID и тем же выпуском. Чужое не трогаем.
        if FS.exists(json) {
            guard let d = FS.readRegular(json), let p = try? JSONDecoder().decode(PinnedRelease.self, from: d), p.taskID == r.taskID else {
                return finishKeep(job, .failed(.foreignFileExists(r.fileName + ".part.json")))
            }
            guard p.fileName == r.fileName, p.sizeBytes == r.sizeBytes, p.sha256 == r.sha256, p.mirrors == r.mirrors else {
                return finishKeep(job, .failed(.invalidRelease(".part.json describes another release")))
            }
            if job.release.lastModified == nil { job.release.lastModified = p.lastModified }
            job.keepFiles = false
        } else if FS.exists(part) {
            return finishKeep(job, .failed(.foreignFileExists(r.fileName + ".part")))
        } else {
            let e = hooks.writeJSON(r, json)
            guard e == 0 else { return park(job, e == ENOSPC || e == EDQUOT ? .noSpace : .diskMissing) }
            job.keepFiles = false
        }

        beginActivity()
        guard let n = try? FS.size(part) else { return park(job, .diskMissing) }
        emit(job, .downloading(written: n, total: r.sizeBytes, bytesPerSecond: 0))
        job.lastT = Date(); job.lastW = n
        if n > r.sizeBytes { do { try FS.truncate(part) } catch { return park(job, .diskMissing) } }
        if n == r.sizeBytes {
            // п. 5: полный свой .part — сразу локальная проверка, без сети
            if await verifyAndPublish(job, token, part, final, json) == .handled { return }
            do { try FS.truncate(part) } catch { return park(job, .diskMissing) }   // не совпал — наш файл, качаем с нуля
            emit(job, .downloading(written: 0, total: r.sizeBytes, bytesPerSecond: 0))
            job.lastT = Date(); job.lastW = 0
        }

        // п. 2, 4: зеркала по кругу. Попытка, после которой .part не вырос, — отказ зеркала.
        var i = 0, fails = 0, zeroRetried = false, lastError = ""
        let mirrors = r.mirrors
        while true {
            let rel = job.release, jsonURL = json, id = job.id, writeJSON = hooks.writeJSON, attempt = job.attempt + 1
            let t = Transfer(part: part, size: r.sizeBytes, ifRange: rel.lastModified, recordLastModified: rel.lastModified == nil,
                             hop: hopPolicy, writer: hooks.writer, syncFD: hooks.syncFD,
                             progress: { w in Task { await self.onProgress(id, token, attempt, w) } },
                             onLastModified: { lm in
                                 var p = rel; p.lastModified = lm
                                 return writeJSON(p, jsonURL)
                             },
                             onHost: { h in Task { await self.onHost(id, token, attempt, h) } })
            job.attempt += 1; job.host = nil; job.transfer = t
            if case .downloading(let w, let t, let bps, _?) = job.phase { emit(job, .downloading(written: w, total: t, bytesPerSecond: bps)) }   // старый хост больше не верен
            let res = await t.run(mirrors[i % mirrors.count], configuration: configuration)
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
                if res.end > res.start { fails = 0; continue }   // обрыв с ростом файла — тот же путь докачки
                fails += 1; i += 1; zeroRetried = false
                if fails >= mirrors.count { return finish(job, .failed(.allMirrorsFailed(lastError: lastError))) }
                continue
            }
            break
        }

        // п. 5: размер → SHA-256 → публикация
        guard let sz = try? FS.size(part) else { return park(job, .diskMissing) }
        guard sz == r.sizeBytes else { return finish(job, .failed(.releaseChanged)) }
        if await verifyAndPublish(job, token, part, final, json) == .mismatch {
            Self.removeOwn(r, in: dir)   // чужим .part не стал: taskID проверен выше
            finish(job, .failed(.checksumMismatch))
        }
    }

    private enum Verified { case handled, mismatch }

    /// Fsync → сумма по открытому fd → сверка личности файла по имени → публикация.
    /// Подмена `.part` между суммой и публикацией — конфликт: ничего не перехешируем, не удаляем и не обрезаем.
    private func verifyAndPublish(_ job: Job, _ token: Int, _ part: URL, _ final: URL, _ json: URL) async -> Verified {
        let r = job.release
        // данные должны лечь на диск до проверки (в т.ч. после resume); ошибка — пауза, к публикации не идём
        if let e = FS.fsyncFile(part, hooks.syncFD) {
            park(job, e == ENOSPC || e == EDQUOT ? .noSpace : .diskMissing); return .handled
        }
        emit(job, .verifying(read: 0, total: r.sizeBytes))
        let res: Result<Hashed?, Error>
        do { res = .success(try await hash(part, job, token)) } catch { res = .failure(error) }
        guard job.token == token else { return .handled }   // пауза/отмена за время хеширования: состояния не трогаем
        guard case .success(let hh) = res, let h = hh else { finish(job, .failed(.folderAccessLost)); return .handled }
        guard h.hex == r.sha256 else { return .mismatch }
        await hooks.beforePublish?(part, final)
        guard job.token == token else { return .handled }
        // тот ли файл лежит под именем .part, который хешировали (dev+ino, обычный файл, размер)
        guard let st = FS.lstatInfo(part), FS.isReg(st), st.st_dev == h.dev, st.st_ino == h.ino, Int64(st.st_size) == h.size else {
            Self.removeOwn(r, in: job.folder.url, keepPart: true)   // отказ от .part: при повторе он чужой и не трогается
            finishKeep(job, .failed(.cannotPublishSafely(".part was replaced after verification")))
            return .handled
        }
        await publish(job, token, part, final, json)
        return .handled
    }

    private func publish(_ job: Job, _ token: Int, _ part: URL, _ final: URL, _ json: URL) async {
        let rc = hooks.exclRename(part.path, final.path), e = errno
        if rc == 0 { FS.unlinkRegular(json); return finish(job, .done(final)) }
        switch e {
        case EEXIST: return await conflictOnFinal(job, token, final)
        case ENOTSUP, EINVAL:
            // Том без RENAME_EXCL (exFAT: ENOTSUP). O_EXCL-создание плейсхолдера с меткой этой задачи; уже есть файл —
            // наш, только если в нём ровно эта метка (остаток прошлой попытки), иначе чужой (даже пустой).
            // final после этого НЕ удаляем никогда, при любом отказе .part остаётся.
            // ponytail: окно гонки между созданием и rename неустранимо без атомарной замены на таком томе.
            let marker = Self.placeholderMarker(job.release.taskID)
            let fd = open(final.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
            if fd >= 0 {
                let ok = marker.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) } == marker.count
                close(fd)
                if !ok { return finishKeep(job, .failed(.cannotPublishSafely("placeholder write"))) }
            } else if errno == EEXIST {
                guard Self.isOwnPlaceholder(final, job.release.taskID) else { return await conflictOnFinal(job, token, final) }
            } else { return finishKeep(job, .failed(.cannotPublishSafely("placeholder errno \(errno)"))) }
            if Darwin.rename(part.path, final.path) == 0 { FS.unlinkRegular(json); return finish(job, .done(final)) }
            finishKeep(job, .failed(.cannotPublishSafely("rename errno \(errno)")))
        case ENOENT, ENXIO, EIO: park(job, .diskMissing)
        default: finishKeep(job, .failed(.cannotPublishSafely("rename errno \(e)")))
        }
    }

    /// Имя занято уже после проверки: совпала сумма — готово, нет — спрашиваем; проверенный .part сохраняется.
    private func conflictOnFinal(_ job: Job, _ token: Int, _ final: URL) async {
        let r = job.release
        let h = (try? await hash(final, job, token)) ?? nil
        guard job.token == token else { return }
        if h?.hex == r.sha256 { Self.removeOwn(r, in: job.folder.url); return finish(job, .done(final)) }
        finishKeep(job, .failed(.foreignFileExists(r.fileName)))
    }

    private func hash(_ url: URL, _ job: Job, _ token: Int) async throws -> Hashed? {
        let id = job.id, total = job.release.sizeBytes
        job.stopVerify.withLock { $0 = false }
        return try await Self.sha256Hex(of: url, cancelled: job.stopVerify) { read in
            Task { await self.onVerify(id, token, min(read, total)) }
        }
    }

    // MARK: файлы

    /// Удаляет `.part`/`.part.json` только если `.part.json` содержит этот taskID (правило 6); только обычные файлы.
    /// `keepPart` — удалить только `.part.json` (подменённый `.part` становится чужим).
    private static func removeOwn(_ r: PinnedRelease, in dir: URL, keepPart: Bool = false) {
        let json = dir.appendingPathComponent(r.fileName + ".part.json")
        guard let d = FS.readRegular(json), let p = try? JSONDecoder().decode(PinnedRelease.self, from: d),
              p.taskID == r.taskID, p.fileName == r.fileName, p.sizeBytes == r.sizeBytes, p.sha256 == r.sha256, p.mirrors == r.mirrors
        else { return }
        if !keepPart { FS.unlinkRegular(dir.appendingPathComponent(r.fileName + ".part")) }
        FS.unlinkRegular(json)
    }

    /// Содержимое плейсхолдера на томе без RENAME_EXCL: по нему отличаем свой остаток от чужого файла.
    static func placeholderMarker(_ id: TaskID) -> Data { Data("offlinekit-placeholder \(id.uuidString)\n".utf8) }

    /// Свой плейсхолдер — метка этой задачи или её начало (сбой посреди записи метки оставляет пустой/неполный файл).
    static func isOwnPlaceholder(_ url: URL, _ id: TaskID) -> Bool {
        let m = placeholderMarker(id)
        guard let st = FS.lstatInfo(url), FS.isReg(st), Int(st.st_size) <= m.count, let d = FS.readRegular(url) else { return false }
        return m.starts(with: d) && (d.count > 0 || FS.lstatInfo(url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".part.json")) != nil)
    }

    /// Убрать свои `.part`/`.part.json` задачи, которой нет в загрузчике (снята с паузы удалением после перезапуска).
    /// Владение проверяется по `.part.json`, как при отмене.
    public static func discard(_ r: PinnedRelease, in dir: URL) { removeOwn(r, in: dir) }

    /// Пересчитать SHA-256 готового файла («Перевір сам»). Шестнадцатеричная строка в нижнем регистре.
    /// Бросает, если файла нет, это не обычный файл, чтение не удалось или файл подменили во время чтения.
    public static func sha256(of url: URL) async throws -> String {
        let h = try await sha256Hex(of: url, cancelled: OSAllocatedUnfairLock(initialState: false)) { _ in }
        guard let h else { throw CancellationError() }
        // под этим именем всё ещё тот файл, что читали (подмена во время чтения — не «совпало»)
        // ponytail: правку того же inode без смены размера не ловим; нужна — сверять mtime/ctime.
        guard let st = FS.lstatInfo(url), FS.isReg(st), st.st_dev == h.dev, st.st_ino == h.ino, Int64(st.st_size) == h.size else {
            throw CocoaError(.fileReadUnknown)
        }
        return h.hex
    }

    struct Hashed: Sendable { var hex: String; var dev: dev_t; var ino: ino_t; var size: Int64 }

    /// SHA-256 порциями по 8 МБ по открытому дескриптору (без симлинков) на фоновой очереди. `nil` — прервано.
    static func sha256Hex(of url: URL, cancelled: OSAllocatedUnfairLock<Bool>,
                          report: @escaping @Sendable (Int64) -> Void) async throws -> Hashed? {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Hashed?, Error>) in
            DispatchQueue.global(qos: .utility).async {
                let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)   // FIFO не ждёт писателя — его отсечёт fstat
                guard fd >= 0 else { return c.resume(throwing: FS.Err(errno: errno)) }
                defer { close(fd) }
                var st = stat()
                guard fstat(fd, &st) == 0, FS.isReg(st) else { return c.resume(throwing: FS.Err(errno: EINVAL)) }
                let cap = 8 << 20, buf = UnsafeMutableRawPointer.allocate(byteCount: cap, alignment: 16)
                defer { buf.deallocate() }
                var hasher = SHA256(), read: Int64 = 0, last: UInt64 = 0
                while true {
                    if cancelled.withLock({ $0 }) { return c.resume(returning: nil) }
                    let n = Darwin.read(fd, buf, cap)
                    if n < 0 { if errno == EINTR { continue }; return c.resume(throwing: FS.Err(errno: errno)) }
                    if n == 0 { break }
                    hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buf, count: n)); read += Int64(n)
                    let now = DispatchTime.now().uptimeNanoseconds
                    if now - last >= 250_000_000 { last = now; report(read) }
                }
                guard fstat(fd, &st) == 0, Int64(st.st_size) == read else { return c.resume(throwing: FS.Err(errno: EINVAL)) }
                c.resume(returning: Hashed(hex: hasher.finalize().map { String(format: "%02x", $0) }.joined(),
                                           dev: st.st_dev, ino: st.st_ino, size: read))
            }
        }
    }
}

/// Файловые операции без следования по симлинкам; удаляем и обрезаем только обычные файлы.
enum FS {
    struct Err: Error { let errno: Int32 }

    static func isReg(_ st: stat) -> Bool { (st.st_mode & S_IFMT) == S_IFREG }

    static func lstatInfo(_ url: URL) -> stat? {
        var st = stat()
        return lstat(url.path, &st) == 0 ? st : nil
    }

    static func exists(_ url: URL) -> Bool { lstatInfo(url) != nil }

    /// Размер обычного файла; нет файла (ENOENT) → 0; прочие ошибки (диск, доступ, не файл) бросаются.
    static func size(_ url: URL) throws -> Int64 {
        var st = stat()
        if lstat(url.path, &st) != 0 {
            if errno == ENOENT { return 0 }
            throw Err(errno: errno)
        }
        guard isReg(st) else { throw Err(errno: EINVAL) }
        return Int64(st.st_size)
    }

    static func readRegular(_ url: URL) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, isReg(st), st.st_size < 1 << 20 else { return nil }
        return try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd() ?? Data()
    }

    /// fsync файла по имени; nil — успех, иначе errno.
    static func fsyncFile(_ url: URL, _ sync: @Sendable (Int32) -> Int32) -> Int32? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return errno }
        defer { close(fd) }
        return sync(fd) == 0 ? nil : errno
    }

    static func unlinkRegular(_ url: URL) {
        if let st = lstatInfo(url), isReg(st) { unlink(url.path) }
    }

    static func truncate(_ url: URL) throws {
        let fd = open(url.path, O_WRONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw Err(errno: errno) }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, isReg(st) else { throw Err(errno: EINVAL) }
        guard ftruncate(fd, 0) == 0 else { throw Err(errno: errno) }
    }
}
