import Foundation
import Testing
@testable import OfflineKit
import KitCore

@MainActor @Test func markdownListsModelLinkAndIncludedArchivesOnly() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs())
    m.load()
    m.manual = .init(memoryGB: 24, arch: .arm64, freeGB: 300)
    m.resetBudget()
    await m.loadCatalog()
    var plan = try #require(try m.plan?.get())
    plan.archives[0].status = .excludedByUser
    let md = PlanMarkdown.render(plan, hardware: m.hardware, archiveVolume: try #require(m.archiveVolume), date: .now)
    guard case .model(let model, _, _, _) = plan.model else { Issue.record("no model"); return }
    #expect(md.contains(model.hfURL.absoluteString))
    #expect(md.contains("Context Length") && md.contains("32768"))   // 24 ГБ, gemma 8bit: остаток ~5 ГБ → 32K
    #expect(!md.contains(plan.archives[0].entry.title.current))
    for a in plan.archives where a.status == .included { #expect(md.contains(a.entry.title.current)) }
}

/// Модель, которая не подходит, в Markdown — с причиной и без шагов скачивания.
@MainActor @Test func markdownNamesReasonAndOffersNoDownloadForUnsuitableModel() async throws {
    let m = AppModel(scanner: FakeScanner(hardware: nil), folders: NoFolders(), catalogs: offlineCatalogs(), defaults: freshDefaults())
    m.load()
    await m.loadCatalog()
    let id = try #require(m.modelChoices.first?.id)
    for (arch, mem, blocker) in [(CPUArch.x86_64, 64, ModelBlocker.intel), (.arm64, 8, .memoryBelowMinimum)] {
        m.manual = .init(memoryGB: mem, arch: arch, freeGB: 300)
        m.planForOther = true
        m.resetBudget()
        m.overrides.modelID = id
        let plan = try #require(try m.plan?.get())
        #expect(plan.modelBlockers.contains(blocker))
        let md = PlanMarkdown.render(plan, hardware: m.hardware, archiveVolume: try #require(m.archiveVolume), date: .now)
        guard case .model(let model, _, _, _) = plan.model else { Issue.record("no model"); return }
        #expect(!md.contains(model.hfURL.absoluteString) && !md.contains("LM Studio:"))
        #expect(md.contains(PlanMarkdown.blockerText(blocker, model: model, hardware: m.hardware, roomBytes: plan.modelRoomBytes)))
    }
}
