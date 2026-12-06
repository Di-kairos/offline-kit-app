// Pack 1c: OPDS и meta4 на сохранённых настоящих ответах Kiwix, без сети.
import Foundation
import Testing
@testable import KitCore

private func fixture(_ name: String) throws -> Data {
    let u = try #require(Bundle.module.url(forResource: "Fixtures/kiwix/\(name)", withExtension: nil))
    return try Data(contentsOf: u)
}

private let meta4Name = "wikipedia_en_100_full_2026-11.zim.meta4"
private let meta4Good = URL(string: "https://lb.download.kiwix.org/zim/wikipedia/\(meta4Name)")!

/// Фикстура по адресу; конечный адрес ответа можно подменить (редирект).
private func client(_ route: @escaping @Sendable (URL) throws -> (String, URL?)) -> OPDSClient {
    OPDSClient { url in
        let (file, final) = try route(url)
        return (try fixture(file), final ?? url)
    }
}

private func entry(url: URL = meta4Good) -> OPDSEntry {
    OPDSEntry(name: "wikipedia_en_100", flavour: "full", language: "eng", issued: Date(), meta4URL: url, approxSizeBytes: 1)
}

/// Потокобезопасная коробка для счётчиков в `@Sendable`-замыканиях.
private final class Locked<T: Sendable>: @unchecked Sendable {
    private let l = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { l.lock(); defer { l.unlock() }; return v }
    func mutate(_ f: (inout T) -> Void) { l.lock(); f(&v); l.unlock() }
}

@Test func parsesNameFromEntryNotPublisher() async throws {
    let c = client { _ in ("opds_wikipedia_en_100.xml", nil) }
    let list = try await c.releases(name: "wikipedia_en_100")
    #expect(list.count == 1)
    let e = list[0]
    #expect(e.name == "wikipedia_en_100")   // не «Wikipedia» (author) и не «openZIM» (publisher)
    #expect(e.flavour == "full")
    #expect(e.language == "eng")
    #expect(e.issued == ISO8601DateFormatter().date(from: "2026-11-18T00:00:00Z"))
    #expect(e.meta4URL == meta4Good)
    #expect(e.approxSizeBytes == 364_603_392)
}

@Test func ruAllHasThreeFlavoursAndLatestReleaseFindsEach() async throws {
    let c = client { _ in ("opds_wikipedia_ru_all.xml", nil) }
    let list = try await c.releases(name: "wikipedia_ru_all")
    #expect(Set(list.map(\.flavour)) == ["maxi", "nopic", "mini"])
    #expect(list.allSatisfy { $0.name == "wikipedia_ru_all" && $0.language == "rus" })
    for fl in ["maxi", "nopic", "mini"] {
        let e = try #require(latestRelease(list, name: "wikipedia_ru_all", flavour: fl))
        #expect(e.meta4URL.lastPathComponent.hasPrefix("wikipedia_ru_all_\(fl)_"))
        #expect(e.approxSizeBytes > 0)
    }
}

@Test func pagesUntilEmptyPage() async throws {
    // настоящие страницы: total=31; start=0 → 5 записей, start=5 → страница с 1 записью, дальше пусто
    let starts = Locked<[Int]>([])
    let c = client { url in
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let s = Int(q.first { $0.name == "start" }!.value!)!
        starts.mutate { $0.append(s) }
        return (s == 0 ? "opds_rus_wikipedia_p0.xml" : s == 5 ? "opds_rus_wikipedia_p30.xml" : "empty.xml", nil)
    }
    let list = try await c.releases(name: "wikipedia_ru")
    #expect(list.count == 6)
    #expect(starts.value == [0, 5, 6])   // start = число уже набранных; пустая страница останавливает
}

@Test func stopsAtTotalResults() async throws {
    let n = Locked(0)
    let c = client { _ in n.mutate { $0 += 1 }; return ("opds_wikipedia_ru_all.xml", nil) }
    _ = try await c.releases(name: "wikipedia_ru_all")
    #expect(n.value == 1)   // total=3, набрали 3 → второго запроса нет
}

@Test func emptyResultIsNotFound() async {
    let c = client { _ in ("empty.xml", nil) }
    await #expect(throws: KiwixError.notFound(name: "x", flavour: "")) { try await c.releases(name: "x") }
}

@Test func pinsMeta4() async throws {
    let c = client { _ in (meta4Name, nil) }
    let id = UUID()
    let p = try await c.pin(entry(), taskID: id)
    #expect(p.taskID == id)
    #expect(p.fileName == "wikipedia_en_100_full_2026-11.zim")
    #expect(p.sizeBytes == 364_603_062)
    #expect(p.sha256 == "33b2b1da5a5d6c1b082a2ef91d303361f9951c3b31183f99a4d55afe33edee07")
    #expect(p.lastModified == nil)
    #expect(p.mirrors.map(\.host).prefix(3) == ["mirror.accum.se", "mirrors.dotsrc.org", "ftp.nluug.nl"])   // по priority
    #expect(p.mirrors.allSatisfy { $0.scheme == "https" && $0.pathExtension == "zim" })   // https://kiwix.org из <publisher> не попал
    #expect(p.mirrors.count == 8)
}

@Test func meta4WithoutHashIsNoChecksum() async {
    let c = client { _ in ("wikipedia_en_100_full_2026-11_nohash.zim.meta4", nil) }
    await #expect(throws: KiwixError.noChecksum) { try await c.pin(entry(), taskID: UUID()) }
}

@Test func meta4HostMustBeKiwix() async {
    let calls = Locked(0)
    let c = client { _ in calls.mutate { $0 += 1 }; return (meta4Name, nil) }
    for bad in ["https://evil.example/\(meta4Name)", "http://download.kiwix.org/\(meta4Name)"] {
        let u = URL(string: bad)!
        await #expect(throws: KiwixError.meta4HostNotAllowed(u.host!)) { try await c.pin(entry(url: u), taskID: UUID()) }
    }
    #expect(calls.value == 0)   // до сети не доходим
}

@Test func meta4RedirectOffKiwixIsRejected() async {
    let c = client { _ in (meta4Name, URL(string: "https://evil.example/x.meta4")) }
    await #expect(throws: KiwixError.meta4HostNotAllowed("evil.example")) { try await c.pin(entry(), taskID: UUID()) }
}

@Test func fetchFailureIsNoNetwork() async {
    let c = OPDSClient { _ in throw URLError(.notConnectedToInternet) }
    await #expect(throws: KiwixError.noNetwork) { try await c.releases(name: "x") }
    await #expect(throws: KiwixError.noNetwork) { try await c.pin(entry(), taskID: UUID()) }
}

@Test func repeatingOPDSPageStopsInsteadOfLooping() async throws {
    let calls = Locked(0)
    let c = OPDSClient { url in
        calls.mutate { $0 += 1 }
        var xml = String(decoding: try fixture("opds_wikipedia_en_100.xml"), as: UTF8.self)
        xml = xml.replacingOccurrences(of: #"<totalResults>1</totalResults>"#, with: "<totalResults>999999</totalResults>")
        return (Data(xml.utf8), url)
    }
    let list = try await c.releases(name: "wikipedia_en_100")
    #expect(list.count == 1)
    #expect(calls.value == 2)   // вторая страница — та же, новых выпусков нет → стоп
}

@Test func truncatedOPDSIsRejected() async throws {
    let data = try fixture("opds_wikipedia_en_100.xml")
    let c = OPDSClient { url in (data.prefix(data.count * 2 / 3), url) }
    await #expect(throws: KiwixError.noNetwork) { try await c.releases(name: "wikipedia_en_100") }
}

@Test func meta4WithTwoFilesIsRejected() async throws {
    var xml = String(decoding: try fixture(meta4Name), as: UTF8.self)
    let start = try #require(xml.range(of: "<file")), end = try #require(xml.range(of: "</file>"))
    xml.insert(contentsOf: String(xml[start.lowerBound..<end.upperBound]), at: end.upperBound)
    let doubled = Data(xml.utf8)
    let c = OPDSClient { url in (doubled, url) }
    await #expect(throws: KiwixError.meta4Invalid("expected one <file>, got 2")) { try await c.pin(entry(), taskID: UUID()) }
}
