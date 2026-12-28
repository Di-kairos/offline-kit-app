// Planner: чистая детерминированная функция (SPEC §4). Без часов, случайности и ввода-вывода.
import Foundation

public struct RulePlanner: Planning {
    public init() {}

    /// ASSUMPTION: порог «16 ГБ» — десятичный (16·10^9): ручной ввод «16 ГБ» и реальные 16 ГиБ его проходят.
    static let minMemory: Bytes = 16 * Bytes.gigabyte

    /// Длина контекста для LM Studio: по памяти, что остаётся после файла модели. Правило из
    /// github.com/51bodila/all-uncensored-ai (MIT, uai/fit.py `num_ctx_for`): модели доступно 75% памяти,
    /// 1,5 ГБ — буферы; остаток < 1 ГБ → 8K, < 3 → 16K, < 6 → 32K, иначе 64K.
    /// ponytail: оценка без архитектуры модели (KV-кэш по заголовку — если 64K окажется тесно на проверке).
    public static func contextTokens(memoryBytes: Bytes, modelBytes: Bytes) -> Int {
        let left = memoryBytes * 3 / 4 - modelBytes - 1_500_000_000
        switch left {
        case ..<(1 * Bytes.gigabyte): return 8_192
        case ..<(3 * Bytes.gigabyte): return 16_384
        case ..<(6 * Bytes.gigabyte): return 32_768
        default: return 65_536
        }
    }

    public func plan(_ i: PlanInput) -> Result<Plan, PlanError> {
        let aVol = i.archiveVolume.uuid, mVol = i.modelVolume.uuid
        let shared = aVol == mVol
        let aBudget = max(i.archiveBudget ?? defaultBudget(i.archiveVolume), 0)
        let aReserve = aBudget / 10                                    // запас снимается первым (§4 п. 2)
        func size(_ e: KiwixEntry) -> Bytes { i.liveSizes[e.id] ?? e.snapshotSizeBytes }

        // Группы архивов: одинаковый name, варианты по fallbackOrder.
        let on = i.overrides.kiwixOn, off = i.overrides.kiwixOff
        var effLang: [KiwixCategory: String] = [:]                      // нет архива категории на языке → eng (§4 п. 5)
        for e in i.catalog.kiwix where effLang[e.category] != i.language {
            effLang[e.category] = i.catalog.kiwix.contains { $0.category == e.category && $0.language == i.language } ? i.language : "eng"
        }
        let order = KiwixFlavour.fallbackOrder
        let groups: [[KiwixEntry]] = Dictionary(grouping: i.catalog.kiwix, by: \.name).values
            .map { $0.sorted { order.firstIndex(of: $0.flavour)! < order.firstIndex(of: $1.flavour)! } }
            .filter { g in g[0].language == effLang[g[0].category] || g.contains { (i.overrides.kiwixOnly ?? on).contains($0.id) } }
            .sorted { ($0[0].priority, $0[0].name) < ($1[0].priority, $1[0].name) }

        // Медицинский минимум: самый лёгкий вариант каждой медицинской группы, резервируется до модели (§4 п. 3).
        // ASSUMPTION: резерв остаётся, даже если пользователь снял галочку с медицины — минимальный набор не зависит от правок.
        let medMin = groups.filter { $0[0].category == .medicine && $0[0].language == effLang[.medicine] }
            .reduce(Bytes(0)) { $0 + ($1.map(size).min() ?? 0) }
        if aBudget < medMin + aReserve { return .failure(.budgetBelowMinimum(needed: medMin + aReserve, budget: aBudget)) }

        // Модель.
        let mBudget = shared ? aBudget : max(defaultBudget(i.modelVolume), 0)
        let mReserve = shared ? aReserve : mBudget / 10
        let mRoom = mBudget - mReserve - (shared ? medMin : 0)
        let (pick, blockers) = pickModel(i, room: mRoom)
        var modelUsed: Bytes = 0
        if case .model(let m, .included, _, _) = pick { modelUsed = m.sizeBytes }

        // Знания: жадно по приоритету в остаток.
        var room = aBudget - aReserve - (shared ? modelUsed : 0)
        var archives: [PlannedArchive] = []
        var archiveUsed: Bytes = 0
        let fits = { (e: KiwixEntry) in size(e) <= i.archiveVolume.maxFileSizeBytes }
        if let only = i.overrides.kiwixOnly {
            // Ручной набор: сначала отмеченные по приоритету, в закреплённом варианте. Остальным место не отдаём:
            // что поместилось бы в остаток — со снятой галочкой (её можно поставить), что нет — «не влезает».
            let picked = groups.map { vs in vs.first { only.contains($0.id) } }
            var status: [PlanItemStatus?] = picked.map { _ in nil }
            for (n, e) in picked.enumerated() {
                guard let e else { continue }
                if fits(e) && size(e) <= room { room -= size(e); archiveUsed += size(e); status[n] = .included }
                else { status[n] = fits(e) ? .doesNotFit : .blockedByFileSystem }
            }
            for (n, vs) in groups.enumerated() {
                let e = picked[n] ?? vs.first { fits($0) && size($0) <= room } ?? vs[0]
                let st = status[n] ?? (fits(e) && size(e) <= room ? .excludedByUser
                                       : vs.allSatisfy { !fits($0) } ? .blockedByFileSystem : .doesNotFit)
                // «Легче» — только у отмеченного: неотмеченному, которому нет места, более лёгкий вариант не поможет.
                archives.append(PlannedArchive(entry: e, sizeBytes: size(e), status: st,
                                               lighterAlternative: picked[n] == nil ? nil : lighter(e, in: vs)))
            }
        } else {
        for vs in groups {
            if let hit = vs.first(where: { off.contains($0.id) }) {      // «выключено» сильнее «включено»
                archives.append(PlannedArchive(entry: hit, sizeBytes: size(hit), status: .excludedByUser, lighterAlternative: lighter(hit, in: vs)))
                continue
            }
            let candidates = vs.first { on.contains($0.id) }.map { [$0] } ?? vs   // ручной выбор варианта — только он
            if let e = candidates.first(where: { fits($0) && size($0) <= room }) {
                room -= size(e); archiveUsed += size(e)
                archives.append(PlannedArchive(entry: e, sizeBytes: size(e), status: .included, lighterAlternative: lighter(e, in: vs)))
            } else {
                let e = candidates[0]
                archives.append(PlannedArchive(entry: e, sizeBytes: size(e),
                                               status: candidates.allSatisfy { !fits($0) } ? .blockedByFileSystem : .doesNotFit,
                                               lighterAlternative: lighter(e, in: vs)))
            }
        }
        }

        var plan = Plan(model: pick, archives: archives, reserveBytes: [aVol: aReserve], usedBytes: [aVol: archiveUsed], budgetBytes: [aVol: aBudget])
        plan.modelRoomBytes = mRoom
        plan.modelBlockers = blockers
        plan.modelChoiceMissing = !i.overrides.noModel && (i.overrides.modelID.map { findManual($0, i) == nil } ?? false)
        if shared { plan.usedBytes[aVol]! += modelUsed }
        else { plan.reserveBytes[mVol] = mReserve; plan.usedBytes[mVol] = modelUsed; plan.budgetBytes[mVol] = mBudget }
        return .success(plan)
    }

    private func lighter(_ e: KiwixEntry, in vs: [KiwixEntry]) -> KiwixEntry? {
        vs.firstIndex(of: e).flatMap { $0 + 1 < vs.count ? vs[$0 + 1] : nil }
    }

    /// Порядок «лучшая первой»: rank ↓, размер ↑, id ↑ (§4 п. 4).
    private static func better(_ a: ModelEntry, _ b: ModelEntry) -> Bool {
        a.rank != b.rank ? a.rank > b.rank : (a.sizeBytes, a.id) < (b.sizeBytes, b.id)
    }

    private func findManual(_ id: String, _ i: PlanInput) -> ModelEntry? {
        i.catalog.models.first { $0.id == id && !$0.gated }
    }

    private func pickModel(_ i: PlanInput, room: Bytes) -> (ModelPick, [ModelBlocker]) {
        let hw = i.hardware
        if i.overrides.noModel { return (.none(.userChoice), []) }
        // Явный выбор человека остаётся видимым, но на Intel и при памяти < 16 ГБ никогда не `.included` (modelBlockers).
        let manual = i.overrides.modelID.flatMap { findManual($0, i) }
        if manual == nil {
            if hw.arch == .x86_64 { return (.none(.intel), []) }
            if hw.memoryBytes < Self.minMemory { return (.none(.memoryBelow16GB), []) }
        }
        let pool = i.catalog.models.filter { !$0.gated && $0.minMemoryBytes <= hw.memoryBytes }.sorted(by: Self.better)
        let maxFile = i.modelVolume.maxFileSizeBytes

        let chosen: ModelEntry, st: PlanItemStatus
        var blockers: [ModelBlocker] = []
        // ASSUMPTION: ручной выбор неизвестной или gated модели игнорируется — подбор по правилам (Plan.modelChoiceMissing).
        if let m = manual {
            chosen = m
            if hw.arch == .x86_64 { blockers.append(.intel) }
            if hw.memoryBytes < Self.minMemory { blockers.append(.memoryBelowMinimum) }
            else if m.minMemoryBytes > hw.memoryBytes { blockers.append(.modelNeedsMoreMemory) }
            if m.sizeBytes > maxFile { blockers.append(.fileSystem) }
            if m.sizeBytes > room { blockers.append(.space) }
            st = blockers.isEmpty ? .included : (blockers.contains(.fileSystem) ? .blockedByFileSystem : .doesNotFit)
        } else {
            // ASSUMPTION: автоподбор пропускает модель, чей файл больше предела файла тома (FAT32), как не влезающую.
            guard let m = pool.first(where: { $0.sizeBytes <= room && $0.sizeBytes <= maxFile }) else { return (.none(.nothingFitsBudget), []) }
            chosen = m; st = .included
        }
        // Соседи по rank из тех, что проходят по памяти: легче — лучшая из слабее, сильнее — худшая из сильнее.
        let lighter = pool.first { $0.rank < chosen.rank }
        let stronger = pool.last { $0.rank > chosen.rank }
        return (.model(chosen, status: st, lighter: lighter, stronger: stronger), blockers)
    }
}
