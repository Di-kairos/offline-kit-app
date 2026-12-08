// «Мой Mac»: чип, память, диск под набор, сколько места отдать, ручной ввод (SPEC §3).
import SwiftUI
import KitCore

struct MyMacView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent("Mac", value: chipLine)
                LabeledContent("Memory", value: memoryLine)
                if model.scanned == nil {
                    Text("Couldn't read this Mac's specs. Enter them below.")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Planning for another computer", isOn: $model.planForOther)
                if model.isManual {
                    Picker("Memory", selection: $model.manual.memoryGB) {
                        ForEach(Self.memorySizes, id: \.self) { Text("\($0) GB").tag($0) }
                    }
                    Picker("Processor", selection: $model.manual.arch) {
                        Text("Apple silicon").tag(CPUArch.arm64)
                        Text("Intel").tag(CPUArch.x86_64)
                    }
                    TextField("Free space, GB", value: $model.manual.freeGB, format: .number)
                }
            }
            .onChange(of: model.planForOther) { model.resetBudget() }
            .onChange(of: model.manual) { model.resetBudget() }

            Section("Disk for the kit") {
                if let v = model.archiveVolume {
                    LabeledContent(v.name) {
                        Text("\(formatBytes(v.availableBytes)) free")
                    }
                    if !model.isManual {
                        ChooseDiskButton()
                        if model.downloads.hasUnfinished {
                            Text("Finish or remove the current downloads to change the disk.").foregroundStyle(.secondary)
                        }
                    }
                    BudgetSlider(budget: $model.budget, available: max(v.availableBytes, model.budget))
                }
                if let problem = model.diskProblem, !model.isManual {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("This Mac")
    }

    private var chipLine: String {
        switch (model.isManual, model.hardware.chipName) {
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
            LabeledContent("Space for the kit") {
                HStack {
                    Slider(value: gigabytes, in: 0...Double(available / .gigabyte))
                        .frame(minWidth: 200)
                        .accessibilityValue(formatBytes(budget))
                    Text(formatBytes(budget))
                        .monospacedDigit()
                        .accessibilityHidden(true)
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
        } else {
            Text("Not enough free space on this disk.")
                .foregroundStyle(.secondary)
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
            .disabled(model.downloads.hasUnfinished)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { model.choose(folder: url) }
            }
    }
}
