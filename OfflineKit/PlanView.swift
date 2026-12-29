// «Мій набір» (бывший «План», D-016): полосы места, нейросеть, знания, телефон, покупка (SPEC §3, §8).
import SwiftUI
import KitCore

struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: AppSection?
    @State private var showInstall = false

    var body: some View {
        Group {
            switch model.plan {
            case nil:
                ProgressView()
            case .failure(.budgetBelowMinimum(let needed, let budget)):
                // Ничего не отведено (мало свободного места → запас по умолчанию съел всё) — это не ошибка, а шаг.
                ContentUnavailableView {
                    if budget == 0 {
                        Label("No space set aside yet", systemImage: "externaldrive")
                    } else {
                        Label("Not enough space", systemImage: "externaldrive.badge.exclamationmark")
                    }
                } description: {
                    if budget == 0 {
                        Text("Nothing is set aside for the kit yet. The smallest kit needs \(formatBytes(needed)). Set the space on This Mac or choose another disk.")
                    } else {
                        Text("The smallest kit needs \(formatBytes(needed)), and \(formatBytes(budget)) is set aside. Give it more space on This Mac or choose another disk.")
                    }
                } actions: {
                    Button("Open This Mac") { selection = .myMac }.buttonStyle(OutlineButtonStyle())
                }
            case .success(let plan):
                form(plan)
            }
        }
        .navigationTitle("My Kit")
        .sheet(isPresented: $showInstall) { InstallSteps() }
    }

    private func form(_ plan: Plan) -> some View {
        let included = plan.archives.filter { $0.status == .included }
        return Page(title: "My Kit", subtitle: "AI model and knowledge archives for your disk") {
            PageSection("Space") { SpaceBars(plan: plan) }
            PageSection("AI model") { modelBlock(plan) }
            PageSection(verbatimLabel: Text("Knowledge · \(included.count) archives · \(formatBytes(included.reduce(0) { $0 + $1.sizeBytes }))")) {
                ForEach(plan.archives, id: \.entry.id) { ArchiveRow(archive: $0) }
            }
            PageSection("Phone") {
                LinkRow(title: "Organic Maps — offline maps and routes", url: Links.organicMaps)
                LinkRow(title: "Kiwix for iPhone — read the same archives", url: Links.kiwixIOS)
            }
        }
        // Кнопка загрузки закреплена внизу: список архивов длинный, кнопка не должна уходить за прокрутку.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                DownloadKitButton { if selection == .kit { selection = .downloads } }
            }
            .padding(.horizontal, 32).padding(.vertical, 12)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            .background(Theme.bgRaised)
            .overlay(alignment: .top) { Rectangle().fill(Theme.strokeHairline).frame(height: 1) }
        }
    }

    @ViewBuilder
    private func modelBlock(_ plan: Plan) -> some View {
        @Bindable var model = model
        modelChooser(plan)
        switch plan.model {
        case .none(let reason):
            Note(noModelText(reason))
        case .model(let m, let status, let lighter, let stronger):
            HStack(spacing: 8) {
                Text(m.title?.current ?? m.name).font(Theme.Font.headline)
                DottedLeader().frame(minWidth: 16)
                Text(formatBytes(m.sizeBytes)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            }
            // «Runs in LM Studio» — только когда модель подходит: рядом с причиной отказа фраза противоречила бы ей.
            Note(verbatim: status == .included ? Text("\(m.why.current) Runs in LM Studio.") : Text(verbatim: m.why.current))
            if let t = m.tested {
                Text("Tested on \(t.machine), \(t.date).").font(Theme.Font.caption).foregroundStyle(Theme.textMuted)
            }
            if status != .included { notSuitable(m, plan) }
            HStack(spacing: 16) {
                if status == .included { Button("How to Install") { showInstall = true }.buttonStyle(OutlineButtonStyle()) }
                Spacer()
                Button("Lighter") { model.overrides.modelID = lighter?.id }.buttonStyle(.link).disabled(lighter == nil)
                Button("Stronger") { model.overrides.modelID = stronger?.id }.buttonStyle(.link).disabled(stronger == nil)
            }
            if !model.isManual {
                Toggle("Keep models on the chosen disk", isOn: $model.modelsOnChosenDisk).toggleStyle(.switch)
            }
        }
    }

    /// Выбор режима (D-011): три подписанные опции; список моделей — только во втором режиме.
    @ViewBuilder
    private func modelChooser(_ plan: Plan) -> some View {
        @Bindable var model = model
        Picker("AI model choice", selection: $model.modelMode) {
            Text("Automatic").tag(AppModel.ModelMode.auto)
            Text("Choose a model and version").tag(AppModel.ModelMode.pick)
            Text("No AI model").tag(AppModel.ModelMode.none)
        }
        .pickerStyle(.radioGroup).labelsHidden()
        if plan.modelChoiceMissing {
            Label("The model you chose is no longer in the catalog. The choice is automatic again.", systemImage: "info.circle")
                .foregroundStyle(Theme.textSecondary)
        }
        if model.modelMode == .pick {
            Picker("Model", selection: Binding(get: { model.overrides.modelID ?? "" }, set: { model.overrides.modelID = $0 })) {
                ForEach(model.modelChoices) { m in
                    Text("\(m.title?.current ?? m.name) · \(m.variant) · \(formatBytes(m.sizeBytes))").tag(m.id)
                }
            }
            .pickerStyle(.menu)
            Note("Versions of one model differ in file size and precision: a bigger file answers more precisely but needs more memory.")
        }
        Note("The app doesn't install or remove models. LM Studio downloads and deletes the model files.")
    }

    /// Причины из плана (`Plan.modelBlockers`): экран сам ничего не сравнивает.
    @ViewBuilder
    private func notSuitable(_ m: ModelEntry, _ plan: Plan) -> some View {
        ForEach(plan.modelBlockers, id: \.self) { b in
            Label(PlanMarkdown.blockerText(b, model: m, hardware: model.hardware, roomBytes: plan.modelRoomBytes),
                  systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textSecondary)
        }
    }

    private func noModelText(_ r: NoModelReason) -> LocalizedStringKey {
        switch r {
        case .memoryBelow16GB, .intel: "There's no tested recommendation for this Mac. The kit goes without an AI model."
        case .userChoice: "You chose no AI model. The space it would take stays free."
        case .nothingFitsBudget: "No model fits the space you set aside. Give it more space on This Mac."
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
                HStack(spacing: 8) {
                    Text(v.name).font(Theme.Font.headline)
                    DottedLeader().frame(minWidth: 16)
                    Text("\(formatBytes(budget)) set aside").font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                }
                GeometryReader { g in
                    HStack(spacing: 1) {
                        bar(knowledge, of: budget, width: g.size.width, color: Theme.accent)
                        bar(ai, of: budget, width: g.size.width, color: Theme.accentMuted)
                        bar(reserve, of: budget, width: g.size.width, color: Theme.textTertiary)
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 6)
                .background(Theme.strokeHairline, in: RoundedRectangle(cornerRadius: 3))
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .accessibilityHidden(true)
                HStack(spacing: 14) {
                    if knowledge > 0 { legend("Knowledge", knowledge, Theme.accent) }
                    if ai > 0 { legend("AI model", ai, Theme.accentMuted) }
                    legend("Reserve", reserve, Theme.textTertiary)
                }
                .font(Theme.Font.caption)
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
            Text(title).foregroundStyle(Theme.textSecondary)
            Text(formatBytes(bytes)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
        }
    }
}

private struct ArchiveRow: View {
    @Environment(AppModel.self) private var model
    let archive: PlannedArchive

    var body: some View {
        let editable = (archive.status == .excludedByUser || model.isTicked(archive))
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { model.isTicked(archive) }, set: { _ in model.toggle(archive) })) {
                Text(archive.entry.title.current)
            }
            .toggleStyle(.checkbox)
            .disabled(!editable)
            .layoutPriority(1)
            DottedLeader().frame(minWidth: 16)
            switch archive.status {
            case .doesNotFit:
                Text("doesn't fit").foregroundStyle(Theme.textSecondary)
                if let l = archive.lighterAlternative {
                    Button(l.flavour == .nopic ? "Without pictures" : "Lighter") { model.useLighter(archive) }
                        .buttonStyle(.link)
                }
            case .blockedByFileSystem:
                Text("too big for this disk's format").foregroundStyle(Theme.textSecondary)
            case .included, .excludedByUser:
                EmptyView()
            }
            Text(formatBytes(archive.sizeBytes)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            Link(destination: Links.kiwixPage(archive.entry)) { Image(systemName: "arrow.up.right").foregroundStyle(Theme.textSecondary) }
                .help("Open this archive's page at Kiwix")
                .accessibilityLabel("Open this archive's page at Kiwix")
        }
        .padding(.vertical, 2)
        .foregroundStyle(archive.status == .included || archive.status == .excludedByUser ? Theme.textPrimary : Theme.textSecondary)
    }
}

private struct LinkRow: View {
    let title: LocalizedStringKey
    let url: URL
    var body: some View {
        Link(destination: url) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Theme.textPrimary)
                DottedLeader().frame(minWidth: 16)
                Image(systemName: "arrow.up.right").foregroundStyle(Theme.accent)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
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
                step(4, "When loading the model, set Context Length to \(ctx(m)) tokens.") { EmptyView() }
                step(5, "Load the model and ask it a question with Wi‑Fi turned off.") { EmptyView() }
                if !model.isManual {
                Text("To keep models on an external disk, change the models folder in LM Studio's settings, then turn on “Keep models on the chosen disk” in My Kit.")
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24)
        .frame(width: 480)
    }

    private func ctx(_ m: ModelEntry) -> String {
        String(RulePlanner.contextTokens(memoryBytes: model.hardware.memoryBytes, modelBytes: m.sizeBytes))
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

enum Links {
    static let lmStudio = URL(string: "https://lmstudio.ai")!
    static let rubisDownload = URL(string: "https://github.com/Di-kairos/rubis-releases/releases/latest")!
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
        switch Bundle.main.preferredLocalizations.first { case "uk": uk; case "ru": ru; default: en }   // ark-hub D-007
    }
}
