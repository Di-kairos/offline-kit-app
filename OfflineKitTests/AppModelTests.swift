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
