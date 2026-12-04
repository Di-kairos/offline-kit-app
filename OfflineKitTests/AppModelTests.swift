import Foundation
import Testing
@testable import OfflineKit
import KitCore

private struct FakeScanner: HardwareScanning {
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

private struct NoFolders: FolderAccessStoring {
    func save(_ url: URL) throws(FolderAccessError) {}
    func open() throws(FolderAccessError) -> FolderAccess { throw .noBookmark }
}

@MainActor @Test func scannedMacUsesSystemVolumeAndDefaultBudget() {
    let m = AppModel(scanner: FakeScanner(hardware: HardwareProfile(memoryBytes: 64 << 30, arch: .arm64)),
                     folders: NoFolders())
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
    #expect(m.isManual)
    m.manual = .init(memoryGB: 32, arch: .arm64, freeGB: 300)
    m.resetBudget()
    #expect(m.hardware.memoryBytes == 32 << 30)
    #expect(m.hardware.isManual)
    #expect(m.budget == 250 * .gigabyte)   // 300 − 50
}

/// Каталог из бандла приложения; сеть в тестах не трогаем.
private func offlineCatalogs() -> CatalogStore {
    AppModel.defaultCatalogStore(fetch: { _ in throw URLError(.notConnectedToInternet) })
}

@MainActor @Test func planFromBundledCatalogForManual24GB() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.language = "rus"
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

@MainActor @Test func freeModeDownloadsOnlyOneMedicalArchive() async throws {
    let store = StubPurchaseStore()
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs(), purchases: store)
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    #expect(m.archivesToDownload.map(\.category) == [.medicine])
    _ = try await store.purchase()
    #expect(m.archivesToDownload.count > 1)
}
