// «Мой Mac»: чип, память, диск под набор, сколько места отдать, ручной ввод (SPEC §3).
import SwiftUI
import KitCore

struct MyMacView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Page(title: "This Mac", subtitle: "Chip, memory and the space for the kit") {
            PageSection("Mac") {
                LeaderRow(title: Text("Mac")) { Text(chipLine) }
                LeaderRow(title: Text("Memory")) { Text(memoryLine) }
                if model.scanned == nil, !model.planForOther {
                    Note("Couldn't read this Mac's specs. Enter them below — the downloads still go to this Mac.")
                    Button("Detect Again") { model.rescan() }.buttonStyle(OutlineButtonStyle())
                }
                Toggle("Kit for another computer", isOn: $model.planForOther).toggleStyle(.switch)
                if model.needsSpecs {
                    Picker("Memory", selection: $model.manual.memoryGB) {
                        ForEach(Self.memorySizes, id: \.self) { Text("\($0) GB").tag($0) }
                    }
                    .fixedSize()
                    Picker("Processor", selection: $model.manual.arch) {
                        Text("Apple silicon").tag(CPUArch.arm64)
                        Text("Intel").tag(CPUArch.x86_64)
                    }
                    .fixedSize()
                }
                if model.isManual {   // свободное место другого компьютера; у этого Mac — с выбранного диска
                    LabeledContent("Free space, GB") {
                        TextField("Free space, GB", value: $model.manual.freeGB, format: .number)
                            .labelsHidden().frame(width: 90)
                    }
                    .fixedSize()
                }
            }
            .onChange(of: model.planForOther) { model.resetBudget() }
            .onChange(of: model.manual) { model.resetBudget() }

            PageSection("Disk for the kit") {
                if let v = model.archiveVolume {
                    LeaderRow(title: Text(v.name)) { Text("\(formatBytes(v.availableBytes)) free") }
                    if !model.isManual, let folder = model.kitFolderName {
                        LeaderRow(title: Text("Folder")) { Text(verbatim: folder) }
                    }
                    BudgetSlider(budget: $model.budget, available: max(v.availableBytes, model.budget))
                }
                if !model.isManual {   // и без прочитанного тома: иначе выхода нет (Codex, юзабилити S08)
                    ChooseDiskButton()
                    if model.downloads.hasUnfinished {
                        Note("Finish or remove the current downloads to change the disk.")
                    }
                }
                if let problem = model.diskProblem, !model.isManual {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .navigationTitle("This Mac")
    }

    private var chipLine: String {
        switch (model.needsSpecs, model.hardware.chipName) {
        case (false, let chip?): chip
        case _ where model.hardware.arch == .x86_64: String(localized: "Intel")
        default: String(localized: "Apple silicon")
        }
    }

    private var memoryLine: String {
        String(localized: "\(model.hardware.memoryBytes >> 30) GB")
    }

    static let memorySizes = [8, 16, 18, 24, 32, 36, 48, 64, 96, 128, 192, 256, 512]
}

/// Сколько места отдать под архивы. Округление до 1 ГБ (без `step`: он рисует риски).
private struct BudgetSlider: View {
    @Binding var budget: Bytes
    let available: Bytes

    var body: some View {
        if available >= .gigabyte {
            VStack(alignment: .leading, spacing: 6) {
                LeaderRow(title: Text("Space for the kit")) { Text(formatBytes(budget)) }
                    .accessibilityHidden(true)   // у слайдера свои название и значение
                Slider(value: gigabytes, in: 0...Double(available / .gigabyte))
                    .accessibilityLabel("Space for the kit")
                    .accessibilityValue(formatBytes(budget))
            }
        } else {
            Note("Not enough free space on this disk.")
        }
    }

    private var gigabytes: Binding<Double> {
        Binding(get: { Double(budget / .gigabyte) }, set: { budget = Bytes($0.rounded()) * .gigabyte })
    }
}

/// «Выбрать диск…»: папка для набора, запоминается закладкой.
struct ChooseDiskButton: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false

    var body: some View {
        Button("Choose Disk…") { picking = true }
            .buttonStyle(OutlineButtonStyle())
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { Task { await model.choose(folder: url) } }
            }
    }
}
