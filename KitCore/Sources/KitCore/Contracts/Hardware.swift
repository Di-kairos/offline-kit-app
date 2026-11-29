// Контракт: скан железа и томов (SPEC §3 «Мой Mac», Pack 0a п. 1 — DECISIONS D-003).
import Foundation

public enum CPUArch: String, Codable, Sendable { case arm64, x86_64 }

/// Железо. Обязательные поля — память и архитектура; названия — по возможности.
public struct HardwareProfile: Codable, Sendable, Equatable {
    public var memoryBytes: Bytes
    public var arch: CPUArch
    /// `machdep.cpu.brand_string`, напр. «Apple M5 Max». nil → на экране «Mac».
    public var chipName: String?
    /// `hw.model`, напр. «Mac17,6». Не маркетинговое имя; на экран не выводится без таблицы соответствия.
    public var modelIdentifier: String?
    /// true — введено руками (скан не удался или «Планирую для другого компьютера»).
    public var isManual: Bool

    public init(memoryBytes: Bytes, arch: CPUArch, chipName: String? = nil, modelIdentifier: String? = nil, isManual: Bool = false) {
        self.memoryBytes = memoryBytes; self.arch = arch; self.chipName = chipName
        self.modelIdentifier = modelIdentifier; self.isManual = isManual
    }
}

/// Том, на который что-то кладём.
public struct VolumeInfo: Codable, Sendable, Equatable {
    /// `volumeUUIDString`. Сверяется при каждом открытии закладки (SPEC §6 п. 8).
    public var uuid: String
    public var name: String
    public var totalBytes: Bytes
    /// `volumeAvailableCapacityForImportantUsage`; если он 0 или nil (так на FAT — факт D-003) — `volumeAvailableCapacity`.
    public var availableBytes: Bytes
    /// `volumeMaximumFileSize`: на FAT32 = 4 294 967 295 (факт D-003). Файл больше — в очередь не ставится (SPEC §4 п. 7).
    public var maxFileSizeBytes: Bytes
    /// Системный том (сюда LM Studio по умолчанию кладёт модели — SPEC §3).
    public var isSystem: Bool

    public init(uuid: String, name: String, totalBytes: Bytes, availableBytes: Bytes, maxFileSizeBytes: Bytes, isSystem: Bool) {
        self.uuid = uuid; self.name = name; self.totalBytes = totalBytes; self.availableBytes = availableBytes
        self.maxFileSizeBytes = maxFileSizeBytes; self.isSystem = isSystem
    }
}

public enum HardwareScanError: Error, Sendable, Equatable {
    /// Обязательное поле не прочиталось → экран ручного ввода.
    case missingRequired(field: String)
    case volumeUnreadable(path: String)
}

/// Скан. Синхронный и быстрый (sysctl + resourceValues), без сети.
public protocol HardwareScanning: Sendable {
    func scanHardware() throws(HardwareScanError) -> HardwareProfile
    func volume(at url: URL) throws(HardwareScanError) -> VolumeInfo
}
