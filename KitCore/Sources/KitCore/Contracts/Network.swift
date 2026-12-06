// Контракт: куда приложение ходит само и что открывает по ссылке (SPEC §5, §6 п. 2, §7).
import Foundation
import os

/// Политика перехода при загрузке. Продакшн — `NetworkPolicy.isAllowedDownloadHop`; тесты 1d на локальном
/// HTTP-сервере передают свою (localhost/http). Реализация загрузчика берёт её в `init` и проверяет исходный адрес и
/// КАЖДЫЙ переход только через неё.
public typealias DownloadHopPolicy = @Sendable (URL?) -> Bool

public enum NetworkPolicy {
    /// Каталог моделей и архивов. ASSUMPTION: отдельный публичный репо-сайт по образцу notebook-pdf
    /// (`di-kairos.github.io/notebook-pdf-site`); имя меняется вместе с названием продукта до Pack 6.
    public static let catalogURL = URL(string: "https://di-kairos.github.io/offline-kit-site/catalog/v1/catalog.json")!
    public static let opdsEntriesURL = URL(string: "https://opds.library.kiwix.org/catalog/v2/entries")!
    /// meta4 — только отсюда, и конечный адрес после переходов тоже отсюда (D-002, факт D-003: download → lb).
    public static let meta4Hosts: Set<String> = ["download.kiwix.org", "lb.download.kiwix.org"]
    public static let maxRedirects = 5
    /// Хосты внешних ссылок, которые открывает пользователь. Только https.
    public static let userLinkHosts: Set<String> = [
        "huggingface.co", "lmstudio.ai", "apps.apple.com", "organicmaps.app",
        "library.kiwix.org", "browse.library.kiwix.org", "kiwix.org",
    ]

    /// Можно ли идти по этому адресу при загрузке. Проверяется на исходном адресе и на КАЖДОМ переходе.
    /// Только https, не локальные адреса (localhost, *.local, частные и link-local IPv4, любые IPv6-литералы).
    /// ponytail: имя, которое резолвится в частный адрес (DNS rebinding), не ловим; доверие к данным даёт SHA-256 от Kiwix,
    /// а скачиваем только .zim — исполнять нечего. Ловить на уровне сокета — если появится вход для чужих адресов.
    public static func isAllowedDownloadHop(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") { return false }
        if host.contains(":") { return false }   // IPv6-литерал
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        if octets.count == 4, host.allSatisfy({ $0.isNumber || $0 == "." }) {
            switch (octets[0], octets[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168): return false
            case (172, 16...31): return false
            case (100, 64...127): return false   // CGNAT
            default: return true
            }
        }
        return true
    }

    /// Хосты метаданных: каталог, OPDS, meta4. Переход на другой хост не выполняется (SPEC §7).
    public static var metadataHosts: Set<String> {
        meta4Hosts.union([catalogURL.host!, opdsEntriesURL.host!].map { $0.lowercased() })
    }
    /// Предел тела ответа метаданных: каталог, страница OPDS, meta4 — килобайты; больше — подмена.
    public static let maxMetadataBytes = 5 << 20

    /// Сессия для метаданных: каждый переход проверяется ДО запроса; эфемерная, без кэша и куки.
    public static let metadataSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    /// GET с пределом размера: читает потоком и бросает, как только тело больше `maxMetadataBytes`.
    public static func fetchMetadata(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        guard url.scheme == "https", metadataHosts.contains(url.host?.lowercased() ?? "") else { throw URLError(.badURL) }
        let (bytes, resp) = try await metadataSession.bytes(from: url)
        guard let h = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if h.expectedContentLength > Int64(maxMetadataBytes) { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await b in bytes {
            data.append(b)
            if data.count > maxMetadataBytes { throw URLError(.dataLengthExceedsMaximum) }
        }
        return (data, h)
    }

    public static func isAllowedUserLink(_ url: URL) -> Bool {
        url.scheme == "https" && userLinkHosts.contains(url.host?.lowercased() ?? "")
    }
}

/// Переход по редиректу метаданных — только https на хост из `NetworkPolicy.metadataHosts`, не больше `maxRedirects`.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let hops = OSAllocatedUnfairLock(initialState: [Int: Int]())

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        let n = hops.withLock { $0[task.taskIdentifier, default: 0] += 1; return $0[task.taskIdentifier]! }
        let u = request.url
        let ok = n <= NetworkPolicy.maxRedirects && u?.scheme == "https"
            && NetworkPolicy.metadataHosts.contains(u?.host?.lowercased() ?? "")
        return ok ? request : nil   // nil — ответом остаётся сам 3xx, вызывающий отвергнет его по статусу
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        hops.withLock { $0[task.taskIdentifier] = nil }
    }
}
