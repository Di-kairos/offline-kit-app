import Foundation
import Testing
import PDFKit
import Security
import KitCore
@testable import OfflineKit

/// Тот же `KeysVault`, что у приложения, но своя запись на каждый тест: настоящую карту («map») не трогаем.
private func testVault() -> KeysVault { KeysVault(account: "test-" + UUID().uuidString) }

/// Записи с этим account в Keychain, с любым значением синхронизации.
private func keychainItems(_ vault: KeysVault) -> (OSStatus, [[String: Any]]) {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeysVault.service,
                            kSecAttrAccount as String: vault.account, kSecUseDataProtectionKeychain as String: true,
                            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
                            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
    var out: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &out)
    return (status, out as? [[String: Any]] ?? [])
}

/// Стереть и убедиться, что записи нет.
private func eraseAndCheck(_ vault: KeysVault) {
    #expect(throws: Never.self) { try vault.erase() }
    #expect(keychainItems(vault).0 == errSecItemNotFound)
}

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
    func checks() -> (Bool?, Bool?) { (map.entry(id)?.vaultChecked, map.entry(id)?.drillChecked) }
    func confirmBoth() { map.confirm(id, .vault); map.confirm(id, .drill) }

    map.update(id) { $0.location = "папір у сейфі вдома"; $0.inVault = true; $0.split = true }
    confirmBoth()
    #expect(checks() == (true, true))

    map.update(id) { $0.location = "інше"; $0.location = "папір у сейфі вдома" }   // итог тот же — отметки остаются
    map.update(id) { $0.have = true }                                             // «є» — не проверка
    #expect(checks() == (true, true))

    for flip in [{ (e: inout KeyEntry) in e.location = "Vault на диску Ark" },
                 { (e: inout KeyEntry) in e.inVault.toggle() }, { (e: inout KeyEntry) in e.split.toggle() }] {
        map.update(id) { $0.inVault = true; $0.split = true }
        confirmBoth()
        map.update(id, flip)
        #expect(checks() == (false, false))
    }
    #expect(map.entry(id)?.have == true)

    map.update(id) { $0.inVault = false; $0.split = false }
    confirmBoth()   // без флажка подтверждать нечего
    #expect(checks() == (false, false))
}

@Test func decodingDropsChecksWithoutTheirFlag() throws {
    let json = #"{"entries":[{"id":"keys.qes","location":"тека","inVault":false,"split":true,"have":true,"vaultChecked":true,"drillChecked":true}],"hidden":[]}"#
    let map = try JSONDecoder().decode(KeysMap.self, from: Data(json.utf8))
    #expect(map.entry("keys.qes")?.vaultChecked == false)
    #expect(map.entry("keys.qes")?.drillChecked == true)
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
    map.update(own) { $0.id = "keys.banks" }   // id правкой не меняется
    #expect(map.entry(own) != nil)
    map.setHidden(own, true)
    map.delete(own)
    #expect(map.entry(own) == nil && !map.hidden.contains(own))
    #expect(map.addOwn(question: "   ", group: .money) == nil)
    map.update("keys.unknown") { $0.location = "x" }
    #expect(map.entries.allSatisfy { $0.id != "keys.unknown" })
}

@Test func vaultStoresThisDeviceOnlyWithoutSyncAndErases() throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    #expect(try vault.load() == KeysMap())   // записи нет — пустая карта
    var map = KeysMap()
    map.update("keys.qes") { $0.location = "флешка в синій теці"; $0.inVault = true }
    try vault.save(map)
    map.confirm("keys.qes", .vault)
    try vault.save(map)   // второй раз — обновление той же записи
    #expect(try vault.load() == map)

    let (status, items) = keychainItems(vault)
    #expect(status == errSecSuccess && items.count == 1)
    #expect(items.first?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
    #expect((items.first?[kSecAttrSynchronizable as String] as? Bool ?? false) == false)

    eraseAndCheck(vault)
    #expect(try vault.load() == KeysMap())
}

/// Есть ли `needle` в значении настроек: строки, байты Data, массивы и словари (ключи тоже).
private func plistContains(_ v: Any, _ needle: String) -> Bool {
    switch v {
    case let s as String: s.contains(needle)
    case let d as Data: d.range(of: Data(needle.utf8)) != nil
    case let a as [Any]: a.contains { plistContains($0, needle) }
    case let m as [String: Any]: m.contains { $0.key.contains(needle) || plistContains($0.value, needle) }
    default: false
    }
}

/// Критерий приёмки Codex №3: после заполнения карты и добавления обычной книги ни текст, ни id, ни отметки карты не
/// появляются в collection.json, экспорте, CSV, общем PDF ковчега и Save Kit Summary. Выходы собираются штатной
/// подготовкой (`ArkState`, `PlanMarkdown.summary`) из синтетического состояния до и после заполнения карты.
@MainActor @Test func keysMapNeverLeaksIntoArkOutputsOrKitSummary() async throws {
    let suite = "keys-test-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let kit = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: kit) }
    let vault = testVault()
    defer { eraseAndCheck(vault) }

    // Обычная книга — синтетическое состояние ковчега в изолированном домене, в формате lists.* экрана.
    let book = OwnItems.make(title: "Мій щоденник", creator: "Я", year: 2001)
    defaults.set(OwnItems.encode(["books": [book]]), forKey: "lists.own")
    defaults.set(book.id, forKey: "lists.have")
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func outputs() throws -> [String: String] {
        let state = ArkState(defaults: defaults)
        #expect(ArkFiles.writeManifest(state.manifest, in: kit))
        let pdf = state.pdf(date: date)
        return ["collection.json": String(decoding: try Data(contentsOf: kit.appendingPathComponent("Digital Ark/collection.json")), as: UTF8.self),
                "export": String(decoding: state.manifest, as: UTF8.self),
                "CSV": String(decoding: state.csv, as: UTF8.self),
                "PDF": try #require(PDFDocument(data: pdf)?.string),
                "PDF bytes": String(decoding: pdf, as: UTF8.self),
                "Kit Summary": try #require(PlanMarkdown.summary(m, date: date))]
    }
    let before = try outputs()
    let domainBefore = defaults.persistentDomain(forName: suite) as NSDictionary?
    let appDomain = try #require(Bundle.main.bundleIdentifier)

    // Карта: текст, свой вопрос, флажки, «є», подтверждённые проверки, скрытая позиция — в Keychain.
    let place = "SENTINEL-синя-тека-7f3", question = "SENTINEL-де-ключ-від-дачі-7f3"
    var map = KeysMap()
    map.update("keys.apple-recovery") { $0.location = place; $0.inVault = true; $0.split = true; $0.have = true }
    map.confirm("keys.apple-recovery", .vault)
    map.confirm("keys.apple-recovery", .drill)
    let added = map.addOwn(question: question, group: .family)
    let own = try #require(added)
    map.update(own) { $0.location = place }
    map.setHidden("keys.banks", true)
    try vault.save(map)
    #expect(try vault.load() == map)

    let after = try outputs()
    #expect(after["PDF"] == before["PDF"] && after["CSV"] == before["CSV"] && after["export"] == before["export"]
        && after["collection.json"] == before["collection.json"] && after["Kit Summary"] == before["Kit Summary"])
    // Проверка не пустая: книга дошла до описи, CSV и PDF, план — до Summary.
    for name in ["collection.json", "export", "CSV"] { #expect(after[name]?.contains(book.id) == true || after[name]?.contains("Мій щоденник") == true, "\(name)") }
    #expect(after["CSV"]?.contains("\"Мій щоденник\"") == true)
    #expect(after["PDF"]?.contains("Мій щоденник") == true)
    guard case .success(let plan)? = m.plan, case .model(let model, _, _, _) = plan.model else { Issue.record("no plan"); return }
    #expect(after["Kit Summary"]?.contains(model.hfURL.absoluteString) == true)
    for (name, text) in after {
        for marker in [place, question, own, "SENTINEL", "keys.", "vaultChecked", "drillChecked", "inVault"] {
            #expect(!text.contains(marker), "\(marker) in \(name)")
        }
    }

    // Настройки: изолированный домен ковчега не изменился (ключи и типизированные значения, Data тоже); в домене
    // приложения нет ни меток карты (строки и байты Data), ни ключей «keys…».
    #expect(defaults.persistentDomain(forName: suite) as NSDictionary? == domainBefore)
    let app = UserDefaults.standard.persistentDomain(forName: appDomain) ?? [:]
    #expect(!plistContains(app, "SENTINEL") && !plistContains(app, own))
    #expect(!app.keys.contains { $0.lowercased().hasPrefix("keys") })
}
