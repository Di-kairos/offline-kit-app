import Foundation
import Testing
import PDFKit
import Security
@testable import OfflineKit

/// Отдельная запись Keychain на каждый тест: настоящую карту не трогаем.
private func testAccount() -> String { "test-" + UUID().uuidString }

@Test func templateHasUniqueIdsInEveryGroupAsWhereQuestions() {
    let items = KeysTemplate.items
    #expect(items.count == 23)   // таблица D-004
    #expect(KeysTemplate.ids.count == items.count)
    #expect(Set(items.map(\.group)) == Set(KeysGroup.allCases))
    #expect(items.allSatisfy { $0.id.hasPrefix("keys.") && $0.uk.hasPrefix("Де ") && $0.en.hasPrefix("Where ")
        && $0.uk.hasSuffix("?") && $0.en.hasSuffix("?") })
    #expect(items.map(\.group) == items.map(\.group).sorted { KeysGroup.allCases.firstIndex(of: $0)! < KeysGroup.allCases.firstIndex(of: $1)! })
}

@Test func checkMarksResetWhenLocationOrFlagsChange() {
    var map = KeysMap()
    let id = "keys.filevault"
    map.update(id) { $0.location = "папір у сейфі вдома"; $0.inVault = true; $0.split = true }
    map.update(id) { $0.vaultChecked = true; $0.drillChecked = true; $0.have = true }
    #expect(map.entry(id)?.vaultChecked == true && map.entry(id)?.drillChecked == true)

    map.update(id) { $0.location = "папір у сейфі вдома" }   // то же место — отметки остаются
    #expect(map.entry(id)?.vaultChecked == true)
    map.update(id) { $0.location = "Vault на диску Ark" }
    #expect(map.entry(id)?.vaultChecked == false && map.entry(id)?.drillChecked == false)
    #expect(map.entry(id)?.have == true)   // галочка «є» — не проверка, не сбрасывается

    for flip in [{ (e: inout KeyEntry) in e.inVault.toggle() }, { (e: inout KeyEntry) in e.split.toggle() }] {
        map.update(id) { $0.inVault = true; $0.split = true }
        map.update(id) { $0.vaultChecked = true; $0.drillChecked = true }
        map.update(id, flip)
        #expect(map.entry(id)?.vaultChecked == false && map.entry(id)?.drillChecked == false)
    }

    map.update(id) { $0.inVault = false; $0.vaultChecked = true }   // без сейфа проверять нечего
    #expect(map.entry(id)?.vaultChecked == false)
}

@Test func hideKeepsEntryAndDeleteRemovesIt() throws {
    var map = KeysMap()
    map.update("keys.banks") { $0.location = "тека вдома" }
    map.setHidden("keys.banks", true)
    #expect(map.hidden == ["keys.banks"] && map.entry("keys.banks")?.location == "тека вдома")
    map.delete("keys.banks")
    #expect(map.entry("keys.banks") == KeyEntry(id: "keys.banks"))   // шаблонная — снова пустая

    let added = map.addOwn(question: "  Де ключ від дачі?  ", group: .family)
    let own = try #require(added)
    #expect(map.entry(own)?.question == "Де ключ від дачі?" && map.entry(own)?.group == .family)
    map.setHidden(own, true)
    map.delete(own)
    #expect(map.entry(own) == nil && !map.hidden.contains(own))
    #expect(map.addOwn(question: "   ", group: .money) == nil)
    map.update("keys.unknown") { $0.location = "x" }
    #expect(map.entries.allSatisfy { $0.id != "keys.unknown" })
}

@Test func vaultStoresThisDeviceOnlyWithoutSync() throws {
    let account = testAccount()
    defer { KeysVault.erase(account: account) }
    #expect(try KeysVault.load(account: account) == KeysMap())   // записи нет — пустая карта
    var map = KeysMap()
    map.update("keys.qes") { $0.location = "флешка в синій теці"; $0.inVault = true }
    try KeysVault.save(map, account: account)
    map.update("keys.qes") { $0.have = true }
    try KeysVault.save(map, account: account)   // второй раз — обновление той же записи
    #expect(try KeysVault.load(account: account) == map)

    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeysVault.service,
                            kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true,
                            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
                            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
    var out: CFTypeRef?
    #expect(SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess)
    let items = try #require(out as? [[String: Any]])
    #expect(items.count == 1)
    #expect(items[0][kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
    #expect((items[0][kSecAttrSynchronizable as String] as? Bool ?? false) == false)
}

/// Критерий приёмки Codex №3: после заполнения карты и добавления обычной книги ни текст, ни id, ни отметки карты
/// не появляются в collection.json, экспорте, CSV и общем PDF ковчега.
@MainActor @Test func keysMapNeverLeaksIntoArkCollectionCSVOrPDF() throws {
    let account = testAccount()
    defer { KeysVault.erase(account: account) }
    let place = "SENTINEL-синя-тека-7f3", question = "SENTINEL-де-ключ-від-дачі-7f3"
    var map = KeysMap()
    map.update("keys.apple-recovery") { $0.location = place; $0.inVault = true; $0.split = true; $0.have = true }
    map.update("keys.apple-recovery") { $0.vaultChecked = true; $0.drillChecked = true }
    let added = map.addOwn(question: question, group: .family)
    let own = try #require(added)
    map.update(own) { $0.location = place }
    map.setHidden("keys.banks", true)
    try KeysVault.save(map, account: account)

    // Обычная книга — как её добавляет экран ковчега; состояние ковчега — те же lists.*, что читает экспорт.
    let book = OwnItems.make(title: "Мій щоденник", creator: "Я", year: 2001)
    let d = UserDefaults.standard
    let ownBooks = OwnItems.decode(d.data(forKey: "lists.own") ?? Data()).merging(["books": [book]]) { $0 + $1 }
    let have = Set((d.string(forKey: "lists.have") ?? "").split(separator: "\n").map(String.init)).union([book.id])
    let hidden = Set((d.string(forKey: "lists.hidden") ?? "").split(separator: "\n").map(String.init))
    let chapters = ArkChapter.decode(d.data(forKey: "lists.chapters") ?? Data())

    let collection = ArkCollection(own: ownBooks, have: have.sorted(), chapters: chapters, hidden: hidden.sorted()).encoded()
    let kit = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)", isDirectory: true)
    #expect(ArkFiles.writeManifest(collection, in: kit))
    let manifest = try Data(contentsOf: kit.appendingPathComponent("Digital Ark/collection.json"))
    let sections = (MediaList.allCases.map(ArkSection.list) + chapters.map(ArkSection.chapter))
        .map { ($0, $0.items(own: ownBooks, hidden: hidden)) }
    let csv = ArkCSV.render(sections, have: have)
    let pdf = ArkPDF.render(sections, have: have, date: .now)
    let pdfText = try #require(PDFDocument(data: pdf)?.string)

    #expect(String(decoding: manifest, as: UTF8.self).contains(book.id))   // книга дошла — проверка не пустая
    #expect(pdfText.contains("Мій щоденник"))
    let outputs = [("collection.json", String(decoding: manifest, as: UTF8.self)),
                   ("CSV", String(decoding: csv, as: UTF8.self)), ("PDF", pdfText), ("PDF bytes", String(decoding: pdf, as: UTF8.self))]
    for (name, text) in outputs {
        for marker in [place, question, "SENTINEL", "keys.", "vaultChecked", "drillChecked", "inVault"] {
            #expect(!text.contains(marker), "\(marker) in \(name)")
        }
    }
    // Карта не пишется в UserDefaults — откуда экспорт ковчега берёт состояние.
    let defaults = String(describing: d.dictionaryRepresentation())
    #expect(!defaults.contains("SENTINEL") && !defaults.contains("keys."))
}
