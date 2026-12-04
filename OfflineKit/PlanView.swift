// «План»: полосы места, нейросеть, знания, телефон, покупка (SPEC §3, §8).
import SwiftUI
import KitCore

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var showInstall = false

    var body: some View {
        Group {
            switch model.plan {
            case nil:
                ProgressView()
            case .failure(.budgetBelowMinimum(let needed, let budget)):
                ContentUnavailableView {
                    Label("Not enough space", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("The smallest kit needs \(formatBytes(needed)), and \(formatBytes(budget)) is set aside. Give it more space on My Mac or choose another disk.")
                }
            case .success(let plan):
                form(plan)
            }
        }
        .navigationTitle("Plan")
        .sheet(isPresented: $showInstall) { InstallSteps() }
    }

    private func form(_ plan: Plan) -> some View {
        Form {
            Section { SpaceBars(plan: plan) }
            Section("AI model") { modelBlock(plan.model) }
            Section {
                ForEach(plan.archives, id: \.entry.id) { ArchiveRow(archive: $0) }
            } header: {
                let included = plan.archives.filter { $0.status == .included }
                Text("Knowledge · \(included.count) archives · \(formatBytes(included.reduce(0) { $0 + $1.sizeBytes }))")
            } footer: {
                if !model.purchases.isUnlocked {
                    Text("Editing the plan comes with the full version.").foregroundStyle(.secondary)
                }
            }
            Section("Phone") {
                LinkRow(title: "Organic Maps — offline maps and routes", url: Links.organicMaps)
                LinkRow(title: "Kiwix for iPhone — read the same archives", url: Links.kiwixIOS)
            }
            Section { DownloadKitButton() }
            if !model.purchases.isUnlocked { UnlockSection() }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func modelBlock(_ pick: ModelPick) -> some View {
        @Bindable var model = model
        switch pick {
        case .none(let reason):
            Text(noModelText(reason)).foregroundStyle(.secondary)
        case .model(let m, let status, let lighter, let stronger):
            VStack(alignment: .leading, spacing: 4) {
                Text("\(m.title?.current ?? m.name) · \(formatBytes(m.sizeBytes)) · runs in LM Studio").font(.headline)
                Text(m.why.current)
                if let t = m.tested {
                    Text("Tested on \(t.machine), \(t.date).").font(.callout).foregroundStyle(.secondary)
                }
                if status == .doesNotFit {
                    Label("Doesn't fit the space you set aside.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("How to Install") { showInstall = true }
                Spacer()
                Button("Lighter") { model.overrides.modelID = lighter?.id }.disabled(lighter == nil)
                Button("Stronger") { model.overrides.modelID = stronger?.id }.disabled(stronger == nil)
            }
            if !model.isManual {
                Toggle("Models are on the chosen disk", isOn: $model.modelsOnChosenDisk)
            }
        }
    }

    private func noModelText(_ r: NoModelReason) -> LocalizedStringKey {
        switch r {
        case .memoryBelow16GB, .intel: "There's no tested recommendation for this Mac. The plan goes without an AI model."
        case .nothingFitsBudget: "No model fits the space you set aside. Give it more space on My Mac."
        }
    }
}

/// Полосы места по томам, как в «Хранилище»: знания, нейросеть, запас. Цвет продублирован подписью.
private struct SpaceBars: View {
    @Environment(AppModel.self) private var model
    let plan: Plan

    var body: some View {
        ForEach(volumes, id: \.uuid) { v in
            let budget = plan.budgetBytes[v.uuid] ?? 0
            let reserve = plan.reserveBytes[v.uuid] ?? 0
            let ai = aiBytes(on: v)
            let knowledge = (plan.usedBytes[v.uuid] ?? 0) - ai
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(v.name).font(.headline)
                    Spacer()
                    Text("\(formatBytes(budget)) set aside").foregroundStyle(.secondary).monospacedDigit()
                }
                GeometryReader { g in
                    HStack(spacing: 1) {
                        bar(knowledge, of: budget, width: g.size.width, color: .blue)
                        bar(ai, of: budget, width: g.size.width, color: .purple)
                        bar(reserve, of: budget, width: g.size.width, color: .gray)
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 14)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .accessibilityHidden(true)
                HStack(spacing: 14) {
                    legend("Knowledge", knowledge, .blue)
                    if ai > 0 { legend("AI model", ai, .purple) }
                    legend("Reserve", reserve, .gray)
                }
                .font(.callout)
            }
            .padding(.vertical, 4)
        }
    }

    private var volumes: [VolumeInfo] {
        let all = [model.archiveVolume, model.systemVolume].compactMap { $0 }
        var seen = Set<String>()
        return all.filter { plan.budgetBytes[$0.uuid] != nil && seen.insert($0.uuid).inserted }
    }

    private func aiBytes(on v: VolumeInfo) -> Bytes {
        guard case .model(let m, .included, _, _) = plan.model else { return 0 }
        let archiveUUID = model.archiveVolume?.uuid
        let onArchive = model.isManual || model.modelsOnChosenDisk || model.systemVolume == nil
        return (onArchive ? v.uuid == archiveUUID : v.uuid == model.systemVolume?.uuid) ? m.sizeBytes : 0
    }

    private func bar(_ part: Bytes, of total: Bytes, width: CGFloat, color: Color) -> some View {
        Rectangle().fill(color)
            .frame(width: total > 0 ? max(0, width * CGFloat(part) / CGFloat(total)) : 0)
    }

    private func legend(_ title: LocalizedStringKey, _ bytes: Bytes, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
            Text(formatBytes(bytes)).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

private struct ArchiveRow: View {
    @Environment(AppModel.self) private var model
    let archive: PlannedArchive

    var body: some View {
        let editable = model.purchases.isUnlocked && (archive.status == .included || archive.status == .excludedByUser)
        HStack {
            Toggle(isOn: Binding(get: { archive.status == .included }, set: { _ in model.toggle(archive) })) {
                Text(archive.entry.title.current)
            }
            .toggleStyle(.checkbox)
            .disabled(!editable)
            Spacer()
            switch archive.status {
            case .doesNotFit:
                Text("doesn't fit").foregroundStyle(.secondary)
                if let l = archive.lighterAlternative, model.purchases.isUnlocked {
                    Button(l.flavour == .nopic ? "Without pictures" : "Lighter") { model.useLighter(archive) }
                        .buttonStyle(.link)
                }
            case .blockedByFileSystem:
                Text("too big for this disk's format").foregroundStyle(.secondary)
            case .included, .excludedByUser:
                EmptyView()
            }
            Text(formatBytes(archive.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
            Link(destination: Links.kiwixPage(archive.entry)) { Image(systemName: "arrow.up.right.square") }
                .help("Open this archive's page at Kiwix")
                .accessibilityLabel("Open this archive's page at Kiwix")
        }
        .foregroundStyle(archive.status == .included || archive.status == .excludedByUser ? .primary : .secondary)
    }
}

private struct LinkRow: View {
    let title: LocalizedStringKey
    let url: URL
    var body: some View {
        Link(destination: url) {
            HStack { Text(title); Spacer(); Image(systemName: "arrow.up.right.square") }
        }
        .buttonStyle(.plain)
    }
}

/// Шаги установки нейросети (SPEC §3): LM Studio, ссылка на модель, скачать, задать вопрос.
private struct InstallSteps: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How to install the AI model").font(.title2.bold())
            if case .success(let plan) = model.plan, case .model(let m, _, _, _) = plan.model {
                step(1, "Install LM Studio.") { Link("lmstudio.ai", destination: Links.lmStudio) }
                step(2, "Copy the model link and paste it into LM Studio's search.") {
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(m.hfURL.absoluteString, forType: .string)
                    }
                }
                step(3, "Download \(m.name) (\(m.variant), \(formatBytes(m.sizeBytes))).") { EmptyView() }
                step(4, "Load the model and ask it a question with Wi‑Fi turned off.") { EmptyView() }
                Text("To keep models on an external disk, change the models folder in LM Studio's settings, then tick “Models are on the chosen disk” in the plan.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24)
        .frame(width: 480)
    }

    private func step(_ n: Int, _ text: LocalizedStringKey, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(n).").monospacedDigit().foregroundStyle(.secondary)
            Text(text)
            Spacer()
            trailing()
        }
    }
}

/// Блок покупки (SPEC §8): цена — только из StoreKit.
struct UnlockSection: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        Section("Full version") {
            Text("Choose the archives you want and download them in one queue. Edit and save your plan, run the offline Check, and add your own titles to the Digital Ark with a printable PDF.")
            Text("One-time purchase. No subscription.").foregroundStyle(.secondary)
            HStack {
                Button(model.purchases.displayPrice.map { "Unlock for \($0)" } ?? String(localized: "Unlock")) {
                    run { try await model.purchases.purchase() == .pending ? String(localized: "Waiting for approval. The full version unlocks once the purchase is approved.") : nil }
                }
                .buttonStyle(.borderedProminent)
                // Цена не загрузилась — кнопка всё равно жива: purchase() повторит загрузку, сбой покажет строкой
                .disabled(busy)
                Button("Restore Purchases") {
                    run {
                        try await model.purchases.restore()
                        return model.purchases.isUnlocked ? nil : String(localized: "No purchase found for this Apple Account.")
                    }
                }
                .disabled(busy)
            }
            if let note { Text(note).foregroundStyle(.secondary) }
        }
    }

    /// Отмена — не ошибка (молча); «ждёт одобрения» и сбой — строкой под кнопками.
    private func run(_ action: @escaping @MainActor () async throws -> String?) {
        busy = true
        note = nil
        Task {
            do { note = try await action() } catch PurchaseError.productUnavailable {
                note = String(localized: "The App Store is unavailable. Check the connection and try again.")
            } catch {
                note = String(localized: "The purchase didn't go through. Try again.")
            }
            busy = false
        }
    }
}

enum Links {
    static let lmStudio = URL(string: "https://lmstudio.ai")!
    static let organicMaps = URL(string: "https://apps.apple.com/app/id1567437057")!
    static let kiwixIOS = URL(string: "https://apps.apple.com/app/id997079563")!

    /// ASSUMPTION: страница архива — поиск по имени в библиотеке Kiwix (у выпуска в адресе дата, она меняется).
    static func kiwixPage(_ e: KiwixEntry) -> URL {
        var c = URLComponents(string: "https://library.kiwix.org/")!
        c.fragment = "lang=\(e.language)&q=\(e.name)"
        return c.url!
    }
}

extension Localized {
    /// Текст на языке интерфейса; нет перевода — английский.
    var current: String {
        switch Bundle.main.preferredLocalizations.first {
        case "ru": ru
        case "uk": uk
        default: en
        }
    }
}
