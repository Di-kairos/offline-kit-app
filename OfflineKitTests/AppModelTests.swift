import Foundation
import Testing
@testable import OfflineKit
import KitCore

struct FakeScanner: HardwareScanning {
    var hardware: HardwareProfile?
    func scanHardware() throws(HardwareScanError) -> HardwareProfile {
        guard let hardware else { throw .missingRequired(field: "memory") }
        return hardware
    }
    func volume(at url: URL) throws(HardwareScanError) -> VolumeInfo {
        VolumeInfo(uuid: "sys", name: "Macintosh HD", totalBytes: 1000 * .gigabyte,
                   availableBytes: 400 * .gigabyte, maxFileSizeBytes: .max, isSystem: true)
    }
}

/// Свои UserDefaults на тест: запомненное место не утекает между тестами и в приложение.
func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "test-\(UUID().uuidString)")! }

struct NoFolders: FolderAccessStoring {
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess { throw .noBookmark }
}

@MainActor @Test func scannedMacUsesSystemVolumeAndDefaultBudget() {
    let m = AppModel(scanner: FakeScanner(hardware: HardwareProfile(memoryBytes: 64 << 30, arch: .arm64)),
                     folders: NoFolders(), defaults: freshDefaults())
    m.load()
    #expect(!m.isManual)
    #expect(m.hardware.memoryBytes == 64 << 30)
    #expect(m.archiveVolume?.name == "Macintosh HD")
    #expect(m.budget == 250 * .gigabyte)   // 400 − max(50, 15 % от 1000)
    #expect(m.diskProblem == nil)
}

@MainActor @Test func failedScanFallsBackToManualInput() {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders())
    m.load()
    #expect(m.needsSpecs && !m.isManual)   // характеристики руками, а загрузки — на этот Mac (юзабилити S08)
    #expect(m.archiveVolume?.name == "Macintosh HD")
    m.manual = .init(memoryGB: 32, arch: .arm64, freeGB: 300)
    #expect(m.hardware.memoryBytes == 32 << 30)
    #expect(m.hardware.isManual)
    m.planForOther = true
    m.resetBudget()
    #expect(m.budget == 250 * .gigabyte)   // другой компьютер: 300 − 50
}

/// Каталог из бандла приложения; сеть в тестах не трогаем.
func offlineCatalogs() -> CatalogStore {
    AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
}

@MainActor @Test func planFromBundledCatalogForManual24GB() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.language = "ukr"
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    let plan = try #require(try m.plan?.get())
    guard case .model(let model, .included, _, _) = plan.model else { Issue.record("no model: \(plan.model)"); return }
    #expect(model.minMemoryBytes <= 24 << 30)
    #expect(model.title != nil)
    #expect(plan.archives.first?.entry.category == .medicine)
    #expect(plan.archives.first?.status == .included)
}

@MainActor @Test func uncheckingArchiveExcludesItAndCheckingBringsItBack() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    let first = try #require(try m.plan?.get().archives.first)
    m.toggle(first)
    #expect(try m.plan?.get().archives.first?.status == .excludedByUser)
    m.toggle(try #require(try m.plan?.get().archives.first))
    #expect(try m.plan?.get().archives.first?.status == .included)
}

/// D-032: после ручной правки в наборе ровно отмеченное — снятая галочка не подставляет другой архив.
@MainActor @Test func uncheckingArchiveDoesNotPullInAnother() async throws {
    let suite = "test.uncheckingArchiveDoesNotPullInAnother"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs(), defaults: defaults)
    m.load()
    m.manual = .init(memoryGB: 8, arch: .arm64, freeGB: 300)
    await m.loadCatalog()
    m.budget = 5 * .gigabyte
    let rows = { try #require(try m.plan?.get().archives) }
    let included = { try rows().filter { $0.status == .included }.map(\.entry.id) }
    let before = try included()
    try #require(before.count > 2)
    #expect(try rows().contains { $0.status == .doesNotFit })
    let first = try #require(try rows().first { $0.status == .included })
    m.toggle(first)
    #expect(try included() == Array(before.dropFirst()))
    let second = try #require(try rows().first { $0.status == .included })
    m.toggle(second)
    m.toggle(try #require(try rows().first { $0.entry.id == second.entry.id }))   // вернули вторую — первая снята
    #expect(try included() == Array(before.dropFirst()))
    m.budget = 50 * .gigabyte                                                      // больше места — ничего не добавилось
    #expect(try included() == Array(before.dropFirst()))
    m.toggle(try #require(try rows().first { $0.entry.id == first.entry.id }))
    #expect(try included() == before)
    // Места стало мало: отмеченный архив «не влезает», но галочка стоит и снимается — потом он сам не вернётся.
    m.budget = 1 * .gigabyte
    let stuck = try #require(try rows().first { $0.status == .doesNotFit && m.isTicked($0) })
    m.useLighter(try #require(try rows().first { $0.status != .included && !m.isTicked($0) }))   // у неотмеченного — ничего
    #expect(try rows().filter { m.isTicked($0) }.count == before.count)
    m.toggle(stuck)
    let after = try #require(try rows().first { $0.entry.name == stuck.entry.name })
    #expect(!m.isTicked(after))
    m.budget = 5 * .gigabyte
    #expect(try included() == before.filter { $0 != stuck.entry.id })
}

@MainActor @Test func downloadButtonQueuesEveryIncludedArchive() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    let included = try #require(try m.plan?.get().archives.filter { $0.status == .included })
    #expect(included.count > 1)
    #expect(m.archivesToDownload.map(\.id) == included.map(\.entry.id))
}

@MainActor @Test func budgetIsRememberedPerVolume() {
    let defaults = freshDefaults()
    let hw = HardwareProfile(memoryBytes: 64 << 30, arch: .arm64)
    let first = AppModel(scanner: FakeScanner(hardware: hw), folders: NoFolders(), defaults: defaults)
    first.load()
    first.budget = 320 * .gigabyte   // больше свободных 400 − запас: в бюджете уже скачанные архивы
    let again = AppModel(scanner: FakeScanner(hardware: hw), folders: NoFolders(), defaults: defaults)
    again.load()
    #expect(again.budget == 320 * .gigabyte)
    again.planForOther = true
    again.manual = .init(memoryGB: 16, arch: .arm64, freeGB: 300)
    again.resetBudget()
    #expect(again.budget == 250 * .gigabyte)   // другой компьютер — не запоминается
}

/// D-012: русских архивов в каталоге нет.
@Test func bundledCatalogHasNoRussianArchives() async {
    let (catalog, _) = await offlineCatalogs().load()
    #expect(!catalog.kiwix.isEmpty)
    #expect(!catalog.kiwix.contains { $0.language == "rus" })
}

/// D-011: режим выбора модели запоминается между запусками; пропавшая из каталога модель — автоподбор с пометкой.
@MainActor @Test func modelChoiceIsRememberedAndVanishedModelIsFlagged() async throws {
    let defaults = freshDefaults()
    let hw = HardwareProfile(memoryBytes: 64 << 30, arch: .arm64)
    let first = AppModel(scanner: FakeScanner(hardware: hw), folders: NoFolders(), catalogs: offlineCatalogs(), defaults: defaults)
    first.load()
    await first.loadCatalog()
    first.modelMode = .none
    let again = AppModel(scanner: FakeScanner(hardware: hw), folders: NoFolders(), catalogs: offlineCatalogs(), defaults: defaults)
    again.load()
    await again.loadCatalog()
    #expect(again.modelMode == .none && !again.planHasModel)
    again.modelMode = .pick
    let picked = try #require(again.overrides.modelID)
    #expect(again.modelChoices.contains { $0.id == picked })
    again.overrides.modelID = "gone-model"
    #expect(again.modelChoiceMissing && again.modelMode == .auto)
    again.modelMode = .auto
    #expect(!again.modelChoiceMissing && again.overrides.modelID == nil)
}

/// D-011: конкретная модель переживает перезапуск; выбор для другого компьютера не трогает выбор этого Mac.
@MainActor @Test func pickedModelSurvivesRestartAndOtherComputerHasOwnChoice() async throws {
    let defaults = freshDefaults()
    let hw = HardwareProfile(memoryBytes: 64 << 30, arch: .arm64)
    func make() async -> AppModel {
        let m = AppModel(scanner: FakeScanner(hardware: hw), folders: NoFolders(), catalogs: offlineCatalogs(), defaults: defaults)
        m.load()
        await m.loadCatalog()
        return m
    }
    let first = await make()
    first.modelMode = .pick
    let id = try #require(first.modelChoices.last?.id)
    first.overrides.modelID = id
    first.planForOther = true
    #expect(first.modelMode == .auto)            // у другого компьютера выбор свой, пока пустой
    first.modelMode = .none
    first.planForOther = false
    #expect(first.overrides.modelID == id && !first.overrides.noModel)
    let again = await make()
    #expect(again.overrides.modelID == id && !again.overrides.noModel)
    again.planForOther = true
    #expect(again.overrides.noModel)             // «Без модели» для чужого Mac тоже запомнился отдельно
}

// Без своей таблицы строк язык молча падает в development region (uk): английская система видела украинский
// интерфейс, а шаблон «Ключів» и Localized.current при этом честно брали en.
@Test func everyInterfaceLanguageHasItsOwnStringTable() {
    for language in ["uk", "ru", "en"] {
        let table = Bundle.main.url(forResource: "Localizable", withExtension: "strings",
                                    subdirectory: nil, localization: language)
        #expect(table?.deletingLastPathComponent().lastPathComponent == "\(language).lproj", "\(language)")
    }
}
