// Тесты логики, живущей прямо в контрактах. Остальное — Pack 1.
import Foundation
import Testing
@testable import KitCore

@Test func downloadHopRule() {
    let ok = ["https://mirrors.dotsrc.org/kiwix/a.zim", "https://laotzu.ftp.acc.umu.se/x.zim", "https://8.8.8.8/a"]
    let bad = ["http://mirrors.dotsrc.org/a.zim", "https://localhost/a", "https://nas.local/a", "https://127.0.0.1/a",
               "https://10.0.0.5/a", "https://172.20.1.1/a", "https://192.168.1.1/a", "https://169.254.1.1/a",
               "https://100.64.0.1/a", "https://[::1]/a", "https://[fe80::1]/a", "ftp://ftp.nluug.nl/a"]
    for s in ok { #expect(NetworkPolicy.isAllowedDownloadHop(URL(string: s)), "\(s)") }
    for s in bad { #expect(!NetworkPolicy.isAllowedDownloadHop(URL(string: s)), "\(s)") }
    #expect(!NetworkPolicy.isAllowedDownloadHop(nil))
    #expect(NetworkPolicy.isAllowedDownloadHop(URL(string: "https://172.32.0.1/a")))   // вне 172.16/12
}

@Test func userLinkRule() {
    #expect(NetworkPolicy.isAllowedUserLink(URL(string: "https://huggingface.co/openai/gpt-oss-120b")!))
    #expect(!NetworkPolicy.isAllowedUserLink(URL(string: "http://huggingface.co/x")!))
    #expect(!NetworkPolicy.isAllowedUserLink(URL(string: "https://evil.example/x")!))
}

private func vol(total: Bytes, free: Bytes) -> VolumeInfo {
    VolumeInfo(uuid: "u", name: "v", totalBytes: total, availableBytes: free, maxFileSizeBytes: .max, isSystem: false)
}

@Test func defaultBudgetRule() {
    let g = Bytes.gigabyte
    #expect(defaultBudget(vol(total: 1000 * g, free: 412 * g)) == 262 * g)   // 15 % = 150 > 50
    #expect(defaultBudget(vol(total: 200 * g, free: 120 * g)) == 70 * g)     // 50 > 15 % = 30
    #expect(defaultBudget(vol(total: 200 * g, free: 40 * g)) == 0)           // не в минус
    #expect(defaultBudget(vol(total: 0, free: 0)) == 0)
}

@Test func latestReleasePicksNewestPerFlavour() {
    func e(_ fl: String, _ day: Double, _ file: String) -> OPDSEntry {
        OPDSEntry(name: "wikipedia_ru_all", flavour: fl, language: "rus", issued: Date(timeIntervalSince1970: day * 86400),
                  meta4URL: URL(string: "https://lb.download.kiwix.org/zim/wikipedia/\(file).zim.meta4")!, approxSizeBytes: 1)
    }
    let list = [e("maxi", 10, "wikipedia_ru_all_maxi_2026-09"), e("maxi", 40, "wikipedia_ru_all_maxi_2026-10"),
                e("nopic", 50, "wikipedia_ru_all_nopic_2026-11"), e("maxi", 40, "wikipedia_ru_all_maxi_2026-10b")]
    #expect(latestRelease(list, name: "wikipedia_ru_all", flavour: "maxi")?.meta4URL.lastPathComponent
            == "wikipedia_ru_all_maxi_2026-10b.zim.meta4")   // равный issued → больший href
    #expect(latestRelease(list, name: "wikipedia_ru_all", flavour: "mini") == nil)
    #expect(latestRelease(list, name: "other", flavour: "maxi") == nil)
}

@Test func unflavouredKiwixDecodesFromEmptyString() throws {
    let json = #"{"name":"superuser.com_en_all","flavour":"","language":"eng","category":"howto","priority":1,"license":"CC BY-SA","rightsHolder":"SE","title":{"en":"a","ru":"a","uk":"a"},"snapshotSizeBytes":1}"#
    let e = try JSONDecoder().decode(KiwixEntry.self, from: Data(json.utf8))
    #expect(e.flavour == .none)
    #expect(e.id == "superuser.com_en_all")
}

@MainActor @Test func stubPurchaseUnlocksOnlyOnPurchased() async throws {
    let store = StubPurchaseStore()
    store.nextOutcome = .pending
    #expect(try await store.purchase() == .pending)
    #expect(!store.isUnlocked)
    store.nextOutcome = .purchased
    #expect(try await store.purchase() == .purchased)
    #expect(store.isUnlocked)
}
