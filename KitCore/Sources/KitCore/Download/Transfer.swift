// Один HTTP-запрос к одному зеркалу (SPEC §6 п. 2–4). Пишет в `.part` прямо из колбэка делегата на
// последовательной очереди — это и есть обратное давление; актору уходят только счётчики.
import Foundation
import os

/// Запись куска в `.part` по смещению. По умолчанию `pwrite`; тесты подменяют (ENOSPC).
typealias PartWriter = @Sendable (_ fd: Int32, _ buf: UnsafeRawBufferPointer, _ offset: Int64) -> Int

let systemPartWriter: PartWriter = { pwrite($0, $1.baseAddress, $1.count, off_t($2)) }

enum TransferOutcome: Sendable, Equatable {
    case done, verifyOnly, restartFromZero, releaseChanged, noSpace, diskMissing, noNetwork, cancelled
    case failed(String)
}

struct TransferResult: Sendable {
    var outcome: TransferOutcome
    /// Размер `.part` до попытки (fstat открытого дескриптора) и после. Не вырос — попытка считается отказом зеркала.
    var start: Int64, end: Int64
    var lastModified: String?
}

final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let part: URL, size: Int64, ifRange: String?, recordLastModified: Bool
    private let hop: DownloadHopPolicy, writer: PartWriter, syncFD: @Sendable (Int32) -> Int32
    private let progress: @Sendable (Int64) -> Void
    /// Пишет `Last-Modified` в `.part.json`; не 0 (errno) — тело не принимаем.
    private let onLastModified: @Sendable (String) -> Int32
    /// Конечный хост ответа (после перенаправлений) — для «Перевір сам»: видно, откуда реально идёт файл.
    private let onHost: @Sendable (String) -> Void
    private struct Control { var task: URLSessionTask?; var cancelled = false }
    private let control = OSAllocatedUnfairLock(initialState: Control())

    // Состояние ниже трогает только последовательная delegateQueue (и run до старта запроса).
    private var fd: Int32 = -1, start: Int64 = 0, written: Int64 = 0, hops = 0, lastReport: UInt64 = 0
    private var lastModified: String?, outcome: TransferOutcome?
    private var cont: CheckedContinuation<TransferResult, Never>?

    init(part: URL, size: Int64, ifRange: String?, recordLastModified: Bool, hop: @escaping DownloadHopPolicy,
         writer: @escaping PartWriter, syncFD: @escaping @Sendable (Int32) -> Int32,
         progress: @escaping @Sendable (Int64) -> Void, onLastModified: @escaping @Sendable (String) -> Int32,
         onHost: @escaping @Sendable (String) -> Void = { _ in }) {
        self.part = part; self.size = size; self.ifRange = ifRange; self.recordLastModified = recordLastModified
        self.hop = hop; self.writer = writer; self.syncFD = syncFD; self.progress = progress; self.onLastModified = onLastModified
        self.onHost = onHost
    }

    func cancel() {
        let t = control.withLock { $0.cancelled = true; return $0.task }
        t?.cancel()
    }

    func run(_ url: URL, configuration: URLSessionConfiguration) async -> TransferResult {
        guard hop(url) else { return TransferResult(outcome: .failed("hop not allowed: \(url.host ?? "?")"), start: 0, end: 0) }
        // Точка продолжения — fstat открытого дескриптора, а не счётчик (правило 1)
        guard openPart() else { return TransferResult(outcome: outcome ?? .failed("open part"), start: 0, end: 0) }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
        if let ifRange { req.setValue(ifRange, forHTTPHeaderField: "If-Range") }
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: configuration, delegate: self, delegateQueue: q)
        defer { s.finishTasksAndInvalidate() }
        return await withCheckedContinuation { c in
            cont = c
            let t = s.dataTask(with: req)
            let cancelled = control.withLock { $0.task = t; return $0.cancelled }
            t.resume()
            if cancelled { t.cancel() }
        }
    }

    // MARK: делегат

    /// Единственное место проверки перехода (п. 2): лимит переходов и политика.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                    newRequest: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        hops += 1
        if hops <= NetworkPolicy.maxRedirects, hop(newRequest.url) { completionHandler(newRequest); return }
        outcome = .failed("redirect not allowed: \(newRequest.url?.host ?? "?")")
        completionHandler(nil)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        func stop(_ o: TransferOutcome) { outcome = o; completionHandler(.cancel) }
        guard outcome == nil else { completionHandler(.cancel); return }
        guard let h = response as? HTTPURLResponse else { return stop(.failed("not http")) }
        switch h.statusCode {
        case 206:
            // строго «bytes N-(size-1)/size»: три десятичных числа, точные разделители
            let cr = h.value(forHTTPHeaderField: "Content-Range") ?? ""
            guard let m = cr.wholeMatch(of: /bytes ([0-9]+)-([0-9]+)\/([0-9]+)/), Int64(m.1) == start, Int64(m.2) == size - 1,
                  Int64(m.3) == size else { return stop(.releaseChanged) }
            // размер файла за время запроса не должен измениться, иначе писали бы не с того места
            var st = stat()
            guard fstat(fd, &st) == 0, Int64(st.st_size) == start else { return stop(.failed("part size changed")) }
            // п. 4: Last-Modified — один раз, из первого 206, в .part.json сразу после заголовков и до тела
            if recordLastModified, let lm = h.value(forHTTPHeaderField: "Last-Modified") {
                let e = onLastModified(lm)
                guard e == 0 else { return stop(Self.map(errno: e)) }   // ENOSPC → пауза, не отказ зеркала
                lastModified = lm
            }
        case 200:
            guard h.expectedContentLength == size else { return stop(.releaseChanged) }
            guard ftruncate(fd, 0) == 0 else { return stop(Self.map(errno: errno)) }
            written = 0
        case 416:
            if start == size { return stop(.verifyOnly) }
            guard ftruncate(fd, 0) == 0 else { return stop(Self.map(errno: errno)) }
            written = 0
            return stop(.restartFromZero)
        default:
            return stop(.failed("http \(h.statusCode)"))
        }
        if let host = h.url?.host { onHost(host) }   // только принятый 200/206: этот сервер и отдаёт тело
        completionHandler(.allow)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard fd >= 0, outcome == nil else { return }
        guard written + Int64(data.count) <= size else { outcome = .failed("body longer than pinned size"); dataTask.cancel(); return }
        let err: Int32? = data.withUnsafeBytes { raw in
            var off = 0
            while off < raw.count {
                let n = writer(fd, UnsafeRawBufferPointer(rebasing: raw[off...]), written + Int64(off))
                if n < 0 { let e = errno; if e == EINTR { continue }; return e }
                if n == 0 { return EIO }   // писатель стоит на месте — иначе вечный цикл на delegateQueue
                off += n
            }
            return nil
        }
        if let err { outcome = Self.map(errno: err); dataTask.cancel(); return }
        written += Int64(data.count)
        let now = DispatchTime.now().uptimeNanoseconds
        if now - lastReport >= 250_000_000 { lastReport = now; progress(written) }   // не чаще 4/с
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // ошибки fsync/close не глушим: данные могли не лечь на диск
        var end = written, syncErr: Int32?
        if fd >= 0 {
            var st = stat(); if fstat(fd, &st) == 0 { end = Int64(st.st_size) }
            if syncFD(fd) != 0 { syncErr = errno }
            if close(fd) != 0, syncErr == nil { syncErr = errno }
            fd = -1
        }
        var final: TransferOutcome
        if let o = outcome { final = o }
        else if control.withLock({ $0.cancelled }) { final = .cancelled }
        else if let e = error as? URLError {
            final = [.notConnectedToInternet, .dataNotAllowed].contains(e.code) ? .noNetwork : .failed(e.localizedDescription)
        } else if let error { final = .failed(error.localizedDescription) }
        else { final = written == size ? .done : .failed("ended at \(written) of \(size)") }
        if let e = syncErr {
            switch final {
            case .done, .verifyOnly, .failed: final = e == ENOSPC || e == EDQUOT ? .noSpace : .diskMissing
            default: break
            }
        }
        cont?.resume(returning: TransferResult(outcome: final, start: start, end: end, lastModified: lastModified))
        cont = nil
    }

    // MARK: файл

    /// Без симлинков, только обычный файл; новый `.part` создаётся с O_EXCL.
    private func openPart() -> Bool {
        var f = open(part.path, O_WRONLY | O_NOFOLLOW)
        if f < 0, errno == ENOENT { f = open(part.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644) }
        guard f >= 0 else { outcome = Self.map(errno: errno); return false }
        var st = stat()
        guard fstat(f, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            close(f); outcome = .failed(".part is not a regular file"); return false
        }
        fd = f; start = Int64(st.st_size); written = start
        return true
    }

    static func map(errno e: Int32) -> TransferOutcome {
        switch e {
        case ENOSPC, EDQUOT: .noSpace
        case ENOENT, ENXIO, ENODEV, EIO, ENOTCONN: .diskMissing
        default: .failed("write errno \(e)")
        }
    }
}
