// Pack 1c: разбор OPDS и meta4, `KiwixResolving` (SPEC §5, §6 п. 1–2).
import Foundation

/// Транспорт: данные и конечный адрес после переходов. Инъекция — тесты работают без сети.
public typealias KiwixFetch = @Sendable (URL) async throws -> (Data, URL)

public struct OPDSClient: KiwixResolving {
    private let fetch: KiwixFetch
    private let entriesURL: URL

    public init(entriesURL: URL = NetworkPolicy.opdsEntriesURL, fetch: @escaping KiwixFetch = OPDSClient.urlSessionFetch) {
        self.entriesURL = entriesURL
        self.fetch = fetch
    }

    /// Продакшн-транспорт: сессия метаданных (переходы проверяются до запроса, тело ограничено).
    public static let urlSessionFetch: KiwixFetch = { url in
        let (data, h) = try await NetworkPolicy.fetchMetadata(url)
        guard (200..<300).contains(h.statusCode) else { throw URLError(.badServerResponse) }
        return (data, h.url ?? url)
    }

    public func releases(name: String) async throws(KiwixError) -> [OPDSEntry] {
        var all: [OPDSEntry] = []
        var seen = Set<URL>()
        var total = Int.max
        // Защита от сервера, который врёт про totalResults или повторяет страницу: не больше 20 страниц,
        // страница без новых выпусков завершает обход.
        for _ in 0..<20 where all.count < total {
            var c = URLComponents(url: entriesURL, resolvingAgainstBaseURL: false)!
            c.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "start", value: String(all.count))]
            guard let page = OPDSParser.parse(try await get(c.url!).0, base: entriesURL) else { throw .noNetwork }
            total = page.total
            let fresh = page.entries.filter { seen.insert($0.meta4URL).inserted }
            if fresh.isEmpty { break }
            all += fresh
        }
        if all.isEmpty { throw .notFound(name: name, flavour: "") }
        return all
    }

    public func pin(_ entry: OPDSEntry, taskID: UUID) async throws(KiwixError) -> PinnedRelease {
        let url = entry.meta4URL
        guard Self.isMeta4Allowed(url) else { throw .meta4HostNotAllowed(url.host ?? url.absoluteString) }
        let (data, final) = try await get(url)
        guard Self.isMeta4Allowed(final) else { throw .meta4HostNotAllowed(final.host ?? final.absoluteString) }
        let p = Meta4Parser()
        let x = XMLParser(data: data)
        x.delegate = p
        guard x.parse() else { throw .meta4Invalid(x.parserError?.localizedDescription ?? "xml") }
        guard p.files == 1 else { throw .meta4Invalid("expected one <file>, got \(p.files)") }
        guard !p.name.isEmpty, p.size > 0, p.size <= maxCatalogSize else { throw .meta4Invalid("name/size") }
        guard !p.sha.isEmpty else { throw .noChecksum }
        let mirrors = p.urls.sorted { $0.0 < $1.0 }.compactMap { URL(string: $0.1) }.filter { $0.scheme == "https" }
        guard !mirrors.isEmpty else { throw .meta4Invalid("mirrors") }
        return PinnedRelease(taskID: taskID, fileName: p.name, sizeBytes: p.size, sha256: p.sha, mirrors: mirrors, lastModified: nil)
    }

    private func get(_ url: URL) async throws(KiwixError) -> (Data, URL) {
        do { return try await fetch(url) } catch { throw .noNetwork }
    }

    private static func isMeta4Allowed(_ u: URL) -> Bool {
        u.scheme == "https" && NetworkPolicy.meta4Hosts.contains(u.host?.lowercased() ?? "")
    }
}

/// Разбор OPDS-ленты. Без обработки пространств имён: `dc:issued` приходит с префиксом.
final class OPDSParser: NSObject, XMLParserDelegate {
    private struct Draft { var name = "", flavour = "", language = "", issued = "", href = "", length = "" }
    private var entries: [OPDSEntry] = []
    private var total = 0
    private var cur: Draft?, text = "", stack: [String] = []
    private let base: URL

    private init(base: URL) { self.base = base }

    /// nil — документ не разобран целиком (оборван или испорчен): частичный результат не принимаем.
    static func parse(_ data: Data, base: URL) -> (entries: [OPDSEntry], total: Int)? {
        let p = OPDSParser(base: base)
        let x = XMLParser(data: data)
        x.delegate = p
        x.shouldProcessNamespaces = false
        guard x.parse() else { return nil }
        return (p.entries, p.total)
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        stack.append(e)
        if e == "entry" { cur = Draft() }
        if e == "link", a["type"] == "application/x-zim", a["rel"]?.contains("acquisition") == true {
            cur?.href = a["href"] ?? ""
            cur?.length = a["length"] ?? ""
        }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        stack.removeLast()
        // <name> есть и в <author>/<publisher> (D-003 п. 4): берём только прямого ребёнка <entry>
        let direct = stack.last == "entry"
        switch e {
        case "name" where direct: cur?.name = t
        case "flavour" where direct: cur?.flavour = t
        case "language" where direct: cur?.language = t
        case "dc:issued": cur?.issued = t
        case "totalResults": total = Int(t) ?? 0
        case "entry":
            if let d = cur, let entry = make(d) { entries.append(entry) }
            cur = nil
        default: break
        }
    }

    private func make(_ d: Draft) -> OPDSEntry? {
        guard !d.name.isEmpty, let issued = ISO8601DateFormatter().date(from: d.issued), !d.href.isEmpty,
              let url = URL(string: d.href, relativeTo: base)?.absoluteURL else { return nil }
        // ASSUMPTION: Kiwix отдаёт ссылку на `.zim.meta4`; если суффикса нет — добавляем
        let meta4 = url.absoluteString.hasSuffix(".meta4") ? url : URL(string: url.absoluteString + ".meta4")!
        return OPDSEntry(name: d.name, flavour: d.flavour, language: d.language, issued: issued,
                         meta4URL: meta4, approxSizeBytes: Int64(d.length) ?? 0)
    }
}

/// Разбор meta4: имя файла, размер, SHA-256, зеркала с priority. Читаем только внутри `<file>`
/// (в `<publisher>` тоже есть `<url>`).
final class Meta4Parser: NSObject, XMLParserDelegate {
    var name = "", size: Int64 = 0, sha = "", urls: [(Int, String)] = [], files = 0
    private var text = "", hashType: String?, prio = 999, inFile = false

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        if e == "file" { inFile = true; files += 1; name = a["name"] ?? "" }
        if e == "hash" { hashType = a["type"] }
        if e == "url" { prio = Int(a["priority"] ?? "") ?? 999 }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if e == "file" { inFile = false } }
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
