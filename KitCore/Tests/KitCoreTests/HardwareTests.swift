// Тесты скана: чистая функция отката available + sanity-проверки на живой машине.
import Foundation
import Testing
@testable import KitCore

@Test func availableFallback() {
    #expect(resolveAvailable(important: 500, plain: 400) == 500)
    #expect(resolveAvailable(important: 0, plain: 400) == 400)     // FAT: important = 0
    #expect(resolveAvailable(important: nil, plain: 400) == 400)
    #expect(resolveAvailable(important: nil, plain: nil) == 0)
    #expect(resolveAvailable(important: -1, plain: 7) == 7)
}

@Test func liveHardwareScan() throws {
    let hw = try SysctlScanner().scanHardware()
    #expect(hw.memoryBytes >= 4 * Bytes.gigabyte)
    #expect(!hw.isManual)
    #if arch(arm64)
    #expect(hw.arch == .arm64)
    #endif
}

@Test func liveVolumeScan() throws {
    let v = try SysctlScanner().volume(at: URL(fileURLWithPath: "/"))
    #expect(v.totalBytes > 0 && v.availableBytes > 0 && v.availableBytes <= v.totalBytes)
    #expect(v.isSystem)
    #expect(v.maxFileSizeBytes > 0)
    #expect(!v.uuid.isEmpty)
}

@Test func missingVolumeThrows() {
    #expect(throws: HardwareScanError.volumeUnreadable(path: "/nonexistent-offline-kit")) {
        try SysctlScanner().volume(at: URL(fileURLWithPath: "/nonexistent-offline-kit"))
    }
}
