import AppKit
import Foundation
import Testing
import PDFKit
import Security
import SwiftUI
import KitCore
@testable import OfflineKit

/// Тот же `KeysVault`, что у приложения, но в тестовой службе Keychain и своя запись на каждый тест.
private func testVault() -> KeysVault { KeysVault(service: KeysVault.testService, account: UUID().uuidString) }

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
    #expect(checks() == (true, true))

    for flip in [{ (e: inout KeyEntry) in e.location = "Vault на диску Ark" },
                 { (e: inout KeyEntry) in e.inVault.toggle() }, { (e: inout KeyEntry) in e.split.toggle() }] {
        map.update(id) { $0.inVault = true; $0.split = true }
        confirmBoth()
        map.update(id, flip)
        #expect(checks() == (false, false))
    }
    #expect(map.entry(id)?.have == true)   // «є» = заполненное «де»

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

/// Pack 2.3: «є» вычисляется из «де»; старое поле `have` из Keychain читается без ошибки и не пишется обратно.
@Test func haveFollowsLocationAndOldHaveFieldIsIgnored() throws {
    let json = #"{"entries":[{"id":"keys.car","location":"","inVault":false,"split":false,"have":true,"vaultChecked":false,"drillChecked":false},{"id":"keys.qes","location":"тека","inVault":false,"split":false,"have":false,"vaultChecked":false,"drillChecked":false}],"hidden":[]}"#
    let map = try JSONDecoder().decode(KeysMap.self, from: Data(json.utf8))
    #expect(map.entry("keys.car")?.have == false && map.entry("keys.qes")?.have == true)
    #expect(!String(decoding: try JSONEncoder().encode(map), as: UTF8.self).contains("\"have\""))
    var m = KeysMap()
    m.update("keys.car") { $0.location = "   " }
    #expect(m.entry("keys.car")?.have == false)   // одни пробелы — не место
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
    // Вставка в две строки — одна строка: перенос внутри вопроса ломал отступ на печати.
    let twoLines = map.addOwn(question: "Де ключ\n\n  від   дачі?\r\n", group: .family)
    let pasted = try #require(twoLines)
    #expect(map.entry(pasted)?.question == "Де ключ від   дачі?")   // пробелы внутри строки целы
    #expect(map.addOwn(question: " \n ", group: .money) == nil)
    // Запись со старым переносом из связки читается уже одной строкой.
    let old = Data(#"{"entries":[{"id":"keys.own.x","question":"Де\nфайл «Акт  2026.pdf»?","group":"family","location":"","inVault":false,"split":false,"vaultChecked":false,"drillChecked":false}],"hidden":[]}"#.utf8)
    #expect(try JSONDecoder().decode(KeysMap.self, from: old).entry("keys.own.x")?.question == "Де файл «Акт  2026.pdf»?")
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
    defer { eraseAndCheck(vault) }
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
    map.update("keys.apple-recovery") { $0.location = place; $0.inVault = true; $0.split = true }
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

// MARK: - Раздел «Ключі»: замок

/// Причины закрыться — те же имена, что слушает приложение, но через локальный центр: системным событием (ложная
/// блокировка для других приложений) тест не шлёт.
@MainActor private func localSources() -> (NotificationCenter, [(NotificationCenter, Notification.Name)]) {
    let center = NotificationCenter()
    return (center, KeysModel.lockNotifications.map { (center, $0.1) })
}

@MainActor @Test func lockSourcesCoverHideMinimizeResignSleepAndScreenLock() {
    let names = Set(KeysModel.lockNotifications.map(\.1))
    #expect(names == [NSApplication.didResignActiveNotification, NSApplication.willHideNotification,
                      NSWindow.willMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWorkspace.willSleepNotification,
                      NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                      Notification.Name("com.apple.screenIsLocked")])
}

@MainActor @Test func mapShowsOnlyAfterOwnerCheckAndClosesOnLockNotifications() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    var saved = KeysMap()
    saved.update("keys.car") { $0.location = "бардачок" }
    try vault.save(saved)
    let (center, sources) = localSources()

    let refused = KeysModel(vault: vault, authenticate: { _ in false }, canShow: { _ in true }, sources: sources)
    await refused.unlock()
    #expect(refused.map == nil)

    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: sources)
    for (_, name) in sources where name != NSWindow.didDeminiaturizeNotification {
        await keys.unlock()
        #expect(keys.map == saved)
        center.post(name: name, object: nil)
        #expect(keys.map == nil, "\(name.rawValue)")
    }
    await keys.unlock()
    keys.lock()   // уход из раздела
    #expect(keys.map == nil)
}

@MainActor @Test func ownerCheckDialogTakingFocusDoesNotCancelUnlock() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let (center, sources) = localSources()
    let keys = KeysModel(vault: vault, authenticate: { _ in
        center.post(name: NSApplication.didResignActiveNotification, object: nil)   // окно Touch ID забрало фокус
        return true
    }, canShow: { _ in true }, sources: sources)
    await keys.unlock()
    #expect(keys.map == KeysMap())
}

/// Настоящее окно-владелец для веток AppKit (печать, ⌘M, фокус). Показывается на время теста.
@MainActor private func ownerWindow() -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled, .closable, .miniaturizable],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSView(frame: w.contentLayoutRect)
    w.orderFront(nil)
    return w
}

@MainActor private func spin(until done: () -> Bool) async {
    for _ in 0..<60 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
}

/// Реальная ветка `print()`: панель этой операции на окне-владельце; закрытие карты снимает её и стирает лист;
/// снова печатать — только после нового открытия.
@MainActor @Test func lockDismissesThisPrintPanelAndWipesSheet() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    var saved = KeysMap()
    saved.update("keys.car") { $0.location = "бардачок-друк" }
    try vault.save(saved)
    let window = ownerWindow()
    defer { window.close() }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    keys.window = window
    await keys.print()
    #expect(keys.printing == nil && window.attachedSheet == nil)   // закрыта — печатать нечего
    await keys.unlock()
    await keys.print()
    let op = try #require(keys.printing)
    let sheet = try #require(op.view as? NSTextView)
    #expect(sheet.string.contains("бардачок-друк"))
    await spin { window.attachedSheet != nil }
    #expect(window.attachedSheet != nil)
    keys.lock()
    await spin { window.attachedSheet == nil }
    #expect(window.attachedSheet == nil)
    #expect(sheet.string.isEmpty && keys.printing == nil)
    await keys.print()
    #expect(keys.printing == nil)   // после закрытия — только через новое открытие
}

/// Отмена в самой панели (как кнопка «Скасувати»): обработчик завершения стирает лист и отпускает операцию.
@MainActor @Test func cancelledPrintReleasesSheetAndReferences() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    var saved = KeysMap()
    saved.update("keys.car") { $0.location = "бардачок-друк" }
    try vault.save(saved)
    let window = ownerWindow()
    defer { window.close() }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    keys.window = window
    await keys.unlock()
    await keys.print()
    let sheet = try #require(keys.printing?.view as? NSTextView)
    await spin { window.attachedSheet != nil }
    let panel = try #require(window.attachedSheet)
    window.endSheet(panel, returnCode: .cancel)
    await spin { keys.printing == nil }
    #expect(keys.printing == nil && sheet.string.isEmpty)
    #expect(keys.map != nil)   // отмена печати карту не закрывает
}

/// ⌘M: событие от настоящего окна-владельца закрывает карту и синхронно накрывает окно заслонкой; разворот — снимает.
@MainActor @Test func miniaturizeCoversOwnerWindowUntilRestored() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let window = ownerWindow()
    defer { window.close() }
    let (center, sources) = localSources()
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: sources)
    keys.window = window
    await keys.unlock()
    center.post(name: NSWindow.willMiniaturizeNotification, object: window)
    #expect(keys.map == nil)
    let cover = try #require(keys.cover)
    #expect(cover.superview === window.contentView && window.contentView?.subviews.last === cover)
    center.post(name: NSWindow.didDeminiaturizeNotification, object: window)
    #expect(keys.cover == nil && cover.superview == nil)
}

/// Закрытие завершает редактирование в окне-владельце, даже если ключевого окна нет (приложение неактивно).
@MainActor @Test func lockEndsEditingInOwnerWindow() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let window = ownerWindow()
    defer { window.close() }
    let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 200, height: 24))
    window.contentView?.addSubview(field)
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    keys.window = window
    await keys.unlock()
    window.makeFirstResponder(field)
    #expect(window.firstResponder !== window)
    keys.lock()
    #expect(window.firstResponder === window)
}

/// Touch ID успешен, но приложение уже неактивно или окно скрыто — карта не открывается; вернулось — открывается.
@MainActor @Test func unlockWaitsForActiveVisibleWindow() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let inactive = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in false }, sources: localSources().1)
    await inactive.unlock()
    #expect(inactive.map == nil)

    var active = false
    let keys = KeysModel(vault: vault, authenticate: { _ in
        Task { try? await Task.sleep(for: .milliseconds(200)); active = true }   // окно Touch ID уходит
        return true
    }, canShow: { _ in active }, sources: localSources().1)
    await keys.unlock()
    #expect(keys.map == KeysMap())
    #expect(KeysModel.appCanShow(nil) == false)   // без окна-владельца не показываем
}

@MainActor @Test func lockDuringOwnerCheckKeepsMapClosed() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    var model: KeysModel?
    model = KeysModel(vault: vault, authenticate: { _ in model?.lock(); return true }, canShow: { _ in true }, sources: localSources().1)   // экран заблокировали, пока шёл Touch ID
    await model?.unlock()
    #expect(model?.map == nil)
}

@MainActor @Test func unreadableMapIsNeitherShownNorOverwritten() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let junk = Data("not a map".utf8)
    let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: vault.service,
                              kSecAttrAccount as String: vault.account, kSecUseDataProtectionKeychain as String: true,
                              kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly, kSecValueData as String: junk]
    #expect(SecItemAdd(add as CFDictionary, nil) == errSecSuccess)
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    #expect(keys.map == nil && keys.failure != nil)
    keys.edit { $0.update("keys.car") { $0.location = "x" } }   // закрытую карту правка не трогает
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: vault.service,
                            kSecAttrAccount as String: vault.account, kSecUseDataProtectionKeychain as String: true,
                            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var out: CFTypeRef?
    #expect(SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess)
    #expect(out as? Data == junk)
}

@MainActor @Test func editSavesToKeychainBeforeShowing() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    keys.edit { $0.update("keys.car") { $0.location = "бардачок"; $0.inVault = true } }
    keys.edit { $0.confirm("keys.car", .vault) }
    #expect(try vault.load() == keys.map)
    #expect(keys.map?.entry("keys.car")?.vaultChecked == true)
}

// MARK: - Печать

@MainActor @Test func printSheetHasDocumentLineAndSkipsHiddenEntries() throws {
    var map = KeysMap()
    map.update("keys.car") { $0.location = "бардачок"; $0.inVault = true }
    map.update("keys.banks") { $0.location = "ПРИХОВАНЕ-місце" }
    map.setHidden("keys.banks", true)
    let added = map.addOwn(question: "Де ключ від дачі?", group: .family)
    let own = try #require(added)
    map.update(own) { $0.location = "сарай" }
    let text = KeysPrint.text(map, date: Date(timeIntervalSince1970: 1_800_000_000)).string
    #expect(text.contains(String(localized: "A note of where the keys are kept. Keep it like a document.")))
    #expect(text.contains("бардачок") && text.contains("Де ключ від дачі?"))
    #expect(text.contains(String(localized: "In a protected vault file on a disk")))
    #expect(text.contains("☑ " + KeysTemplate.items.first { $0.id == "keys.car" }!.question))   // заполнено — ☑
    #expect(!text.contains(KeysTemplate.items.first { $0.id == "keys.qes" }!.question))         // «заповнені» — без пустых
    #expect(KeysPrint.filledCount(map) == 2)   // car + своя дача; скрытая banks не считается

    // Пустой бланк: все не скрытые вопросы с ☐ и линией, без мест и флажков.
    let blank = KeysPrint.text(map, date: .now, mode: .blank).string
    #expect(blank.contains("☐ " + KeysTemplate.items.first { $0.id == "keys.qes" }!.question))
    #expect(blank.contains("☐ " + KeysTemplate.items.first { $0.id == "keys.car" }!.question))
    #expect(!blank.contains("бардачок") && !blank.contains("☑") && !blank.contains(String(localized: "In a protected vault file on a disk")))
    #expect(!blank.contains(KeysTemplate.items.first { $0.id == "keys.banks" }!.question))
    #expect(!text.contains("ПРИХОВАНЕ-місце"))
    #expect(!text.contains(KeysTemplate.items.first { $0.id == "keys.banks" }!.question))
}

/// Печать — только системный диалог: задание в очередь принтера, пути сохранения у операции нет — файл может появиться,
/// только если человек сам выберет «Зберегти як PDF» и место. (Папку «Завантаження» песочница читать не даёт — её
/// содержимое тест не сравнивает.)
@MainActor @Test func printGoesThroughSystemDialogWithoutFile() throws {
    var map = KeysMap()
    map.update("keys.car") { $0.location = "бардачок" }
    let op = KeysPrint.operation(map, date: .now)
    #expect(op.showsPrintPanel)
    #expect(op.printInfo.jobDisposition == .spool)
    #expect(!op.printInfo.isVerticallyCentered)
    #expect(op.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] == nil)
    let pdf = op.view?.dataWithPDF(inside: op.view?.bounds ?? .zero) ?? Data()   // лист собирается в памяти
    #expect(!pdf.isEmpty)
}

// MARK: - Снимки строки для ревью (только по KEYS_SNAPSHOTS=1, иначе тест пропускается)

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["KEYS_SNAPSHOTS"] != nil))
func keysRowSnapshots() throws {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keys-snapshots", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func q(_ id: String) -> String { KeysTemplate.items.first { $0.id == id }!.question }
    func row(_ id: String, location: String = "", vault: Bool = false, open: Bool = false) -> KeysRow {
        var e = KeyEntry(id: id); e.location = location; e.inVault = vault
        return KeysRow(question: q(id), entry: e, hidden: false, own: false, open: open, draft: .constant(location),
                       inVault: .constant(vault), split: .constant(false), vaultChecked: .constant(false),
                       drillChecked: .constant(false), onToggle: {}, onSave: { .saved }, onHide: {}, onDelete: {})
    }
    func shot(_ name: String, _ content: some View) throws {
        let host = NSHostingView(rootView: content.frame(width: 640, alignment: .leading).padding(24).background(Theme.bgBase).tint(Theme.accent))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 688, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent(name))
    }
    try shot("0-first-screen.png", KeysView().frame(height: 560))
    try shot("1-collapsed.png", PageSection(verbatimLabel: Text(KeysGroup.documents.title)) {
        row("keys.id-documents", location: "у синій папці в шафі, верхня полиця, разом зі свідоцтвами")
        row("keys.certificates")
        row("keys.property", location: "у нотаріуса на Хрещатику")
    })
    try shot("2-open.png", PageSection(verbatimLabel: Text(KeysGroup.devices.title)) {
        row("keys.filevault", location: "папір у сейфі вдома", open: true)
        row("keys.data-backup")
    })
    try shot("3-open-more.png", PageSection(verbatimLabel: Text(KeysGroup.devices.title)) {
        row("keys.filevault", location: "флешка в сейфі вдома", vault: true, open: true)
    })
    print("KEYS_SNAPSHOTS:", dir.path)
}

// MARK: - Pack 2.4

/// Хранилище, которое читает, но не может записать (как Keychain с ошибкой).
private struct FailingStore: KeysStore {
    var map = KeysMap()
    func load() throws(KeysVault.Failure) -> KeysMap { map }
    func save(_ map: KeysMap) throws(KeysVault.Failure) { throw KeysVault.Failure(status: errSecIO) }
}

/// Codex high: «Збережено» — только после успешной записи. Ошибка — карта на экране прежняя, edit сообщает false,
/// текст ошибки про «цей комп'ютер».
@MainActor @Test func failedSaveKeepsMapAndReportsFailure() async throws {
    var stored = KeysMap()
    stored.update("keys.car") { $0.location = "бардачок" }
    let keys = KeysModel(vault: FailingStore(map: stored), authenticate: { _ in true }, canShow: { _ in true },
                         sources: localSources().1)
    await keys.unlock()
    #expect(keys.map == stored)
    let ok = keys.edit { $0.update("keys.car") { $0.location = "гараж" } }
    #expect(!ok)
    #expect(keys.map?.entry("keys.car")?.location == "бардачок")
    #expect(keys.failure == String(localized: "Couldn't save on this computer. Try again."))
    #expect(keys.edit { _ in })   // без изменений — запись не нужна, успех
}

@MainActor @Test func switchingAppsClosesNoteWithReasonAndReopenClearsIt() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let (center, sources) = localSources()
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: sources)
    center.post(name: NSApplication.didResignActiveNotification, object: nil)
    #expect(!keys.closedBySwitch)   // закрытую пам'ятку переключение не «закрывает»
    await keys.unlock()
    center.post(name: NSApplication.didResignActiveNotification, object: nil)
    #expect(keys.map == nil && keys.closedBySwitch)
    await keys.unlock()
    #expect(keys.map != nil && !keys.closedBySwitch)
    center.post(name: NSApplication.willHideNotification, object: nil)
    #expect(keys.closedBySwitch)
    await keys.unlock()
    center.post(name: NSWorkspace.willSleepNotification, object: nil)
    #expect(keys.map == nil && !keys.closedBySwitch)   // сон — не переключение
    await keys.unlock()
    keys.lock()                                         // «Закрити пам'ятку» сама
    #expect(!keys.closedBySwitch)
}

@Test func groupsGoFromFamilyToDevices() {
    #expect(KeysGroup.allCases == [.family, .documents, .money, .health, .accounts, .devices])
}

/// Codex high: черновик — часть открытого сеанса; закрытие стирает его синхронно.
@MainActor @Test func lockWipesDraft() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    keys.beginEditing("keys.car")
    keys.setDraft("гараж, полиця зліва")
    #expect(keys.draft?.text == "гараж, полиця зліва")
    keys.lock()
    #expect(keys.draft == nil)
    keys.setDraft("після закриття")   // закрытая пам'ятка черновик не заводит
    #expect(keys.draft == nil)
}

/// Codex high: «де» длиннее предела не обрезается молча и не даёт «Збережено»; черновик целиком на месте.
@MainActor @Test func tooLongLocationIsRejectedBeforeSaving() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    let long = String(repeating: "т", count: KeysMap.maxLength + 1)
    keys.beginEditing("keys.car")
    keys.setDraft(long)
    #expect(keys.saveDraft() == .tooLong)
    #expect(keys.draft?.text == long)
    let stored = try vault.load()
    #expect(keys.map?.entry("keys.car")?.location == "" && stored == KeysMap())
    keys.setDraft(String(long.dropLast()))
    #expect(keys.saveDraft() == .saved)
    #expect(keys.draft == nil && keys.map?.entry("keys.car")?.location.count == KeysMap.maxLength)
}

/// Запись не удалась — `.failed`, черновик цел, на экране прежнее.
@MainActor @Test func failedDraftSaveKeepsDraft() async throws {
    let keys = KeysModel(vault: FailingStore(), authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    keys.beginEditing("keys.car")
    keys.setDraft("гараж")
    #expect(keys.saveDraft() == .failed)
    #expect(keys.draft?.text == "гараж" && keys.map?.entry("keys.car")?.location == "")
}

/// Codex: «Збережено» — отдельный индикатор; закрытие снимает его и отменяет таймер; таймер гасит только свой флаг.
@MainActor @Test func savedIndicatorIsShownAfterSaveAndCancelledByLock() async throws {
    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let keys = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    keys.beginEditing("keys.car")
    keys.setDraft("гараж")
    #expect(keys.saveDraft() == .saved)
    #expect(keys.saved.id == "keys.car")
    keys.lock()
    #expect(keys.saved.id == nil && keys.draft == nil)

    let indicator = SavedIndicator()
    indicator.show("a", for: .milliseconds(100))
    try await Task.sleep(for: .milliseconds(400))
    #expect(indicator.id == nil)   // таймер истёк
    indicator.show("b", for: .milliseconds(100))
    indicator.cancel()
    indicator.show("c", for: .seconds(10))
    try await Task.sleep(for: .milliseconds(300))
    #expect(indicator.id == "c")   // отменённый таймер «b» не гасит новый показ
    indicator.cancel()
    #expect(indicator.id == nil)
}

// MARK: - Ревью: запись, индикатор, свои позиции

/// Хранилище-проба: `onSave` видит модель в момент записи; false — запись не удалась.
private struct ProbeStore: KeysStore {
    let onSave: @MainActor (KeysMap) -> Bool
    func load() throws(KeysVault.Failure) -> KeysMap { KeysMap() }
    func save(_ map: KeysMap) throws(KeysVault.Failure) {
        guard MainActor.assumeIsolated({ onSave(map) }) else { throw KeysVault.Failure(status: errSecIO) }
    }
}

@MainActor private final class Box<T> { var value: T; init(_ value: T) { self.value = value } }

/// Порядок: во время записи в Keychain на экране ещё прежнее, новое — только после успешной записи.
@MainActor @Test func editShowsNewValueOnlyAfterStoreSaved() async throws {
    let model = Box<KeysModel?>(nil)
    let during = Box<String?>(nil)
    let keys = KeysModel(vault: ProbeStore { next in
        during.value = model.value?.map?.entry("keys.car")?.location
        #expect(next.entry("keys.car")?.location == "бардачок")
        return true
    }, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    model.value = keys
    defer { model.value = nil }   // без цикла Box → модель → хранилище → Box
    await keys.unlock()
    #expect(keys.edit { $0.update("keys.car") { $0.location = "бардачок" } })
    #expect(during.value == "")   // в момент записи — прежнее (пустое)
    #expect(keys.map?.entry("keys.car")?.location == "бардачок")
}

/// Успех → строку раскрыли снова → запись упала: прежнее «Збережено» не горит рядом с ошибкой, черновик цел.
/// Сворачивание после успеха (`beginEditing(nil)`) индикатор не гасит.
@MainActor @Test func reopeningRowClearsStaleSavedIndicator() async throws {
    let fail = Box(false)
    let keys = KeysModel(vault: ProbeStore { _ in !fail.value }, authenticate: { _ in true }, canShow: { _ in true },
                         sources: localSources().1)
    await keys.unlock()
    keys.beginEditing("keys.car")
    keys.setDraft("гараж")
    #expect(keys.saveDraft() == .saved)
    keys.beginEditing(nil)   // вью сворачивает строку после успеха
    #expect(keys.saved.id == "keys.car")
    keys.beginEditing("keys.car")
    #expect(keys.saved.id == nil)   // гаснет уже при раскрытии
    fail.value = true
    keys.setDraft("підвал")
    #expect(keys.saveDraft() == .failed)
    #expect(keys.saved.id == nil && keys.draft?.text == "підвал")
}

/// Ошибка записи флажка, затем «Зберегти» без изменений — «Збережено» без висящей ошибки.
@MainActor @Test func savedClearsEarlierWriteFailure() async throws {
    let fail = Box(false)
    let keys = KeysModel(vault: ProbeStore { _ in !fail.value }, authenticate: { _ in true }, canShow: { _ in true },
                         sources: localSources().1)
    await keys.unlock()
    #expect(keys.edit { $0.update("keys.car") { $0.location = "гараж" } })
    fail.value = true
    keys.beginEditing("keys.car")
    #expect(!keys.edit { $0.update("keys.car") { $0.inVault = true } })
    #expect(keys.failure != nil)
    #expect(keys.saveDraft() == .saved)
    #expect(keys.failure == nil)
}

/// Вопрос ровно `maxLength` — целиком; при `maxOwn` своих позиций новая не добавляется и карта не меняется.
@Test func ownQuestionAtMaxLengthIsKeptAndLimitStopsAdding() throws {
    var map = KeysMap()
    let full = String(repeating: "д", count: KeysMap.maxLength)
    let added = map.addOwn(question: full, group: .family)
    let id = try #require(added)
    #expect(map.entry(id)?.question == full)
    #expect(map.addOwn(question: full + "д", group: .family) == nil)   // на символ длиннее — не обрезаем, не берём
    #expect(map.addOwn(question: "  " + full + "  ", group: .family) != nil)   // пробелы по краям в длину не идут
    for _ in 2..<KeysMap.maxOwn { #expect(map.addOwn(question: "Де?", group: .money) != nil) }
    #expect(map.entries.filter { $0.question != nil }.count == KeysMap.maxOwn)
    #expect(!map.canAddOwn)
    let before = map
    #expect(map.addOwn(question: "Де ще?", group: .money) == nil)
    #expect(map == before)
}

/// Своя позиция через модель: запись упала — id нет (строку не раскрываем), раскрытая строка и черновик целы.
@MainActor @Test func failedAddOwnKeepsOpenRowAndDraft() async throws {
    let keys = KeysModel(vault: FailingStore(), authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await keys.unlock()
    keys.beginEditing("keys.car")
    keys.setDraft("гараж")
    #expect(keys.addOwn(question: "Де ключ від дачі?", group: .family) == nil)
    #expect(keys.failure != nil)   // запись пробовали, а не отказали заранее
    #expect(keys.draft == KeysModel.Draft(id: "keys.car", text: "гараж") && keys.map == KeysMap())

    let vault = testVault()
    defer { eraseAndCheck(vault) }
    let ok = KeysModel(vault: vault, authenticate: { _ in true }, canShow: { _ in true }, sources: localSources().1)
    await ok.unlock()
    ok.beginEditing("keys.car")   // при раскрытой строке добавление работает
    let id = try #require(ok.addOwn(question: "Де ключ від дачі?", group: .family))
    #expect(ok.addOwn(question: "   ", group: .family) == nil)
    #expect(try vault.load().entry(id)?.question == "Де ключ від дачі?")
}
