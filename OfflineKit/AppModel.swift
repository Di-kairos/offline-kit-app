// Состояние окна: железо, выбранный диск, сколько места отдать под набор (SPEC §3 «Мой Mac»).
import Foundation
import Observation
import KitCore

@MainActor @Observable
final class AppModel {
    /// Скан этого Mac; nil — скан не удался, остаётся только ручной ввод.
    private(set) var scanned: HardwareProfile?
    private(set) var systemVolume: VolumeInfo?
    /// Диск, выбранный под архивы; nil — системный.
    private(set) var chosenVolume: VolumeInfo?
    /// Сообщение о выбранном диске («не подключён» и т. п.).
    private(set) var diskProblem: String?

    /// «Планирую для другого компьютера».
    var planForOther = false
    var manual = ManualInput()

    /// Сколько места отдать под архивы. Сбрасывается на значение по умолчанию при смене тома.
    var budget: Bytes = 0

    let purchases: any PurchaseStore
    private let scanner: HardwareScanning
    private let folders: FolderAccessStoring

    init(scanner: HardwareScanning = SysctlScanner(), folders: FolderAccessStoring = BookmarkFolderStore(),
         purchases: any PurchaseStore = StubPurchaseStore()) {
        self.scanner = scanner
        self.folders = folders
        self.purchases = purchases
    }

    struct ManualInput: Equatable {
        var memoryGB = 16
        var arch: CPUArch = .arm64
        var freeGB = 200
    }

    /// Ручной ввод нужен, если скан не удался или выбран другой компьютер.
    var isManual: Bool { planForOther || scanned == nil }

    var hardware: HardwareProfile {
        if !isManual, let scanned { return scanned }
        // Память в ГиБ — как отдаёт hw.memsize у настоящего Mac.
        return HardwareProfile(memoryBytes: Bytes(manual.memoryGB) << 30, arch: manual.arch, isManual: true)
    }

    /// Том под архивы.
    var archiveVolume: VolumeInfo? {
        if isManual {
            // ASSUMPTION: для другого компьютера спрашиваем только свободное место; ёмкость тома = свободное,
            // запас в defaultBudget тогда считается от свободного места.
            let free = Bytes(manual.freeGB) * .gigabyte
            return VolumeInfo(uuid: "manual", name: String(localized: "Other computer"), totalBytes: free,
                              availableBytes: free, maxFileSizeBytes: .max, isSystem: true)
        }
        return chosenVolume ?? systemVolume
    }

    func load() {
        do { scanned = try scanner.scanHardware() } catch { scanned = nil }
        systemVolume = try? scanner.volume(at: URL(fileURLWithPath: NSHomeDirectory()))
        restoreChosenDisk()
        resetBudget()
    }

    /// Папка из NSOpenPanel: запомнить закладку и прочитать её том.
    func choose(folder url: URL) {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        do {
            try folders.save(url)
            chosenVolume = try scanner.volume(at: url)
            diskProblem = nil
        } catch {
            diskProblem = String(localized: "Couldn't read this disk. Choose another folder.")
        }
        resetBudget()
    }

    func resetBudget() {
        budget = archiveVolume.map(defaultBudget) ?? 0
    }

    private func restoreChosenDisk() {
        do {
            let access = try folders.open()
            defer { access.close() }
            chosenVolume = try? scanner.volume(at: access.url)
        } catch .noBookmark {
            chosenVolume = nil
        } catch {
            chosenVolume = nil
            diskProblem = String(localized: "The disk you chose isn't connected. Connect it or choose a folder again.")
        }
    }
}
