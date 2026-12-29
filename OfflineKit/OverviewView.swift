// «Огляд» (D-016): стартовый экран — четыре шага набора трек-листом Rubis и одна кнопка «Продовжити».
import SwiftUI
import KitCore

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: AppSection?
    @AppStorage("check.kiwix") private var kiwixOK = false
    @AppStorage("check.ai") private var aiOK = false
    @AppStorage("check.phone") private var phoneOK = false
    @AppStorage("lists.have") private var haveRaw = ""
    /// entryID готовых архивов, чей файл лежит в текущей папке набора (проверка с доступом песочницы).
    @State private var onDisk: Set<String> = []
    /// Где установлен Rubis (комната «Музика»); nil — не установлен. Ищет LaunchServices, без сети.
    @State private var rubis: URL?
    static let rubisID = "com.dikairos.escapement"

    private struct Step: Identifiable {
        let section: AppSection, detail: Text, status: Text, done: Bool
        /// Куда ведёт «Продовжити», если не в сам раздел шага.
        var next: AppSection? = nil
        var id: AppSection { section }
    }

    var body: some View {
        let steps = self.steps
        let next = steps.first { !$0.done }.map { $0.next ?? $0.section }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 14) {
                    ArkEmblem(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your Digital Ark").font(Theme.Font.display).tracking(-0.4).foregroundStyle(Theme.textPrimary)
                        Text("AI, knowledge and culture that stay with you when the internet is gone.")
                            .font(Theme.Font.displayItalic).foregroundStyle(Theme.accent)
                    }
                }
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.strokeHairline).frame(height: 1)
                    Text("\(steps.filter(\.done).count) of \(steps.count) steps done")
                        .font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    Rectangle().fill(Theme.strokeHairline).frame(height: 1)
                }
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { n, step in stepRow(step, number: n + 1) }
                }
                Button(next == nil ? "Open Collection" : "Continue") { selection = next ?? .ark }
                    .buttonStyle(OutlineButtonStyle())
                    .keyboardShortcut(.defaultAction)
                // Комнаты ковчега (ark-hub D-002, D-009): знания, музыка (Rubis), коллекция, ключи. Ключи — без данных: они только за Touch ID.
                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel("Ark").padding(.bottom, 4)
                    // Знання — не повтор шагов, а состояние комнаты: сколько архивов уже на диске.
                    roomRow("Knowledge", detail: Text("AI model and knowledge archives for your disk"),
                            status: next == nil ? Text("done") : archivesOnDisk.map { Text("archives: \($0.done) of \($0.total)") } ?? Text(verbatim: "—"),
                            done: next == nil) { selection = next ?? .kit }
                    // Музика — отдельное приложение Rubis: открыть его или страницу загрузки (браузер, только по нажатию).
                    roomRow("Music", spokenTitle: rubis == nil ? Text("Music — open the Rubis download page") : Text("Music — open Rubis"), detail: Text("Rubis — a player that plays music exactly as it was recorded") + Text(verbatim: " · ")
                                + (rubis == nil ? Text("the download page opens in your browser") : Text("opens Rubis")),
                            status: rubis == nil ? Text("not installed") : Text("installed"), done: rubis != nil) {
                        // Rubis не запустился (удалён, повреждён) — показываем «не встановлено», следующее нажатие ведёт на загрузку.
                        if let rubis {
                            NSWorkspace.shared.openApplication(at: rubis, configuration: .init()) { _, error in
                                if error != nil { Task { @MainActor in self.rubis = nil } }
                            }
                        } else { NSWorkspace.shared.open(Links.rubisDownload) }
                    }
                    roomRow("Your Collection", detail: Text("Music, films and books worth keeping"),
                            status: Text("you have \(haveCount)"), done: false) { selection = .ark }
                    // Заранее говорим, чем открывается: чтобы запрос пароля Mac не стал неожиданностью.
                    roomRow("Keys", detail: Text("Where the things you can't lose are kept") + Text(verbatim: " · ")
                                + Text("opens with a fingerprint or the Mac password") + Text(verbatim: "\n")
                                + Text("An encrypted safe and shares of a secret are made with the free Paranoid Tools app — instructions inside."),
                            status: Text(Image(systemName: "lock")) + Text(verbatim: " ") + Text("under lock"),
                            spoken: Text("under lock"), done: false) { selection = .keys }
                }
            }
            .padding(32)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .task { rubis = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.rubisID) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            rubis = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.rubisID)
        }
        // Перепроверка при смене готовых файлов и при подключении/отключении/смене диска; при каждом входе на экран — тоже.
        // ponytail: две папки на одном томе различаются только при повторном входе на «Огляд».
        .task(id: model.downloads.items.compactMap { $0.checkedOK ? $0.finished?.path : nil } + [model.chosenVolume?.uuid ?? "-"]) { onDisk = filesOnDisk() }
    }

    /// Строка трек-листа: номер · название и пояснение · лидер · состояние.
    private func stepRow(_ step: Step, number: Int) -> some View {
        Button { selection = step.section } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: "\(number)").font(Theme.Font.numeric).foregroundStyle(Theme.textMuted).frame(width: 16, alignment: .trailing)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(step.section.title).font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                        DottedLeader()
                        step.status.font(Theme.Font.numeric).foregroundStyle(step.done ? Theme.accent : Theme.textMuted)
                    }
                    step.detail.font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityValue(step.done ? Text("Done") : Text("Not done"))
    }

    /// Строка комнаты: название и пояснение · лидер · состояние; без номера — комнаты не шаги.
    private func roomRow(_ title: LocalizedStringKey, spokenTitle: Text? = nil, detail: Text, status: Text, spoken: Text? = nil, done: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title).font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                    DottedLeader()
                    status.font(Theme.Font.numeric).foregroundStyle(done ? Theme.accent : Theme.textMuted)
                }
                detail.font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(spokenTitle ?? Text(title))
        .accessibilityValue(spoken ?? status)   // без значка замка: VoiceOver не читает его дважды
        .accessibilityHint(detail)
    }

    /// Архивы плана на диске / всего; nil — считать нечего (план не готов, набор для другого Mac, архивов нет).
    private var archivesOnDisk: (done: Int, total: Int)? {
        let wanted = Set(model.archivesToDownload.map(\.id))
        guard !model.isManual, !wanted.isEmpty else { return nil }
        return (onDisk.intersection(wanted).count, wanted.count)
    }

    private var haveCount: Int { haveRaw.split(separator: "\n").count }

    /// Готовый файл засчитываем, только если он в выбранной сейчас папке и на месте (диск подключён, файл не удалён).
    /// Внешняя папка видна только с открытым доступом закладки — открываем на время проверки.
    private func filesOnDisk() -> Set<String> {
        guard let folder = try? model.openKitFolder() else { return [] }
        defer { folder.close() }
        let root = folder.url.standardizedFileURL.path + "/"
        return Set(model.downloads.items.compactMap { item in
            guard item.checkedOK, item.isOn(volume: folder.volumeUUID), let url = item.finished?.standardizedFileURL, url.path.hasPrefix(root),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.size] as? NSNumber)?.int64Value == item.release.sizeBytes else { return nil }
            return item.entryID
        })
    }

    private var steps: [Step] {
        let hw = model.hardware
        let done = Text("done"), todo = Text("—")
        let macDone = model.scanned != nil || model.planForOther
        let mac = Step(section: .myMac, detail: Text("\(hw.chipName ?? "Mac") · \(hw.memoryBytes >> 30) GB memory"),
                       status: macDone ? done : todo, done: macDone)
        let kit: Step
        switch model.plan {
        case .success(let plan)?:
            let inc = plan.archives.filter { $0.status == .included }
            kit = Step(section: .kit, detail: model.planHasModel ? Text("AI model and \(inc.count) knowledge archives")
                                                                     : Text("\(inc.count) knowledge archives"),
                       status: Text(verbatim: formatBytes(inc.reduce(0) { $0 + $1.sizeBytes })), done: true)
        case .failure(.budgetBelowMinimum(_, 0))?:
            kit = Step(section: .kit, detail: Text("Set aside space for the kit"), status: todo, done: false)
        case .failure?: kit = Step(section: .kit, detail: Text("Not enough space"), status: todo, done: false)
        case nil: kit = Step(section: .kit, detail: Text("Loading the catalog…"), status: todo, done: false)
        }
        // Считаем архивы плана, а не очередь: в очереди может быть меньше, чем в наборе.
        let wanted = Set(model.archivesToDownload.map(\.id))
        let finished = onDisk.intersection(wanted).count
        let downloads: Step
        if model.isManual {   // набор для другого компьютера: качают там, шаг здесь не нужен
            downloads = Step(section: .downloads, detail: Text("Kit for another computer"), status: todo, done: true)
        } else if case .success? = model.plan, wanted.isEmpty {
            downloads = Step(section: .downloads, detail: Text("No archives selected"), status: todo, done: true)
        } else {
            // Идёт или застряла загрузка архива набора → «Завантаження»; иначе запускать из «Мій набір».
            let unfinished = model.downloads.items.contains { $0.finished == nil && wanted.contains($0.entryID) }
            let queued = Set(model.downloads.items.map(\.entryID))
            downloads = Step(section: .downloads,
                             detail: finished == 0 ? Text("Nothing downloaded yet") : Text("Archives on your disk, checked by SHA-256"),
                             status: wanted.isEmpty ? todo : Text(verbatim: "\(finished) / \(wanted.count)"),
                             done: !wanted.isEmpty && finished == wanted.count,
                             next: !unfinished && !wanted.isSubset(of: queued) ? .kit : nil)
        }
        let ready = model.planReady && kiwixOK && phoneOK && (aiOK || !model.planHasModel)
        let check = Step(section: .check, detail: ready ? Text("The kit is ready") : Text("Turn off Wi‑Fi and check the kit"),
                         status: ready ? done : todo, done: ready)
        return [mac, kit, downloads, check]
    }
}

/// Строка «Огляду» — кнопка: шеврон справа и дымка под курсором, чтобы было видно, что она нажимается.
private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                configuration.label
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textMuted).accessibilityHidden(true)
            }
            // Контур шире строки, чтобы текст не сдвигался; контур, а не заливка, — контраст текста не падает.
            .background(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(hover || configuration.isPressed ? Theme.strokeStrong : .clear)
                .padding(.horizontal, -8).padding(.vertical, 2))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
        }
    }
}
