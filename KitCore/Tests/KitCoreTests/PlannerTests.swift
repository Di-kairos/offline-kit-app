// Тесты Planner (SPEC §4): фикстура Fixtures/planner/catalog.json, размеры в десятичных ГБ.
import Foundation
import Testing
@testable import KitCore

private let G = Bytes.gigabyte

private func loadCatalog() -> Catalog {
    let url = Bundle.module.url(forResource: "catalog", withExtension: "json", subdirectory: "Fixtures/planner")!
    return try! JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
}

private func vol(_ uuid: String = "A", total: Bytes = 2000 * G, free: Bytes = 1900 * G,
                 maxFile: Bytes = .max, system: Bool = false) -> VolumeInfo {
    VolumeInfo(uuid: uuid, name: uuid, totalBytes: total, availableBytes: free, maxFileSizeBytes: maxFile, isSystem: system)
}

/// По умолчанию: один большой том (бюджет 1600 ГБ), язык rus, память в ГиБ как у реальных Mac.
private func input(memGiB: Int64 = 128, arch: CPUArch = .arm64, archive: VolumeInfo = vol(), model: VolumeInfo? = nil,
                   budget: Bytes? = nil, lang: String = "rus", catalog: Catalog = loadCatalog(),
                   live: [String: Bytes] = [:], overrides: PlanOverrides = .init()) -> PlanInput {
    PlanInput(hardware: HardwareProfile(memoryBytes: memGiB << 30, arch: arch), archiveVolume: archive,
              modelVolume: model ?? archive, archiveBudget: budget, language: lang, catalog: catalog,
              liveSizes: live, overrides: overrides)
}

private func plan(_ i: PlanInput) -> Plan { try! RulePlanner().plan(i).get() }

private func modelID(_ p: Plan) -> String? {
    if case .model(let m, _, _, _) = p.model { return m.id } else { return nil }
}
private func item(_ p: Plan, _ name: String) -> PlannedArchive? { p.archives.first { $0.entry.name == name } }
private func status(_ p: Plan, _ name: String) -> PlanItemStatus? { item(p, name)?.status }
private func flavour(_ p: Plan, _ name: String) -> KiwixFlavour? { item(p, name)?.entry.flavour }

@Test(arguments: [(8, nil), (16, "gemma-12b-4bit"), (24, "gemma-12b-8bit"), (32, "gemma-26b-a4b"),
                  (64, "gemma-26b-a4b"), (96, "gpt-oss-120b"), (128, "gpt-oss-120b")] as [(Int64, String?)])
func modelByMemory(mem: Int64, expected: String?) {
    let p = plan(input(memGiB: mem))
    #expect(modelID(p) == expected)          // gated-big (rank 99) не выбирается никогда
    if expected == nil { #expect(p.model == .none(.memoryBelow16GB)) }
}

@Test func intelHasNoModel() {
    #expect(plan(input(arch: .x86_64)).model == .none(.intel))
}

@Test func neighbours() {
    guard case .model(_, _, let lighter, let stronger) = plan(input(memGiB: 64)).model else { Issue.record("нет модели"); return }
    #expect(lighter?.id == "gemma-12b-8bit")
    #expect(stronger == nil)                  // gpt-oss требует 96 ГБ
    guard case .model(_, _, let l2, let s2) = plan(input(memGiB: 128)).model else { Issue.record("нет модели"); return }
    #expect(l2?.id == "gemma-26b-a4b" && s2 == nil)
}

@Test func fat32Statuses() {
    let p = plan(input(memGiB: 8, archive: vol(maxFile: 4_294_967_295)))
    #expect(status(p, "wikipedia_ru_medicine") == .included)      // 3 ГБ < 4,29
    #expect(flavour(p, "wikipedia_ru_medicine") == .maxi)
    #expect(status(p, "wikipedia_ru_all") == .included)           // maxi и nopic заблокированы → mini 3 ГБ
    #expect(flavour(p, "wikipedia_ru_all") == .mini)
    #expect(status(p, "gutenberg_en_all") == .blockedByFileSystem) // 70 ГБ
}

@Test func zeroAndTinyBudget() {
    #expect(RulePlanner().plan(input(budget: 0)) == .failure(.budgetBelowMinimum(needed: 500_000_000, budget: 0)))
    // мин. набор = mini 0,5 ГБ + запас 10 % бюджета
    #expect(RulePlanner().plan(input(budget: 500_000_000)) == .failure(.budgetBelowMinimum(needed: 550_000_000, budget: 500_000_000)))
    // ровно по границе: бюджет 556 МБ → запас 55,6, минимум 500 — проходит
    #expect((try? RulePlanner().plan(input(memGiB: 8, budget: 556_000_000)).get()) != nil)
}

@Test func modelExactlyInBudget() {
    // бюджет 20 ГБ: запас 2, медминимум 0,5 → остаток 17,5 ГБ
    var c = loadCatalog()
    let i = c.models.firstIndex { $0.id == "gemma-26b-a4b" }!
    c.models[i].sizeBytes = 17_500_000_000
    #expect(modelID(plan(input(memGiB: 64, budget: 20 * G, catalog: c))) == "gemma-26b-a4b")
    c.models[i].sizeBytes = 17_500_000_001
    #expect(modelID(plan(input(memGiB: 64, budget: 20 * G, catalog: c))) == "gemma-12b-8bit")
}

@Test func nothingFitsBudget() {
    #expect(plan(input(memGiB: 64, budget: 5 * G)).model == .none(.nothingFitsBudget))
}

@Test func equalRankPrefersSmallerThenID() {
    var c = loadCatalog()
    var b = c.models[0]; b.id = "b"; b.rank = 5; b.sizeBytes = 8 * G
    var a = b; a.id = "a"; a.sizeBytes = 9 * G
    var cc = b; cc.id = "c"
    c.models = [a, b, cc]
    #expect(modelID(plan(input(memGiB: 32, catalog: c))) == "b")   // 8 ГБ: «b» раньше «c»; «a» крупнее
    c.models = [cc, a, b]
    #expect(modelID(plan(input(memGiB: 32, catalog: c))) == "b")
}

@Test func manualModelThatDoesNotFitStaysVisible() {
    let p = plan(input(memGiB: 128, budget: 30 * G, overrides: .init(modelID: "gpt-oss-120b")))
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(m.id == "gpt-oss-120b" && st == .doesNotFit)
    #expect(p.usedBytes["A", default: 0] < 30 * G)                 // не учитывается в занятом
}

@Test func manualArchiveThatDoesNotFitStaysVisible() {
    let p = plan(input(memGiB: 8, budget: 40 * G, overrides: .init(kiwixOn: ["wikipedia_en_all/maxi"])))
    #expect(status(p, "wikipedia_en_all") == .doesNotFit)
    #expect(flavour(p, "wikipedia_en_all") == .maxi)
}

@Test func kiwixOffIsExcluded() {
    let p = plan(input(memGiB: 8, overrides: .init(kiwixOff: ["wikipedia_ru_all/maxi"])))
    #expect(status(p, "wikipedia_ru_all") == .excludedByUser)
}

@Test func fallsBackToEnglish() {
    let p = plan(input(memGiB: 8, lang: "ukr"))
    #expect(status(p, "wikipedia_en_medicine") == .included)
    #expect(status(p, "wikipedia_en_all") == .included)
    #expect(!p.archives.contains { $0.entry.name == "wikipedia_ru_all" })
    // категория со своим архивом на языке (словарь rus) — берётся он; howto на rus нет → eng
    let r = plan(input(memGiB: 8, lang: "rus"))
    #expect(status(r, "wiktionary_ru_all") == .included)
    #expect(status(r, "diy_stackexchange") == .included)
}

@Test func flavourFallbackMaxiNopicMini() {
    // остаток после запаса: 36 ГБ − медицина maxi 3 = 33: maxi 37 не влез, nopic 20 — да
    var p = plan(input(memGiB: 8, budget: 40 * G))
    #expect(flavour(p, "wikipedia_ru_all") == .nopic)
    #expect(item(p, "wikipedia_ru_all")?.lighterAlternative?.flavour == .mini)
    // бюджет 7 ГБ: остаток 6,3 − 3 = 3,3: nopic не влез, mini 3 — да
    p = plan(input(memGiB: 8, budget: 7 * G))
    #expect(flavour(p, "wikipedia_ru_all") == .mini)
    p = plan(input(memGiB: 8, budget: 100 * G))
    #expect(flavour(p, "wikipedia_ru_all") == .maxi)
}

@Test func liveSizesOverrideSnapshot() {
    let p = plan(input(memGiB: 8, live: ["wikipedia_ru_medicine/maxi": 3_100_000_000]))
    #expect(p.archives.first { $0.entry.id == "wikipedia_ru_medicine/maxi" }?.sizeBytes == 3_100_000_000)
}

@Test func modelOnSeparateSystemVolume() {
    let x = vol("X", total: 1000 * G, free: 400 * G)
    let s = vol("S", total: 1000 * G, free: 300 * G, system: true)   // бюджет по умолчанию: 300 − 150 = 150
    let p = plan(input(memGiB: 128, archive: x, model: s, budget: 30 * G))
    #expect(modelID(p) == "gpt-oss-120b")                             // 63 влезает в том S, хотя бюджет X всего 30
    #expect(p.usedBytes["S"] == 63 * G)
    #expect(p.usedBytes["X", default: 0] <= 30 * G - p.reserveBytes["X"]!)
    #expect(p.budgetBytes["X"] == 30 * G && p.budgetBytes["S"] == 150 * G)
    #expect(p.reserveBytes["X"] == 3 * G && p.reserveBytes["S"] == 15 * G)
}

@Test func sharedVolumeAccounting() {
    let p = plan(input(memGiB: 128))
    #expect(p.budgetBytes == ["A": 1600 * G] && p.reserveBytes == ["A": 160 * G])
    let sum = p.archives.filter { $0.status == .included }.reduce(Bytes(0)) { $0 + $1.sizeBytes } + 63 * G
    #expect(p.usedBytes["A"] == sum)
}

@Test func deterministic() {
    let i = input(memGiB: 96, budget: 120 * G)
    #expect(RulePlanner().plan(i) == RulePlanner().plan(i))
    var shuffled = i
    shuffled.catalog.models.reverse(); shuffled.catalog.kiwix.reverse()
    #expect(RulePlanner().plan(i) == RulePlanner().plan(shuffled))
}

// Длина контекста в LM Studio — по памяти, что осталась после файла модели (правило all-uncensored-ai, uai/fit.py).
@Test(arguments: [(16, 6_773_394_640, 32_768), (24, 12_700_000_000, 32_768), (32, 15_600_000_000, 65_536),
                  (16, 9_000_000_000, 16_384), (16, 10_000_000_000, 8_192), (16, 11_000_000_000, 8_192),
                  (128, 63_400_000_000, 65_536)])
func contextTokensFromLeftoverMemory(gb: Int64, modelBytes: Int64, expected: Int) {
    #expect(RulePlanner.contextTokens(memoryBytes: gb * Bytes.gigabyte, modelBytes: modelBytes) == expected)
}

// MARK: - Выбор модели человеком (D-011, Pack 5A.4)

@Test func autoChoiceIsUnchangedAndNotFlagged() {
    let p = plan(input(memGiB: 64))
    #expect(modelID(p) == "gemma-26b-a4b" && !p.modelChoiceMissing)
    #expect(p == plan(input(memGiB: 64, overrides: .init(noModel: false))))
}

@Test func manualModelThatFitsIsIncluded() {
    let p = plan(input(memGiB: 64, overrides: .init(modelID: "gemma-12b-8bit")))
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(m.id == "gemma-12b-8bit" && st == .included && !p.modelChoiceMissing)
}

@Test func manualModelAboveMemoryIsMarkedNotForbidden() {
    let p = plan(input(memGiB: 24, overrides: .init(modelID: "gpt-oss-120b")))   // нужно 96 ГБ, место есть
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(m.id == "gpt-oss-120b" && st == .doesNotFit)
    #expect(m.minMemoryBytes > 24 << 30 && m.sizeBytes <= p.modelRoomBytes)   // не сходится именно память
    // даже на Mac с 8 ГБ выбор не молча подменяется «без модели»
    #expect(modelID(plan(input(memGiB: 8, overrides: .init(modelID: "gemma-12b-4bit")))) == "gemma-12b-4bit")
}

@Test func manualModelAboveSpaceIsMarkedNotForbidden() {
    let p = plan(input(memGiB: 128, budget: 30 * G, overrides: .init(modelID: "gpt-oss-120b")))
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(st == .doesNotFit && m.minMemoryBytes <= 128 << 30)   // память проходит,
    #expect(m.sizeBytes > p.modelRoomBytes)                                       // не сходится место
}

@Test func noModelFreesItsBudget() {
    let auto = plan(input(memGiB: 64, budget: 40 * G))
    let none = plan(input(memGiB: 64, budget: 40 * G, overrides: .init(modelID: "gemma-12b-8bit", noModel: true)))
    guard case .model(let m, .included, _, _) = auto.model else { Issue.record("нет модели"); return }
    #expect(none.model == .none(.userChoice) && !none.modelChoiceMissing)
    func archivesSum(_ p: Plan) -> Bytes { p.archives.filter { $0.status == .included }.reduce(0) { $0 + $1.sizeBytes } }
    #expect(auto.usedBytes["A"]! == archivesSum(auto) + m.sizeBytes)
    #expect(none.usedBytes["A"]! == archivesSum(none))                           // модель места не занимает
    #expect(none.archives.filter { $0.status == .included }.count >= auto.archives.filter { $0.status == .included }.count)
}

@Test func vanishedModelFallsBackToAutoWithFlag() {
    let auto = plan(input(memGiB: 64))
    for id in ["no-such-model", "gated-big"] {
        let p = plan(input(memGiB: 64, overrides: .init(modelID: id)))
        #expect(p.model == auto.model && p.modelChoiceMissing)
    }
    #expect(!plan(input(memGiB: 64, overrides: .init(modelID: "no-such-model", noModel: true))).modelChoiceMissing)
}

@Test func manualModelOnIntelIsVisibleButNeverIncluded() {
    let p = plan(input(memGiB: 64, arch: .x86_64, overrides: .init(modelID: "gemma-12b-8bit")))
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(m.id == "gemma-12b-8bit" && st != .included && p.modelBlockers == [.intel])
    #expect(plan(input(memGiB: 64, arch: .x86_64)).model == .none(.intel))   // автоподбор не менялся
}

@Test func manualModelBelow16GBGetsMemoryReason() {
    let p = plan(input(memGiB: 8, overrides: .init(modelID: "gemma-12b-4bit")))
    guard case .model(_, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(st != .included && p.modelBlockers.contains(.memoryBelowMinimum))
}

@Test func manualModelAboveFileLimitGetsFileSystemReason() {
    let p = plan(input(memGiB: 64, archive: vol(maxFile: 4_294_967_295), overrides: .init(modelID: "gemma-26b-a4b")))
    guard case .model(let m, let st, _, _) = p.model else { Issue.record("нет модели"); return }
    #expect(m.sizeBytes > 4_294_967_295 && st == .blockedByFileSystem && p.modelBlockers.contains(.fileSystem))
}

@Test func fittingManualModelHasNoBlockers() {
    #expect(plan(input(memGiB: 64, overrides: .init(modelID: "gemma-12b-8bit"))).modelBlockers.isEmpty)
    #expect(plan(input(memGiB: 64)).modelBlockers.isEmpty)
}

// MARK: Ручной набор (D-032)

private func includedIDs(_ p: Plan) -> [String] { p.archives.filter { $0.status == .included }.map(\.entry.id) }

/// Тесный бюджет: часть архивов в наборе, часть «не влезает» — как на маленьком диске.
private func tight(_ only: Set<String>? = nil, budget: Bytes = 12 * G) -> Plan {
    plan(input(memGiB: 8, budget: budget, overrides: .init(kiwixOnly: only)))
}

@Test func manualSetKeepsExactlyTheTickedArchives() {
    let auto = includedIDs(tight())
    #expect(auto.count > 1 && tight().archives.contains { $0.status == .doesNotFit })
    let p = tight(Set(auto.dropFirst()))
    #expect(includedIDs(p) == Array(auto.dropFirst()))                    // место снятого никто не занял
    #expect(p.archives.first { $0.entry.name == tight().archives.first { $0.entry.id == auto[0] }!.entry.name }?.status == .excludedByUser)
    #expect(includedIDs(tight(Set(auto))) == auto)                        // вернули галочку — набор прежний
}

@Test func manualSetNeverFillsFreedOrNewRoom() {
    let auto = includedIDs(tight())
    let kept = Set(auto.dropFirst())
    #expect(includedIDs(tight(kept, budget: 1600 * G)) == Array(auto.dropFirst()))   // больше места — набор тот же
    // Что помещается в остаток — со снятой галочкой, что нет — «не влезает»; включённых сверх набора нет.
    let p = tight(kept)
    let left = 12 * G - 12 * G / 10 - p.archives.filter { $0.status == .included }.reduce(0) { $0 + $1.sizeBytes }
    for a in p.archives where a.status == .excludedByUser { #expect(a.sizeBytes <= left) }
    for a in p.archives where a.status == .doesNotFit { #expect(a.sizeBytes > left && a.lighterAlternative == nil) }
    #expect(includedIDs(tight([])) == [])
}

@Test func manualSetWithModelOnTheSameVolume() {
    let auto = plan(input(memGiB: 16, budget: 20 * G))
    #expect(modelID(auto) != nil)
    let ids = includedIDs(auto)
    #expect(ids.count > 1)
    let p = plan(input(memGiB: 16, budget: 20 * G, overrides: .init(kiwixOnly: Set(ids.dropFirst()))))
    #expect(modelID(p) == modelID(auto) && includedIDs(p) == Array(ids.dropFirst()))
}

@Test func manualSetKeepsTickedArchiveInAnotherLanguage() {
    #expect(item(plan(input(memGiB: 8, lang: "ukr")), "wikipedia_ru_all") == nil)
    let p = plan(input(memGiB: 8, lang: "ukr", overrides: .init(kiwixOnly: ["wikipedia_ru_all/mini"])))
    #expect(status(p, "wikipedia_ru_all") == .included && flavour(p, "wikipedia_ru_all") == .mini)
}

@Test func manualSetShowsTickedArchiveThatNoLongerFits() {
    let auto = includedIDs(tight())
    let p = tight(Set(auto), budget: 1 * G)
    #expect(p.archives.filter { auto.contains($0.entry.id) }.allSatisfy { $0.status != .excludedByUser })
    #expect(p.archives.contains { auto.contains($0.entry.id) && $0.status == .doesNotFit })
}
