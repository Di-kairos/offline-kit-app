// «Проверка»: выключи Wi‑Fi и проверь три вещи; «Сохранить план» (SPEC §3).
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
            Section {
                Text("Turn off Wi‑Fi and check each item.")
                Toggle("An article opens in Kiwix", isOn: $kiwixOK).toggleStyle(.checkbox)
                if hasModel {
                    Toggle("The AI model answers in LM Studio", isOn: $aiOK).toggleStyle(.checkbox)
                }
                Toggle("A route builds in Organic Maps on the phone", isOn: $phoneOK).toggleStyle(.checkbox)
            } footer: {
                if kiwixOK && (aiOK || !hasModel) && phoneOK {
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
        }
        .formStyle(.grouped)
        .navigationTitle("Check")
        .fileExporter(isPresented: $exporting, document: file, contentType: MarkdownFile.readableContentTypes[0],
                      defaultFilename: String(localized: "Offline kit plan")) { _ in }
    }

    /// В плане нет модели (Intel, мало памяти) — пункт про ИИ не проверяем.
    private var hasModel: Bool {
        if case .success(let plan)? = model.plan, case .none = plan.model { return false }
        return true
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
