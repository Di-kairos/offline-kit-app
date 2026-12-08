// «Тест офлайн» (бывшая «Проверка», D-016): выключи Wi‑Fi и проверь три вещи; «Сохранить план» (SPEC §3).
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
        Page(title: "Offline Check", subtitle: "Make sure everything works without the internet") {
            PageSection("Check without the network") {
                Note("Turn off Wi‑Fi and check each item.")
                Toggle("An article opens in Kiwix", isOn: $kiwixOK).toggleStyle(.checkbox)
                if hasModel {
                    Toggle("The AI model answers in LM Studio", isOn: $aiOK).toggleStyle(.checkbox)
                }
                Toggle("A route builds in Organic Maps on the phone", isOn: $phoneOK).toggleStyle(.checkbox)
                if model.planReady && kiwixOK && (aiOK || !hasModel) && phoneOK {
                    Label("The kit is ready", systemImage: "checkmark.seal")
                        .font(Theme.Font.headline).foregroundStyle(Theme.accent).padding(.top, 6)
                }
            }
            PageSection("Kit summary") {
                Note("What's in the kit, as a text file: model, archives, links.")
                Button("Save Kit Summary…") { prepareExport() }.buttonStyle(OutlineButtonStyle()).disabled(markdown == nil)
            }
        }
        .navigationTitle("Offline Check")
        .fileExporter(isPresented: $exporting, document: file, contentType: MarkdownFile.readableContentTypes[0],
                      defaultFilename: String(localized: "Offline kit summary")) { _ in }
    }

    private var hasModel: Bool { model.planHasModel }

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
