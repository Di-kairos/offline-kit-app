// Состояние окна: железо, выбранный диск, сколько места отдать под набор (SPEC §3 «Мой Mac»).
import AppKit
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
    var planForOther = false {
        // Выбор модели свой у каждого режима: чужой Mac не меняет план этого (D-011).
        didSet {
            guard planForOther != oldValue else { return }
            var o = overrides
            (o.modelID, o.noModel) = savedModelChoice()
            overrides = o
        }
    }
    var manual = ManualInput()

    /// Сколько места отдать под архивы. Запоминается для каждого тома: иначе на маленьком диске скачанные архивы
    /// съедают свободное место и значение по умолчанию падает до нуля.
    var budget: Bytes = 0 {
        didSet { if let id = archiveVolume?.uuid, id != "manual" { defaults.set(budget, forKey: "budget." + id) } }
    }

    private(set) var catalog: Catalog?
    /// Выбор модели (D-011) запоминается в UserDefaults, как бюджет; галочки архивов, как и раньше, — только на сеанс.
    var overrides = PlanOverrides() {
        didSet {
            defaults.set(overrides.noModel, forKey: modelChoiceKey + ".none")
            defaults.set(overrides.modelID, forKey: modelChoiceKey + ".id")
        }
    }
    private var modelChoiceKey: String { planForOther ? "modelChoice.other" : "modelChoice" }
    private func savedModelChoice() -> (String?, Bool) {
        (defaults.string(forKey: modelChoiceKey + ".id"), defaults.bool(forKey: modelChoiceKey + ".none"))
    }
    /// Галочка «Модели лежат на выбранном диске» (SPEC §3): тогда модель и архивы считаются на одном томе.
    var modelsOnChosenDisk = false
    /// ISO 639-3 языка архивов: интерфейс на украинском (в том числе на системе с русским, D-012) — ukr, иначе язык
    /// системы; архивов на нём нет — планировщик берёт eng.
    var language = Bundle.main.preferredLocalizations.first == "uk"
        ? "ukr" : (Locale.current.language.languageCode?.identifier(.alpha3) ?? "eng")

    let downloads: DownloadQueue
    private let scanner: HardwareScanning
    private let folders: FolderAccessStoring
    private let catalogs: CatalogLoading
    private let planner: Planning = RulePlanner()
    private let defaults: UserDefaults
    private var mountObservers: [NSObjectProtocol] = []

    init(scanner: HardwareScanning = SysctlScanner(), folders: FolderAccessStoring = BookmarkFolderStore(),
         catalogs: CatalogLoading = AppModel.defaultCatalogStore(),
         downloads: DownloadQueue? = nil, defaults: UserDefaults = .standard) {
        self.downloads = downloads ?? DownloadQueue(folders: folders)
        self.scanner = scanner
        self.folders = folders
        self.catalogs = catalogs
        self.defaults = defaults
        let saved = savedModelChoice()
        overrides = PlanOverrides(modelID: saved.0, noModel: saved.1)
    }

    /// Встроенный каталог из бандла + last-good в Application Support (контейнер песочницы).
    nonisolated static func defaultCatalogStore(fetch: @escaping CatalogStore.Fetch = CatalogStore.urlSessionFetch) -> CatalogStore {
        let builtIn = Bundle.main.url(forResource: "catalog", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()
        let dir = URL.applicationSupportDirectory.appendingPathComponent("Catalog", isDirectory: true)
        return CatalogStore(directory: dir, builtIn: builtIn, fetch: fetch)
    }

    func loadCatalog() async {
        if catalog == nil { catalog = catalogs.cached().0 }   // план сразу, без ожидания сети
        catalog = await catalogs.load().0
    }

    /// Пересчитывается при каждом изменении входа (SPEC §3 «План»). nil — каталог ещё не загружен.
    var plan: Result<Plan, PlanError>? {
        guard let catalog, let archive = archiveVolume else { return nil }
        // ponytail: размеры — из снимка каталога; живые из OPDS берутся при постановке в очередь (Загрузки).
        let model = (isManual || modelsOnChosenDisk) ? archive : (systemVolume ?? archive)
        return planner.plan(PlanInput(hardware: hardware, archiveVolume: archive, modelVolume: model,
                                      archiveBudget: budget, language: language, catalog: catalog,
                                      liveSizes: [:], overrides: overrides))
    }

    enum ModelMode: Hashable { case auto, pick, none }

    /// Режим выбора модели. Сохранённая модель, которой нет в каталоге, показывается как «Автоподбор» + пометка (`modelChoiceMissing`).
    var modelMode: ModelMode {
        get {
            if overrides.noModel { return .none }
            return overrides.modelID != nil && !modelChoiceMissing ? .pick : .auto
        }
        set {
            var o = overrides
            o.noModel = newValue == .none
            if newValue != .pick { o.modelID = nil }
            else if o.modelID == nil || modelChoiceMissing { o.modelID = currentModelID ?? modelChoices.last?.id }   // автоподбор ничего не нашёл — начинаем с самой лёгкой
            overrides = o
        }
    }

    var modelChoiceMissing: Bool { if case .success(let p)? = plan { p.modelChoiceMissing } else { false } }

    /// Модели каталога для ручного выбора: сильные первыми, без требующих входа на Hugging Face.
    var modelChoices: [ModelEntry] { (catalog?.models ?? []).filter { !$0.gated }.sorted { $0.rank > $1.rank } }

    private var currentModelID: String? {
        if case .success(let p)? = plan, case .model(let m, _, _, _) = p.model { m.id } else { nil }
    }

    /// Набор рассчитан (каталог загружен, места хватает) — только тогда проверку можно считать пройденной.
    var planReady: Bool { if case .success? = plan { true } else { false } }

    /// Модель входит в набор (помещается). Нет модели или не помещается — пункт про ИИ не нужен.
    var planHasModel: Bool {
        if case .success(let plan)? = plan, case .model(_, .included, _, _) = plan.model { return true }
        return false
    }

    /// Что качаем по кнопке: все включённые архивы плана (SPEC §8: приложение бесплатное целиком).
    var archivesToDownload: [KiwixEntry] {
        guard case .success(let plan)? = plan else { return [] }
        return plan.archives.filter { $0.status == .included }.map(\.entry)
    }

    /// Сколько места бюджета есть под эти архивы: их размеры по снимку + свободный остаток бюджета (без запаса).
    /// Закреплённые выпуски больше — очередь их не ставит (выпуски растут между снимками каталога).
    /// `replacing` — запись, которую заменяет «Завантажити заново…»: её рост не считаем дважды.
    func downloadLimit(for entries: [KiwixEntry], replacing: TaskID? = nil) -> Bytes? {
        guard case .success(let plan)? = plan, let uuid = archiveVolume?.uuid, let budget = plan.budgetBytes[uuid] else { return nil }
        // Уже закреплённые задачи плана занимают свой настоящий размер, а не размер из снимка.
        let snapshot = Dictionary(plan.archives.map { ($0.entry.id, $0.sizeBytes) }, uniquingKeysWith: { a, _ in a })
        let grown = downloads.items.reduce(Bytes(0)) { sum, i in
            guard i.id != replacing, let s = snapshot[i.entryID] else { return sum }
            return sum + max(i.release.sizeBytes - s, 0)
        }
        let slack = budget - (plan.usedBytes[uuid] ?? 0) - (plan.reserveBytes[uuid] ?? 0) - grown
        return entries.reduce(0) { $0 + $1.snapshotSizeBytes } + max(slack, 0)
    }

    /// Галочка архива. С первой правки набор ручной (D-032): в нём ровно отмеченное, место само не дозаполняется.
    func toggle(_ a: PlannedArchive) {
        var only = manualSet
        if only.remove(a.entry.id) == nil { only.insert(a.entry.id) }
        overrides.kiwixOnly = only
    }

    /// Галочка стоит: архив в наборе. Отмеченный, но не поместившийся — тоже: иначе от него нельзя отказаться.
    func isTicked(_ a: PlannedArchive) -> Bool {
        a.status == .included || overrides.kiwixOnly?.contains(a.entry.id) == true
    }

    /// Ручной набор; до первой правки — то, что сейчас в плане.
    private var manualSet: Set<String> {
        overrides.kiwixOnly
            ?? Set(((try? plan?.get())?.archives ?? []).filter { $0.status == .included }.map(\.entry.id))
    }

    /// Имя выбранной папки набора — для «This Mac»; nil — папка не выбрана или диск не прочитан.
    var kitFolderName: String? { chosenVolume == nil ? nil : folders.savedURL()?.lastPathComponent }

    /// «Без картинок»: закрепить более лёгкий вариант группы.
    func useLighter(_ a: PlannedArchive) {
        guard let l = a.lighterAlternative else { return }
        if overrides.kiwixOnly != nil {   // в ручном наборе — заменить вариант в нём
            var only = manualSet
            if only.remove(a.entry.id) != nil { only.insert(l.id); overrides.kiwixOnly = only }
            return
        }
        overrides.kiwixOn.remove(a.entry.id)
        overrides.kiwixOn.insert(l.id)
    }

    struct ManualInput: Equatable {
        var memoryGB = 16
        var arch: CPUArch = .arm64
        var freeGB = 200
    }

    /// Набор для другого компьютера: свой объём вместо диска, загрузки отсюда не идут.
    var isManual: Bool { planForOther }
    /// Характеристики вводятся руками: другой компьютер или скан этого Mac не удался (загрузки тогда всё равно сюда).
    var needsSpecs: Bool { planForOther || scanned == nil }

    /// «Визначити ще раз» после неудачного скана.
    func rescan() {
        do { scanned = try scanner.scanHardware() } catch { scanned = nil }
        resetBudget()
    }

    var hardware: HardwareProfile {
        if !needsSpecs, let scanned { return scanned }
        // Память в ГиБ — как отдаёт hw.memsize у настоящего Mac.
        return HardwareProfile(memoryBytes: Bytes(manual.memoryGB) << 30, arch: manual.arch, isManual: true)
    }

    /// Том под архивы.
    var archiveVolume: VolumeInfo? {
        if isManual {
            // ASSUMPTION: для другого компьютера спрашиваем только свободное место; ёмкость тома = свободное,
            // запас в defaultBudget тогда считается от свободного места.
            let free = Bytes(min(max(manual.freeGB, 0), 1_000_000)) * .gigabyte   // до 1 ПБ: без переполнения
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
        watchDisks()
    }

    /// Диск подключили или отключили: обновить выбранный том и баннер; вернулся — продолжить загрузки.
    private func watchDisks() {
        guard mountObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for (name, mounted) in [(NSWorkspace.didMountNotification, true), (NSWorkspace.didUnmountNotification, false)] {
            mountObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.disksChanged(mounted: mounted) }
            })
        }
    }

    func disksChanged(mounted: Bool) {
        restoreChosenDisk()
        resetBudget()
        if mounted, chosenVolume != nil { Task { await downloads.diskReturned() } }
    }

    /// Папка из NSOpenPanel: запомнить закладку и прочитать её том.
    /// При незаконченных загрузках — только та же папка (их .part лежат в ней): заново дать доступ и продолжить.
    func choose(folder url: URL) async {
        let again = downloads.hasUnfinished
        if again, folders.savedURL()?.resolvingSymlinksInPath() != url.resolvingSymlinksInPath() {
            diskProblem = String(localized: "Finish or remove the current downloads to change the disk.")
            return
        }
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        do {
            let volume = try scanner.volume(at: url)   // сначала прочитать: иначе закладка новая, а диск на экране прежний
            try folders.save(url)
            chosenVolume = volume
            diskProblem = nil
        } catch {
            diskProblem = String(localized: "Couldn't read this disk. Choose another folder.")
        }
        resetBudget()
        if again, diskProblem == nil { await downloads.diskReturned() }
    }

    /// Запомненное место для этого тома, иначе значение по умолчанию. Не урезаем до свободного места:
    /// в нём не учтены уже скачанные архивы набора.
    /// Папка набора — для своих файлов ковчега (D-011). Вызвавший закрывает доступ.
    func openKitFolder() throws(FolderAccessError) -> FolderAccess { try folders.open() }

    func resetBudget() {
        guard let v = archiveVolume else { budget = 0; return }
        let saved = v.uuid == "manual" ? nil : defaults.object(forKey: "budget." + v.uuid) as? Bytes
        budget = saved ?? defaultBudget(v)
    }

    private func restoreChosenDisk() {
        do {
            let access = try folders.open()
            defer { access.close() }
            chosenVolume = try? scanner.volume(at: access.url)
            diskProblem = nil
        } catch .noBookmark {
            chosenVolume = nil
        } catch {
            chosenVolume = nil
            diskProblem = String(localized: "The disk you chose isn't connected. Connect it or choose a folder again.")
        }
    }
}
