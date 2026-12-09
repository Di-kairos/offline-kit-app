import Foundation
import Testing
import PDFKit
import Security
import KitCore
@testable import OfflineKit

/// Тот же `KeysVault`, что у приложения, но в тестовой службе Keychain и своя запись на каждый тест.
private func testVault() -> KeysVault { KeysVault(service: KeysVault.testService, account: UUID().uuidString) }

/// Рабочая запись («map» в рабочей службе) как есть: статус и байты — только для сравнения, наружу не выводятся.
private func productionRecord() -> (OSStatus, Data?) {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeysVault.service,
                            kSecAttrAccount as String: "map", kSecUseDataProtectionKeychain as String: true,
                            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var out: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &out)
    return (status, out as? Data)
}

/// Записи с этим account в Keychain, с любым значением синхронизации.
private func keychainItems(_ vault: KeysVault) -> (OSStatus, [[String: Any]]) {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: vault.service,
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

@Test func staleDraftCannotRestoreRemovedCheck() throws {
    var map = KeysMap()
    let id = "keys.crypto-wallet"
    map.update(id) { $0.location = "інструкція у довіреної особи"; $0.inVault = true; $0.split = true }
    map.confirm(id, .vault)
    map.confirm(id, .drill)
    let stale = try #require(map.entry(id))   // черновик с подтверждёнными отметками
    map.confirm(id, .vault, false)
    map.update(id) { $0 = stale }              // то же место и флажки — отметки из текущей записи
    #expect(map.entry(id)?.vaultChecked == false && map.entry(id)?.drillChecked == true)
}

@Test func decodingTruncatedLocationDropsChecks() throws {
    let long = String(repeating: "т", count: KeysMap.maxLength + 1)
    let json = #"{"entries":[{"id":"keys.qes","location":"\#(long)","inVault":true,"split":true,"have":false,"vaultChecked":true,"drillChecked":true}],"hidden":[]}"#
    let e = try #require(try JSONDecoder().decode(KeysMap.self, from: Data(json.utf8)).entry("keys.qes"))
    #expect(e.location.count == KeysMap.maxLength && !e.vaultChecked && !e.drillChecked)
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

/// Типизированный снимок домена настроек: сравнение `NSDictionary` видит и ключи, и значения, включая Data и Bool.
private func domain(_ name: String) -> NSDictionary { (UserDefaults.standard.persistentDomain(forName: name) ?? [:]) as NSDictionary }

/// Критерий приёмки Codex №3: после заполнения карты и добавления обычной книги ни текст, ни id, ни отметки карты не
/// появляются в collection.json, экспорте, CSV, общем PDF ковчега и Save Kit Summary. Карта — в `KeysVault.app` (в
/// тестовом хосте он указывает на тестовую запись); книга — штатным `ArkState.save` после карты; выходы — штатной
/// подготовкой (`ArkState`, `PlanMarkdown.summary`) с картой и после её стирания — должны совпасть байт в байт.
@MainActor @Test func keysMapNeverLeaksIntoArkOutputsOrKitSummary() async throws {
    // Сначала убедиться, что `.app` смотрит в тестовую службу, и только потом регистрировать стирание.
    let vault = KeysVault.app
    try #require(KeysVault.isTestHost && vault.service == KeysVault.testService && vault.service != KeysVault.service)
    let production = productionRecord()
    defer {
        eraseAndCheck(vault)
        let after = productionRecord()
        let untouched = after.0 == production.0 && after.1 == production.1
        #expect(untouched, "рабочая запись «Ключів» изменилась")
    }
    let suite = "keys-test-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let fm = FileManager.default
    let kit = fm.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)", isDirectory: true)
    let cache = fm.temporaryDirectory.appendingPathComponent("keys-catalog-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: kit); try? fm.removeItem(at: cache) }

    // Каталог — встроенный из бандла с пустым временным last-good, без сети: не зависит от Application Support хоста.
    let builtIn = try Data(contentsOf: try #require(Bundle.main.url(forResource: "catalog", withExtension: "json")))
    let catalogs = CatalogStore(directory: cache, builtIn: builtIn, fetch: { _ in throw URLError(.notConnectedToInternet) })
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: catalogs, defaults: defaults)
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    // Карта: текст, свой вопрос, флажки, «є», подтверждённые проверки, скрытая позиция.
    let place = "SENTINEL-синя-тека-7f3", question = "SENTINEL-де-ключ-від-дачі-7f3"
    var map = KeysMap()
    map.update("keys.apple-recovery") { $0.location = place; $0.inVault = true; $0.split = true; $0.have = true }
    map.confirm("keys.apple-recovery", .vault)
    map.confirm("keys.apple-recovery", .drill)
    let added = map.addOwn(question: question, group: .family)
    let own = try #require(added)
    map.update(own) { $0.location = place }
    map.setHidden("keys.banks", true)

    // Домен настроек приложения — типизированно до и после записи карты: ни ключа, ни значения не прибавилось.
    let appDomain = try #require(Bundle.main.bundleIdentifier)
    let appBefore = domain(appDomain)
    try vault.save(map)
    let domainUnchanged = domain(appDomain) == appBefore   // в отчёт — только Bool, не снимки настроек
    #expect(domainUnchanged)
    #expect(try vault.load() == map)

    // Обычная книга — после карты, штатным путём экрана.
    let book = OwnItems.make(title: "Мій щоденник", creator: "Я", year: 2001)
    ArkState.save(book, replacing: book.id, in: MediaList.books.rawValue, defaults: defaults)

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
    let withMap = try outputs()

    // Проверка не пустая: книга дошла до описи, CSV и PDF, план — до Summary.
    for name in ["collection.json", "export"] { #expect(withMap[name]?.contains(book.id) == true, "\(name)") }
    #expect(withMap["CSV"]?.contains("\"Мій щоденник\"") == true)
    #expect(withMap["PDF"]?.contains("Мій щоденник") == true)
    guard case .success(let plan)? = m.plan, case .model(let model, _, _, _) = plan.model else { Issue.record("no plan"); return }
    #expect(withMap["Kit Summary"]?.contains(model.hfURL.absoluteString) == true)
    for (name, text) in withMap {
        for marker in [place, question, own, "SENTINEL", "keys.", "vaultChecked", "drillChecked", "inVault"] {
            #expect(!text.contains(marker), "\(marker) in \(name)")
        }
    }

    // Без карты выходы те же: экспорт ничего не берёт из Keychain.
    eraseAndCheck(vault)
    let withoutMap = try outputs()
    for name in ["collection.json", "export", "CSV", "PDF", "Kit Summary"] {
        #expect(withMap[name] == withoutMap[name], "\(name)")
    }
}
