// Spike Pack 0a: подписанное приложение в песочнице. Проверяет скан, bookmark, загрузку по SPEC §6, OPDS, сон.
// Команды — аргументами: scan | pick | access | download [опции] | opds <name> | sleeptest.
// Вывод — stdout строками «KEY\tvalue», чтобы результат шёл в DECISIONS.md как есть. В сборку продукта не входит.
import AppKit
import CryptoKit
import Darwin

func out(_ k: String, _ v: Any) { print("\(k)\t\(v)"); fflush(stdout) }

// MARK: память процесса

func footprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
}

// MARK: 1. скан

func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
    return String(cString: buf)
}

func sysctlInt64(_ name: String) -> Int64? {
    var v: Int64 = 0, size = MemoryLayout<Int64>.size
    return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
}

func scanVolume(_ url: URL) {
    let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeUUIDStringKey, .volumeNameKey, .volumeLocalizedFormatDescriptionKey, .volumeIsInternalKey,
                                      .volumeMaximumFileSizeKey]
    do {
        let v = try url.resourceValues(forKeys: keys)
        out("vol.path", url.path)
        out("vol.name", v.volumeName ?? "nil")
        out("vol.total", v.volumeTotalCapacity.map(String.init) ?? "nil")
        out("vol.available", v.volumeAvailableCapacity.map(String.init) ?? "nil")
        out("vol.availableImportant", v.volumeAvailableCapacityForImportantUsage.map(String.init) ?? "nil")
        out("vol.uuid", v.volumeUUIDString ?? "nil")
        out("vol.format", v.volumeLocalizedFormatDescription ?? "nil")
        out("vol.internal", v.volumeIsInternal.map(String.init) ?? "nil")
        out("vol.maxFileSize", v.volumeMaximumFileSize.map(String.init) ?? "nil")
    } catch { out("vol.error", error) }
    var fs = statfs()
    if statfs(url.path, &fs) == 0 {
        let name = withUnsafeBytes(of: fs.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        out("vol.fstype", name)
    } else { out("vol.fstype.error", String(cString: strerror(errno))) }
}

func scan(_ path: String?) {
    out("sandbox", ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] ?? "NO")
    out("hw.memsize", sysctlInt64("hw.memsize").map(String.init) ?? "nil")
    out("ProcessInfo.physicalMemory", ProcessInfo.processInfo.physicalMemory)
    out("hw.optional.arm64", sysctlInt64("hw.optional.arm64").map(String.init) ?? "nil")
    var u = utsname(); uname(&u)
    out("uname.machine", withUnsafeBytes(of: u.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) })
    out("sysctl.proc_translated", sysctlInt64("sysctl.proc_translated").map(String.init) ?? "nil")
    out("machdep.cpu.brand_string", sysctlString("machdep.cpu.brand_string") ?? "nil")
    out("hw.model", sysctlString("hw.model") ?? "nil")
    out("hw.perflevel0.physicalcpu", sysctlInt64("hw.perflevel0.physicalcpu").map(String.init) ?? "nil")
    scanVolume(URL(fileURLWithPath: NSHomeDirectory()))   // в песочнице — контейнер, т. е. системный том
    if let path { scanVolume(URL(fileURLWithPath: path)) }
}

// MARK: 2. папка и bookmark

let bookmarkKey = "folderBookmark", uuidKey = "folderVolumeUUID"

@MainActor func pick() {
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.activate(ignoringOtherApps: true)
    let p = NSOpenPanel()
    p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
    p.message = "Spike: выбери папку на тестовом диске OKSpike"
    if let start = ProcessInfo.processInfo.environment["OK_START_DIR"] { p.directoryURL = URL(fileURLWithPath: start) }
    guard p.runModal() == .OK, let url = p.url else { out("pick", "cancelled"); return }
    do {
        let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        let uuid = (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString ?? "nil"
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        UserDefaults.standard.set(uuid, forKey: uuidKey)
        out("pick.path", url.path); out("pick.bookmarkBytes", data.count); out("pick.volumeUUID", uuid)
    } catch { out("pick.error", error) }
}

/// Открывает доступ к сохранённой папке. Возвращает URL, вызывающий обязан вызвать stop.
func resolveFolder() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { out("access", "no bookmark"); return nil }
    var stale = false
    do {
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        out("access.path", url.path); out("access.stale", stale)
        let started = url.startAccessingSecurityScopedResource()
        out("access.started", started)
        let now = (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString ?? "nil"
        let saved = UserDefaults.standard.string(forKey: uuidKey) ?? "nil"
        out("access.volumeUUID.saved", saved); out("access.volumeUUID.now", now); out("access.sameVolume", saved == now)
        if stale, started {   // освежаем закладку, пока доступ открыт
            if let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: bookmarkKey); out("access.refreshed", true)
            }
        }
        return started ? url : nil
    } catch { out("access.error", error); return nil }
}

func access() {
    guard let url = resolveFolder() else { return }
    defer { url.stopAccessingSecurityScopedResource() }
    let f = url.appendingPathComponent("spike-probe.txt")
    do {
        try "probe \(Date())".write(to: f, atomically: true, encoding: .utf8)
        out("access.write", "ok"); out("access.read", try String(contentsOf: f, encoding: .utf8))
        try FileManager.default.removeItem(at: f)
    } catch { out("access.io.error", error) }
    scanVolume(url)
}

// MARK: 3. загрузка по SPEC §6

struct Pinned: Codable {
    let fileName: String, size: Int64, sha256: String, mirrors: [String]
    var lastModified: String?   // из первого ответа 206; идёт в If-Range
}

/// Разбор meta4: имя, размер, SHA-256, зеркала по priority.
final class Meta4Parser: NSObject, XMLParserDelegate {
    var name = "", size: Int64 = 0, sha = "", urls: [(Int, String)] = []
    private var text = "", hashType: String?, prio = 0, inFile = false
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        if e == "file" { inFile = true; name = a["name"] ?? "" }
        if e == "hash" { hashType = a["type"] }
        if e == "url" { prio = Int(a["priority"] ?? "") ?? 999 }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard inFile else { return }
        switch e {
        case "size": size = Int64(t) ?? 0
        case "hash" where hashType == "sha-256": sha = t.lowercased()
        case "url": urls.append((prio, t))
        default: break
        }
        if e == "hash" { hashType = nil }
    }
}

enum Outcome { case done, sizeMismatch(String), restartFromZero, failed(String) }

/// Запрещённые цели перехода: не https, локальные адреса.
func allowedHop(_ url: URL?) -> Bool {
    guard let url, url.scheme == "https", let host = url.host?.lowercased() else { return false }
    if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") { return false }
    var a4 = in_addr(), a6 = in6_addr()
    if inet_pton(AF_INET, host, &a4) == 1 {
        let b = withUnsafeBytes(of: a4) { Array($0) }
        if b[0] == 10 || b[0] == 127 || b[0] == 0 || (b[0] == 172 && (16...31).contains(b[1])) || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254) { return false }
    }
    if inet_pton(AF_INET6, host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")), &a6) == 1 { return false } // ponytail: в спайке все IPv6-литералы запрещены
    return true
}

/// Один запрос к одному зеркалу. Пишет прямо в .part из колбэка делегата (последовательная очередь делегата =
/// обратное давление: следующий кусок не придёт, пока текущий не записан).
final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let part: URL, pinned: Pinned, start: Int64, killAt: Int64?, slowMs: Int
    var handle: FileHandle?, written: Int64, hops = 0, lastModified: String?, outcome: Outcome = .failed("no response")
    var nextReport: Int64, peakMB = 0.0
    private var cont: CheckedContinuation<Outcome, Never>?

    init(part: URL, pinned: Pinned, start: Int64, killAt: Int64?, slowMs: Int) {
        self.part = part; self.pinned = pinned; self.start = start; self.killAt = killAt; self.slowMs = slowMs
        written = start; nextReport = start + 32 << 20
    }

    func run(_ url: URL, ifRange: String?) async -> Outcome {
        var req = URLRequest(url: url)
        req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
        if let ifRange { req.setValue(ifRange, forHTTPHeaderField: "If-Range") }
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: q)
        defer { s.finishTasksAndInvalidate() }
        return await withCheckedContinuation { c in cont = c; s.dataTask(with: req).resume() }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        hops += 1
        let ok = hops <= 5 && allowedHop(newRequest.url)
        out("dl.redirect", "\(newRequest.url?.absoluteString ?? "nil") ok=\(ok)")
        completionHandler(ok ? newRequest : nil)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let h = response as? HTTPURLResponse else { outcome = .failed("not http"); completionHandler(.cancel); return }
        let cr = h.value(forHTTPHeaderField: "Content-Range") ?? "", lm = h.value(forHTTPHeaderField: "Last-Modified")
        out("dl.response", "\(h.statusCode) url=\(h.url?.absoluteString ?? "") content-range=\(cr) last-modified=\(lm ?? "nil")")
        lastModified = lm
        do {
            switch h.statusCode {
            case 206:
                // «bytes N-M/TOTAL»: начало строго N, итог строго закреплённый размер
                let parts = cr.replacingOccurrences(of: "bytes ", with: "").split(whereSeparator: { $0 == "-" || $0 == "/" })
                guard parts.count == 3, Int64(parts[0]) == start, Int64(parts[2]) == pinned.size else {
                    outcome = .sizeMismatch("content-range \(cr) vs start \(start) size \(pinned.size)"); completionHandler(.cancel); return
                }
                handle = try FileHandle(forWritingTo: part); try handle!.seek(toOffset: UInt64(start))
            case 200:
                // сервер отдал файл целиком: дописывать нельзя, пишем с нуля
                guard h.expectedContentLength == pinned.size else {
                    outcome = .sizeMismatch("200 length \(h.expectedContentLength)"); completionHandler(.cancel); return
                }
                out("dl.200", "truncate .part to 0, write from zero")
                handle = try FileHandle(forWritingTo: part); try handle!.truncate(atOffset: 0); written = 0
            case 416 where start == pinned.size:
                outcome = .done; completionHandler(.cancel); return
            default:
                outcome = .failed("http \(h.statusCode)"); completionHandler(.cancel); return
            }
            completionHandler(.allow)
        } catch { outcome = .failed("open part: \(error)"); completionHandler(.cancel) }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do { try handle?.write(contentsOf: data) } catch { outcome = .failed("write: \(error)"); dataTask.cancel(); return }
        written += Int64(data.count)
        if slowMs > 0 { usleep(useconds_t(slowMs * 1000)) }
        if written >= nextReport {
            let mb = footprintMB(); peakMB = max(peakMB, mb)
            out("dl.progress", "\(written) footprintMB=\(String(format: "%.1f", mb))")
            nextReport += 32 << 20
        }
        if let killAt, written >= killAt {
            try? handle?.synchronize()
            out("dl.kill", "exit(9) at \(written)"); exit(9)   // имитация убитого процесса
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? handle?.synchronize(); try? handle?.close()
        if case .failed("no response") = outcome { outcome = .done }
        if let error, case .done = outcome { outcome = .failed("\(error.localizedDescription)") }
        if case .done = outcome, written != pinned.size, task.response.map({ ($0 as? HTTPURLResponse)?.statusCode != 416 }) ?? true {
            outcome = .failed("ended at \(written) of \(pinned.size)")
        }
        cont?.resume(returning: outcome); cont = nil
    }
}

func sha256(of url: URL) throws -> String {
    let h = try FileHandle(forReadingFrom: url); defer { try? h.close() }
    var hasher = SHA256()
    while let chunk = try h.read(upToCount: 8 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func download(_ args: [String]) async {
    func opt(_ k: String) -> String? { args.firstIndex(of: k).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
    let meta = opt("--meta4") ?? "https://download.kiwix.org/zim/wikipedia/wikipedia_en_100_full_2026-11.zim.meta4"
    let killAt = opt("--kill-at").flatMap(Int64.init), mirror0 = opt("--mirror").flatMap(Int.init) ?? 0
    let slowMs = opt("--slow-ms").flatMap(Int.init) ?? 0
    guard let dir = resolveFolder() else { return }
    defer { dir.stopAccessingSecurityScopedResource() }

    // п. 9: Mac не засыпает сам, пока идёт загрузка
    let activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Spike download")
    defer { ProcessInfo.processInfo.endActivity(activity); out("sleep.activity", "ended") }
    out("sleep.activity", "begun pid=\(getpid())")

    let jsonURL = dir.appendingPathComponent("spike.zim.part.json")
    var pinned: Pinned
    // п. 1: выпуск закрепляется один раз и не меняется до конца задачи
    if let d = try? Data(contentsOf: jsonURL), let p = try? JSONDecoder().decode(Pinned.self, from: d) {
        pinned = p; out("pin", "reuse \(p.fileName) size=\(p.size)")
    } else {
        guard let mu = URL(string: meta), ["download.kiwix.org", "lb.download.kiwix.org"].contains(mu.host ?? "") else { out("pin.error", "meta4 host"); return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: mu)
            out("pin.meta4", "\((resp as? HTTPURLResponse)?.statusCode ?? 0) \(resp.url?.absoluteString ?? "")")
            guard ["download.kiwix.org", "lb.download.kiwix.org"].contains(resp.url?.host ?? "") else { out("pin.error", "meta4 redirected off kiwix"); return }
            let mp = Meta4Parser(); let x = XMLParser(data: data); x.delegate = mp
            guard x.parse(), !mp.sha.isEmpty, mp.size > 0, !mp.name.isEmpty else { out("pin.error", "no sha/size → не начинаем"); return }
            pinned = Pinned(fileName: mp.name, size: mp.size, sha256: mp.sha, mirrors: mp.urls.sorted { $0.0 < $1.0 }.map(\.1).filter { $0.hasPrefix("https://") })
            try JSONEncoder().encode(pinned).write(to: jsonURL, options: .atomic)
            out("pin", "new \(pinned.fileName) size=\(pinned.size) sha256=\(pinned.sha256) mirrors=\(pinned.mirrors.count)")
        } catch { out("pin.error", error); return }
    }
    if let bad = opt("--bad-ifrange") { pinned.lastModified = bad; out("test", "If-Range forced to \(bad)") }

    let part = dir.appendingPathComponent("spike.zim.part"), final = dir.appendingPathComponent(pinned.fileName)
    if !FileManager.default.fileExists(atPath: part.path) { FileManager.default.createFile(atPath: part.path, contents: nil) }

    let t0 = Date()
    var peak = 0.0, i = mirror0, attempts = 0
    while attempts < pinned.mirrors.count * 2 {
        attempts += 1
        // п. 4: точка продолжения — фактический размер файла, не счётчик
        let onDisk = ((try? FileManager.default.attributesOfItem(atPath: part.path))?[.size] as? NSNumber)?.int64Value ?? 0
        let mirror = pinned.mirrors[i % pinned.mirrors.count]
        out("dl.start", "mirror[\(i % pinned.mirrors.count)] \(mirror) from=\(onDisk) if-range=\(pinned.lastModified ?? "nil")")
        let t = Transfer(part: part, pinned: pinned, start: onDisk, killAt: killAt, slowMs: slowMs)
        let r = await t.run(URL(string: mirror)!, ifRange: pinned.lastModified)
        peak = max(peak, t.peakMB)
        if pinned.lastModified == nil, let lm = t.lastModified {
            pinned.lastModified = lm; try? JSONEncoder().encode(pinned).write(to: jsonURL, options: .atomic)
        }
        switch r {
        case .done: break
        case .sizeMismatch(let m): out("dl.sizeMismatch", m); i += 1; continue
        case .restartFromZero: continue
        case .failed(let m): out("dl.failed", m); i += 1; continue
        }
        break
    }
    let secs = Date().timeIntervalSince(t0)
    out("dl.peakFootprintMB", String(format: "%.1f", peak))
    out("dl.seconds", String(format: "%.1f", secs))

    // п. 5: размер → сумма → переименование без перезаписи
    let size = ((try? FileManager.default.attributesOfItem(atPath: part.path))?[.size] as? NSNumber)?.int64Value ?? -1
    out("verify.size", "\(size) pinned=\(pinned.size) ok=\(size == pinned.size)")
    guard size == pinned.size else { return }
    let t1 = Date()
    guard let sum = try? sha256(of: part) else { out("verify.sha", "read error"); return }
    out("verify.sha256", "\(sum) ok=\(sum == pinned.sha256) seconds=\(String(format: "%.1f", Date().timeIntervalSince(t1)))")
    guard sum == pinned.sha256 else { return }
    let rc = part.path.withCString { a in final.path.withCString { b in renamex_np(a, b, UInt32(RENAME_EXCL)) } }
    out("finalize.rename", rc == 0 ? "ok \(final.lastPathComponent)" : "fail errno=\(errno) \(String(cString: strerror(errno)))")
    if rc == 0 { try? FileManager.default.removeItem(at: jsonURL) }
}

// MARK: 4. OPDS

final class OPDSParser: NSObject, XMLParserDelegate {
    struct Entry { var name = "", flavour = "", issued = "", updated = "", href = "", length = "" }
    var entries: [Entry] = [], total = ""
    private var cur: Entry?, text = "", stack: [String] = []
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""; stack.append(e)
        if e == "entry" { cur = Entry() }
        if e == "link", a["type"] == "application/x-zim" { cur?.href = a["href"] ?? ""; cur?.length = a["length"] ?? "" }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        stack.removeLast()
        let parent = stack.last   // <name> бывает и в <author>/<publisher> — берём только прямого ребёнка <entry>
        switch e {
        case "name" where parent == "entry": cur?.name = t
        case "flavour": cur?.flavour = t
        case "dc:issued": cur?.issued = t
        case "updated": cur?.updated = t
        case "totalResults": total = t
        case "entry": if let c = cur { entries.append(c) }; cur = nil
        default: break
        }
    }
}

func opds(_ query: String) async {
    let url = URL(string: "https://opds.library.kiwix.org/catalog/v2/entries?\(query)")!
    do {
        let (data, resp) = try await URLSession.shared.data(from: url)
        out("opds.http", "\((resp as? HTTPURLResponse)?.statusCode ?? 0) \(url)")
        let p = OPDSParser(); let x = XMLParser(data: data); x.delegate = p; x.shouldProcessNamespaces = false
        out("opds.parse", x.parse()); out("opds.totalResults", p.total); out("opds.entries", p.entries.count)
        for e in p.entries { out("opds.entry", "\(e.name) flavour=\(e.flavour) issued=\(e.issued) length=\(e.length) \(e.href)") }
        // выбор: самый свежий выпуск по dc:issued, равенство → по имени файла
        // выбор: ключ (name, flavour); внутри ключа — самый свежий dc:issued, равенство → больший href
        let groups = Dictionary(grouping: p.entries) { "\($0.name)/\($0.flavour)" }
        for (k, g) in groups.sorted(by: { $0.key < $1.key }) {
            if let best = g.max(by: { ($0.issued, $0.href) < ($1.issued, $1.href) }) { out("opds.latest", "\(k) (\(g.count)) → \(best.href)") }
        }
    } catch { out("opds.error", error) }
}

// MARK: 5. сон

func sleeptest() {
    let a = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Spike sleeptest")
    out("sleep", "held pid=\(getpid())"); sleep(8)
    ProcessInfo.processInfo.endActivity(a)
    out("sleep", "released"); sleep(8)
    out("sleep", "exit")
}

// MARK: точка входа

let args = Array(CommandLine.arguments.dropFirst())
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    switch args.first ?? "scan" {
    case "scan": scan(args.dropFirst().first)
    case "pick": pick()
    case "access": access()
    case "download": await download(args)
    case "opds": await opds(args.dropFirst().first ?? "name=wikipedia_en_100")
    case "sleeptest": sleeptest()
    default: out("error", "unknown command")
    }
    exit(0)
}
app.run()
