// «Сохранить план» (SPEC §3 «Проверка»): план текстом в Markdown. Чистая функция — дата приходит снаружи.
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import KitCore

enum PlanMarkdown {
    /// «Save Kit Summary»: текст из текущего плана; плана или тома нет — nil.
    @MainActor static func summary(_ model: AppModel, date: Date) -> String? {
        guard case .success(let plan)? = model.plan, let v = model.archiveVolume else { return nil }
        return render(plan, hardware: model.hardware, archiveVolume: v, date: date)
    }

    static func render(_ plan: Plan, hardware: HardwareProfile, archiveVolume: VolumeInfo, date: Date) -> String {
        var lines: [String] = []
        lines.append("# " + String(localized: "Offline kit summary"))
        lines.append("")
        lines.append(date.formatted(date: .long, time: .omitted))
        lines.append("")
        let chip = hardware.chipName ?? (hardware.arch == .arm64 ? "Apple silicon" : "Intel")
        lines.append("- Mac: \(chip), " + String(localized: "\(hardware.memoryBytes >> 30) GB"))
        lines.append("- " + String(localized: "Disk for the kit: \(archiveVolume.name)"))
        lines.append("")

        lines.append("## " + String(localized: "AI model"))
        lines.append("")
        switch plan.model {
        case .model(let m, let status, _, _):
            lines.append("**\(m.title?.current ?? m.name)** — \(m.name), \(m.variant), \(formatBytes(m.sizeBytes))")
            lines.append("")
            lines.append(m.why.current)
            if status != .included { lines += ["", String(localized: "Doesn't fit the space you set aside.")] }
            lines.append("")
            lines.append("1. " + String(localized: "Install LM Studio: \(Links.lmStudio.absoluteString)"))
            lines.append("2. " + String(localized: "Paste this link into LM Studio's search: \(m.hfURL.absoluteString)"))
            lines.append("3. " + String(localized: "Download the model, load it and ask a question with Wi‑Fi turned off."))
            let ctx = String(RulePlanner.contextTokens(memoryBytes: hardware.memoryBytes, modelBytes: m.sizeBytes))
            lines.append("4. " + String(localized: "When loading the model, set Context Length to \(ctx) tokens."))
        case .none:
            lines.append(String(localized: "No tested recommendation for this Mac."))
        }
        lines.append("")

        let included = plan.archives.filter { $0.status == .included }
        lines.append("## " + String(localized: "Knowledge"))
        lines.append("")
        for a in included {
            lines.append("- [\(a.entry.title.current)](\(Links.kiwixPage(a.entry).absoluteString)) — \(formatBytes(a.sizeBytes))")
        }
        lines.append("")
        lines.append(String(localized: "Read the archives in Kiwix."))
        lines.append("")

        lines.append("## " + String(localized: "Phone"))
        lines.append("")
        lines.append("- [Organic Maps](\(Links.organicMaps.absoluteString))")
        lines.append("- [Kiwix for iPhone](\(Links.kiwixIOS.absoluteString))")
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Обёртка для `fileExporter`.
struct MarkdownFile: FileDocument {
    static let readableContentTypes: [UTType] = [UTType(filenameExtension: "md") ?? .plainText]
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
