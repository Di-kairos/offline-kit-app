// «Проверка»: выключи Wi‑Fi и проверь три вещи; «Сохранить план» (SPEC §3). Только в полной версии (SPEC §8).
import SwiftUI
import KitCore

struct CheckView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("check.kiwix") private var kiwixOK = false
    @AppStorage("check.ai") private var aiOK = false
    @AppStorage("check.phone") private var phoneOK = false
    @State private var exporting = false
    @State private var file = MarkdownFile(text: "")

    var body: some View {
        Form {
            if model.purchases.isUnlocked {
                Section {
                    Text("Turn off Wi‑Fi and check each item.")
                    Toggle("An article opens in Kiwix", isOn: $kiwixOK).toggleStyle(.checkbox)
                    Toggle("The AI model answers in LM Studio", isOn: $aiOK).toggleStyle(.checkbox)
                    Toggle("A route builds in Organic Maps on the phone", isOn: $phoneOK).toggleStyle(.checkbox)
                } footer: {
                    if kiwixOK && aiOK && phoneOK {
                        Label("The kit is ready", systemImage: "checkmark.seal.fill").font(.headline)
                    }
                }
                Section {
                    HStack {
                        Text("A copy of the plan as a text file: model, archives, links.")
                        Spacer()
                        Button("Save Plan…") { prepareExport() }.disabled(markdown == nil)
                    }
                }
            } else {
                UnlockSection()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Check")
        .fileExporter(isPresented: $exporting, document: file, contentType: MarkdownFile.readableContentTypes[0],
                      defaultFilename: String(localized: "Offline kit plan")) { _ in }
    }

    private var markdown: String? {
        guard case .success(let plan)? = model.plan, let v = model.archiveVolume else { return nil }
        return PlanMarkdown.render(plan, hardware: model.hardware, archiveVolume: v, date: .now)
    }

    private func prepareExport() {
        guard let text = markdown else { return }
        file = MarkdownFile(text: text)
        exporting = true
    }
}
