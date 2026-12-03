// Скан железа и томов (SPEC §3 «Мой Mac»). Образец — spike/main.swift. Без сети.
import Foundation
import Darwin

/// Откат свободного места (SPEC §4 п. 7): `ForImportantUsage`, а если он nil/≤0 (так на FAT) — `volumeAvailableCapacity`.
func resolveAvailable(important: Int64?, plain: Int64?) -> Bytes {
    if let important, important > 0 { return important }
    return max(plain ?? 0, 0)
}

public struct SysctlScanner: HardwareScanning {
    public init() {}

    public func scanHardware() throws(HardwareScanError) -> HardwareProfile {
        guard let mem = Self.int64("hw.memsize"), mem > 0 else { throw .missingRequired(field: "memory") }
        let arch: CPUArch
        if Self.int64("hw.optional.arm64") == 1 { arch = .arm64 }
        else {
            var u = utsname(); uname(&u)
            switch withUnsafeBytes(of: u.machine, { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }) {
            case "arm64": arch = .arm64
            case "x86_64": arch = .x86_64
            default: throw .missingRequired(field: "arch")
            }
        }
        return HardwareProfile(memoryBytes: mem, arch: arch, chipName: Self.string("machdep.cpu.brand_string"),
                               modelIdentifier: Self.string("hw.model"))
    }

    public func volume(at url: URL) throws(HardwareScanError) -> VolumeInfo {
        let v: URLResourceValues
        do { v = try url.resourceValues(forKeys: Self.keys) } catch { throw .volumeUnreadable(path: url.path) }
        guard let uuid = v.volumeUUIDString, let total = v.volumeTotalCapacity else { throw .volumeUnreadable(path: url.path) }
        return VolumeInfo(uuid: uuid, name: v.volumeName ?? uuid, totalBytes: Bytes(total),
                          availableBytes: resolveAvailable(important: v.volumeAvailableCapacityForImportantUsage,
                                                           plain: v.volumeAvailableCapacity.map(Int64.init)),
                          maxFileSizeBytes: v.volumeMaximumFileSize.map(Bytes.init) ?? .max,
                          isSystem: Self.systemUUIDs.contains(uuid))
    }

    private static let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeUUIDStringKey, .volumeNameKey, .volumeMaximumFileSizeKey]

    /// ASSUMPTION: «системный» = том корня `/` или том домашней папки. На APFS это два тома (`/` и Data), а LM Studio
    /// кладёт модели в `~/.lmstudio` — на Data.
    private static var systemUUIDs: Set<String> {
        let urls = [URL(fileURLWithPath: "/"), URL(fileURLWithPath: NSHomeDirectory())]
        return Set(urls.compactMap { try? $0.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString })
    }

    private static func int64(_ name: String) -> Int64? {
        var v: Int64 = 0, size = MemoryLayout<Int64>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
    }

    private static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
