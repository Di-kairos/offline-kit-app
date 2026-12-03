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
    /// Попали ли в `.part` новые байты — тогда сбой не считается отказом зеркала (обрыв посреди докачки).
    var progressed: Bool
    var lastModified: String?
}

final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let part: URL, size: Int64, start: Int64, ifRange: String?
    private let hop: DownloadHopPolicy, writer: PartWriter
    private let progress: @Sendable (Int64) -> Void
    private let onLastModified: @Sendable (String) -> Void
    private struct Control { var task: URLSessionTask?; var cancelled = false }
    private let control = OSAllocatedUnfairLock(initialState: Control())

    // Состояние ниже трогает только последовательная delegateQueue.
    private var fd: Int32 = -1, written: Int64, received: Int64 = 0, hops = 0, lastReport: UInt64 = 0
    private var lastModified: String?, outcome: TransferOutcome?
    private var cont: CheckedContinuation<TransferResult, Never>?

    init(part: URL, size: Int64, start: Int64, ifRange: String?, hop: @escaping DownloadHopPolicy,
         writer: @escaping PartWriter, progress: @escaping @Sendable (Int64) -> Void,
         onLastModified: @escaping @Sendable (String) -> Void) {
        self.part = part; self.size = size; self.start = start; self.ifRange = ifRange
        self.hop = hop; self.writer = writer; self.progress = progress; self.onLastModified = onLastModified
        written = start
    }

    func cancel() {
        let t = control.withLock { $0.cancelled = true; return $0.task }
        t?.cancel()
    }

    func run(_ url: URL, configuration: URLSessionConfiguration) async -> TransferResult {
        guard hop(url) else { return TransferResult(outcome: .failed("hop not allowed: \(url.host ?? "?")"), progressed: false) }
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
            // «bytes N-(size-1)/size»: начало строго N, конец и итог строго закреплённые
            let cr = (h.value(forHTTPHeaderField: "Content-Range") ?? "").replacingOccurrences(of: "bytes ", with: "")
            let p = cr.split(whereSeparator: { $0 == "-" || $0 == "/" }).map { Int64($0) }
            guard p.count == 3, p[0] == start, p[1] == size - 1, p[2] == size else { return stop(.releaseChanged) }
            guard openPart(truncate: false) else { return completionHandler(.cancel) }
            // п. 4: Last-Modified — в .part.json сразу после заголовков, до тела
            if let lm = h.value(forHTTPHeaderField: "Last-Modified") { lastModified = lm; onLastModified(lm) }
        case 200:
            guard h.expectedContentLength == size else { return stop(.releaseChanged) }
            guard openPart(truncate: true) else { return completionHandler(.cancel) }
            written = 0
        case 416:
            if start == size { return stop(.verifyOnly) }
            truncate(part.path, 0)
            written = 0
            return stop(.restartFromZero)
        default:
            return stop(.failed("http \(h.statusCode)"))
        }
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
                off += n
            }
            return nil
        }
        if let err { outcome = Self.map(errno: err); dataTask.cancel(); return }
        written += Int64(data.count); received += Int64(data.count)
        let now = DispatchTime.now().uptimeNanoseconds
        if now - lastReport >= 250_000_000 { lastReport = now; progress(written) }   // не чаще 4/с
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if fd >= 0 { fsync(fd); close(fd); fd = -1 }
        let final: TransferOutcome
        if let o = outcome { final = o }
        else if control.withLock({ $0.cancelled }) { final = .cancelled }
        else if let e = error as? URLError {
            final = [.notConnectedToInternet, .dataNotAllowed].contains(e.code) ? .noNetwork : .failed(e.localizedDescription)
        } else if let error { final = .failed(error.localizedDescription) }
        else { final = written == size ? .done : .failed("ended at \(written) of \(size)") }
        cont?.resume(returning: TransferResult(outcome: final, progressed: received > 0, lastModified: lastModified))
        cont = nil
    }

    // MARK: файл

    private func openPart(truncate t: Bool) -> Bool {
        fd = open(part.path, O_WRONLY | O_CREAT, 0o644)
        if fd < 0 { outcome = Self.map(errno: errno); return false }
        if t, ftruncate(fd, 0) != 0 { outcome = Self.map(errno: errno); close(fd); fd = -1; return false }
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
