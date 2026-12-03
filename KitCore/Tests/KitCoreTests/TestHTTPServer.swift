// Минимальный HTTP/1.1 сервер на Network.framework для тестов загрузчика: loopback, порт назначает система.
// Поведение каждого запроса решает `handler` — так в тесте виден весь сценарий (обрыв, 200 на Range, 416, редирект…).
import Foundation
import Network
import os

struct TestRequest: Sendable {
    var path: String
    var range: String?
    var ifRange: String?
    var host: String?
    /// Порядковый номер запроса на сервере с 0.
    var index: Int
    /// Начало из `Range: bytes=N-`.
    var rangeStart: Int? {
        guard let r = range, r.hasPrefix("bytes=") else { return nil }
        return Int(r.dropFirst(6).prefix { $0 != "-" })
    }
}

struct TestPlan: Sendable {
    var status = 200
    var headers: [String: String] = [:]
    /// Что реально отправить; `Content-Length` берётся из `declaredLength`, если задан, иначе из длины тела.
    var body = Data()
    var declaredLength: Int?
    /// Отправить `body` и оборвать соединение (в `declaredLength` обещано больше).
    var chunkDelay: TimeInterval = 0
}

final class TestHTTPServer: @unchecked Sendable {
    static let lastModified = "Sun, 01 Nov 2026 00:00:00 GMT"
    let data: Data
    private let listener: NWListener
    private let queue = DispatchQueue(label: "test.http")
    private let log = OSAllocatedUnfairLock(initialState: [TestRequest]())
    private let handler = OSAllocatedUnfairLock<@Sendable (TestRequest) -> TestPlan>(initialState: { _ in TestPlan(status: 404) })
    private(set) var port: UInt16 = 0

    var requests: [TestRequest] { log.withLock { $0 } }
    func setHandler(_ h: @escaping @Sendable (TestRequest) -> TestPlan) { handler.withLock { $0 = h } }
    func url(_ path: String = "/file", host: String = "127.0.0.1") -> URL { URL(string: "http://\(host):\(port)\(path)")! }

    init(data: Data) throws {
        self.data = data
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        listener = try NWListener(using: params, on: .any)
    }

    func start() async throws {
        listener.newConnectionHandler = { [self] c in serve(c) }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OSAllocatedUnfairLock(initialState: false)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: if !once.withLock({ let o = $0; $0 = true; return o }) { cont.resume() }
                case .failed(let e): if !once.withLock({ let o = $0; $0 = true; return o }) { cont.resume(throwing: e) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
        port = listener.port?.rawValue ?? 0
    }

    func stop() { listener.cancel() }

    // MARK: готовые ответы

    /// Файл с поддержкой Range (206). `dropAfter` — после стольких байт тела оборвать соединение.
    func file(_ r: TestRequest, ignoreRange: Bool = false, dropAfter: Int? = nil, delay: TimeInterval = 0,
              totalOverride: Int? = nil, contentRange: String? = nil) -> TestPlan {
        let n = data.count
        var h = ["Last-Modified": Self.lastModified, "Accept-Ranges": "bytes", "Content-Type": "application/octet-stream"]
        let start = ignoreRange ? nil : r.rangeStart
        var plan = TestPlan(headers: h, chunkDelay: delay)
        if let s = start {
            guard s < n else { return TestPlan(status: 416, headers: ["Content-Range": "bytes */\(n)"]) }
            h["Content-Range"] = contentRange ?? "bytes \(s)-\((totalOverride ?? n) - 1)/\(totalOverride ?? n)"
            plan.status = 206; plan.headers = h
            plan.declaredLength = n - s
            plan.body = data.subdata(in: s..<(dropAfter.map { min(n, s + $0) } ?? n))
        } else {
            plan.status = 200
            plan.declaredLength = n
            plan.body = data.subdata(in: 0..<(dropAfter.map { min(n, $0) } ?? n))
        }
        return plan
    }

    // MARK: соединение

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ acc: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16 << 10) { [self] chunk, _, _, err in
            var buf = acc; if let chunk { buf.append(chunk) }
            if err != nil { return c.cancel() }
            guard let end = buf.range(of: Data("\r\n\r\n".utf8)) else {
                if chunk == nil { c.cancel() } else { read(c, buf) }
                return
            }
            respond(c, String(decoding: buf[..<end.lowerBound], as: UTF8.self))
        }
    }

    private func respond(_ c: NWConnection, _ head: String) {
        var hh: [String: String] = [:]
        let lines = head.components(separatedBy: "\r\n")
        for l in lines.dropFirst() { if let i = l.firstIndex(of: ":") { hh[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        let h = hh
        let path = lines[0].split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let req = log.withLock { l -> TestRequest in
            let r = TestRequest(path: path, range: h["range"], ifRange: h["if-range"], host: h["host"], index: l.count)
            l.append(r); return r
        }
        let plan = handler.withLock { $0 }(req)
        var out = "HTTP/1.1 \(plan.status) X\r\nConnection: close\r\nContent-Length: \(plan.declaredLength ?? plan.body.count)\r\n"
        for (k, v) in plan.headers { out += "\(k): \(v)\r\n" }
        out += "\r\n"
        c.send(content: Data(out.utf8), completion: .contentProcessed { [self] _ in
            send(c, plan.body, from: 0, delay: plan.chunkDelay)
        })
    }

    private func send(_ c: NWConnection, _ body: Data, from: Int, delay: TimeInterval) {
        guard from < body.count else { return c.cancel() }
        let to = min(body.count, from + (64 << 10))
        c.send(content: body.subdata(in: from..<to), completion: .contentProcessed { [self] e in
            if e != nil { return c.cancel() }
            if delay > 0 { queue.asyncAfter(deadline: .now() + delay) { self.send(c, body, from: to, delay: delay) } }
            else { self.send(c, body, from: to, delay: delay) }
        })
    }
}
