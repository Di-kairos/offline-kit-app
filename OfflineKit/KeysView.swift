// «Ключі» (D-020, ark-hub D-003): раздел ковчега — карта, где лежит то, что нельзя потерять, без самих секретов.
// Открывается свёрнутым; показ — после Touch ID или пароля Mac (LocalAuthentication); закрывается при уходе из раздела,
// сне, блокировке экрана и смене пользователя. Карта в памяти — только пока раздел открыт.
import AppKit
import LocalAuthentication
import SwiftUI

extension KeysGroup {
    var title: LocalizedStringKey {
        switch self {
        case .family: "For Family"
        case .accounts: "Accounts"
        case .devices: "Devices"
        case .money: "Money"
        case .documents: "Documents"
        case .health: "Health"
        }
    }
}

extension Links {
    /// GUIDE Paranoid Tools: фиксированные адреса, без данных строки. Открываются только по нажатию.
    static let paranoidVault = URL(string: "https://github.com/Di-kairos/paranoid-tools/blob/main/GUIDE.md#1-securetrash--wipe-files-and-the-encrypted-vault")!
    /// ASSUMPTION: отдельного раздела Recovery Drill в GUIDE нет — ведём на seedsplit (разделение и сборка частей).
    static let paranoidDrill = URL(string: "https://github.com/Di-kairos/paranoid-tools/blob/main/GUIDE.md#5-seedsplit--split-a-secret-into-shares-shamirs-scheme")!
}

/// Завершение `NSPrintOperation` (успех, отмена, ошибка) — в замыкание: AppKit зовёт селектор у NSObject.
@MainActor private final class PrintCompletion: NSObject {
    let done: () -> Void
    init(_ done: @escaping () -> Void) { self.done = done }
    /// AppKit зовёт на главном потоке, по завершении листа печати.
    @objc func printOperationDidRun(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { done() }
}

/// Состояние раздела: карта в памяти только после проверки владельца и до первой причины закрыться.
@MainActor @Observable
final class KeysModel {
    /// nil — раздел закрыт (или карту не удалось прочитать).
    private(set) var map: KeysMap?
    private(set) var failure: String?
    private(set) var unlocking = false
    let vault: KeysVault
    /// Окно-владелец карты: в нём показ, печать, заслонка ⌘M и завершение редактирования при закрытии.
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private let authenticate: @MainActor (String) async -> Bool
    /// Можно ли показать карту прямо сейчас: приложение активно, окно видно и не свёрнуто.
    @ObservationIgnored private let canShow: @MainActor (NSWindow?) -> Bool
    /// Растёт при каждом закрытии: закрытие во время проверки владельца отменяет показ (токен попытки).
    @ObservationIgnored private var locks = 0
    @ObservationIgnored nonisolated(unsafe) private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    /// Текущая печать этой карты — до её завершения: операция, лист, лист-панель на окне, обработчик завершения.
    @ObservationIgnored private(set) var printing: NSPrintOperation?
    @ObservationIgnored private var printView: NSTextView?
    @ObservationIgnored private var printSheet: NSWindow?
    @ObservationIgnored private var printCompletion: PrintCompletion?
    /// Непрозрачная заслонка AppKit на окне-владельце на время свёрнутости.
    @ObservationIgnored private(set) var cover: NSView?

    /// Когда карта закрывается сама: приложение потеряло активность, скрыто (⌘H), окно сворачивается (⌘M — до снимка
    /// для Dock), сон, сон экрана, смена пользователя, блокировка экрана. `screenIsLocked` может опоздать — потеря
    /// активности приложения закрывает раньше. `didDeminiaturize` не закрывает — снимает заслонку.
    static var lockNotifications: [(NotificationCenter, Notification.Name)] {
        let app = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        return [(app, NSApplication.didResignActiveNotification), (app, NSApplication.willHideNotification),
                (app, NSWindow.willMiniaturizeNotification), (app, NSWindow.didDeminiaturizeNotification),
                (ws, NSWorkspace.willSleepNotification), (ws, NSWorkspace.screensDidSleepNotification),
                (ws, NSWorkspace.sessionDidResignActiveNotification),
                (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"))]
    }

    /// - Parameters:
    ///   - sources: откуда слушать причины закрыться; в тестах — свой локальный центр, не системный.
    ///   - canShow: проверка «можно показать»; в тестах подменяется (тестовый хост не обязан быть активным).
    init(vault: KeysVault = .app, authenticate: @escaping @MainActor (String) async -> Bool = KeysModel.deviceOwner,
         canShow: @escaping @MainActor (NSWindow?) -> Bool = KeysModel.appCanShow,
         sources: [(NotificationCenter, Notification.Name)] = KeysModel.lockNotifications) {
        self.vault = vault
        self.authenticate = authenticate
        self.canShow = canShow
        for (center, name) in sources {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.handle(name, window: window) }
            }
            tokens.append((center, token))
        }
    }

    deinit { for (center, token) in tokens { center.removeObserver(token) } }

    static func appCanShow(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return NSApp.isActive && window.isVisible && !window.isMiniaturized
    }

    private func handle(_ name: Notification.Name, window: NSWindow?) {
        if name == NSWindow.didDeminiaturizeNotification {
            if let window, window === self.window { cover?.removeFromSuperview(); cover = nil }
            return
        }
        // Окно Touch ID / пароля — системное: пока идёт проверка владельца, приложение теряет активность законно.
        if name == NSApplication.didResignActiveNotification && unlocking { return }
        lock()
        // ⌘M: синхронно накрыть окно-владельца непрозрачным видом AppKit — снимок для Dock берёт уже заслонку,
        // не дожидаясь перерисовки SwiftUI. Снимается после разворота.
        if name == NSWindow.willMiniaturizeNotification, let window, window === self.window, cover == nil,
           let content = window.contentView {
            let v = NSView(frame: content.bounds)
            v.wantsLayer = true
            v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            v.autoresizingMask = [.width, .height]
            content.addSubview(v, positioned: .above, relativeTo: nil)
            cover = v
            window.displayIfNeeded()
        }
    }

    /// Touch ID или пароль учётной записи Mac.
    static func deviceOwner(_ reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    func unlock() async {
        guard map == nil, !unlocking else { return }
        unlocking = true
        defer { unlocking = false }
        let attempt = locks
        guard await authenticate(String(localized: "show the map of where your keys are kept")), attempt == locks else { return }
        // Окно Touch ID уходит не мгновенно: ждём возврата активности до 1 с; не вернулась, окно скрыто или попытку
        // перебило закрытие — карту не открываем.
        // ponytail: опрос раз в 50 мс; если окажется мало — ждать didBecomeActive.
        for _ in 0..<20 where !canShow(window) && attempt == locks { try? await Task.sleep(for: .milliseconds(50)) }
        guard attempt == locks, canShow(window) else { return }
        do {
            map = try vault.load()
            failure = nil
        } catch {
            // Нечитаемую карту не подменяем пустой и не перезаписываем: раздел остаётся закрытым.
            failure = String(localized: "Couldn't read the map from the Keychain. Nothing was changed.")
        }
    }

    func lock() {
        locks += 1
        map = nil
        window?.makeFirstResponder(nil)   // поле «де» не остаётся в редактировании
        cancelPrinting()
    }

    /// Операция печати открытой карты, привязанная к этому сеансу; карта закрыта — nil.
    func printOperation(date: Date) -> NSPrintOperation? {
        guard let map else { return nil }
        let op = KeysPrint.operation(map, date: date)
        printing = op
        printView = op.view as? NSTextView
        return op
    }

    /// Системный диалог печати — листом на окне-владельце. Не печатаем без окна и поверх чужого листа: панель в очереди
    /// за другим листом не снять при закрытии.
    func print() async {
        // Лист подтверждения («Друкувати карту?») уходит с окна не мгновенно — ждём до 1 с.
        for _ in 0..<20 where window?.attachedSheet != nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard printing == nil, let window, window.attachedSheet == nil, let op = printOperation(date: .now) else { return }
        let completion = PrintCompletion { [weak self, weak op] in
            guard let self, let op, self.printing === op else { return }
            self.clearPrinting()   // напечатали, отменили или ошибка — лист и ссылки не держим
        }
        printCompletion = completion
        op.runModal(for: window, delegate: completion, didRun: #selector(PrintCompletion.printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil)
        printSheet = window.attachedSheet   // панель именно этой операции: до вызова листа на окне не было
    }

    /// Снять панель этой печати вместе с вложенными листами (Save as PDF, предупреждения) и стереть лист.
    private func cancelPrinting() {
        if let sheet = printSheet, let parent = sheet.sheetParent {
            func end(_ w: NSWindow) { while let child = w.attachedSheet { end(child); w.endSheet(child, returnCode: .cancel) } }
            end(sheet)
            parent.endSheet(sheet, returnCode: .cancel)
        }
        clearPrinting()
    }

    private func clearPrinting() {
        printView?.textStorage?.setAttributedString(NSAttributedString())
        printView = nil
        printing = nil
        printSheet = nil
        printCompletion = nil
    }

    /// Правка открытой карты: сначала Keychain, потом экран — на экране только то, что сохранено.
    func edit(_ change: (inout KeysMap) -> Void) {
        guard var next = map else { return }
        change(&next)
        guard next != map else { return }
        do {
            try vault.save(next)
            map = next
            failure = nil
        } catch {
            failure = String(localized: "Couldn't save the change to the Keychain. Try again.")
        }
    }
}

/// Печать карты (Codex №6): сразу системный диалог — принтер или «Зберегти як PDF», место выбирает человек.
/// Приложение само файл не пишет: ни промежуточного PDF, ни «Завантажень». Общий PDF ковчега карту не содержит.
enum KeysPrint {
    /// Текст листа: строка «зберігайте як документ», дата, группы; скрытые позиции не печатаются.
    @MainActor static func text(_ map: KeysMap, date: Date) -> NSAttributedString {
        let out = NSMutableAttributedString()
        func add(_ s: String, _ font: NSFont, color: NSColor = .black, after: CGFloat = 4) {
            let p = NSMutableParagraphStyle(); p.paragraphSpacing = after
            out.append(NSAttributedString(string: s + "\n", attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p]))
        }
        let serif = NSFont(descriptor: NSFont.systemFont(ofSize: 22, weight: .semibold).fontDescriptor.withDesign(.serif) ?? NSFont.systemFont(ofSize: 22).fontDescriptor, size: 22) ?? .systemFont(ofSize: 22)
        add(String(localized: "Keys"), serif, after: 2)
        add(String(localized: "A map of where the keys are kept. Keep it like a document."), .systemFont(ofSize: 11, weight: .medium), after: 2)
        add(date.formatted(date: .long, time: .omitted), .systemFont(ofSize: 10), color: .darkGray, after: 14)
        for group in KeysGroup.allCases {
            let template = KeysTemplate.items.filter { $0.group == group }.map { ($0.id, $0.question) }
            let own = map.entries.filter { $0.group == group && $0.question != nil }.map { ($0.id, $0.question ?? "") }
            let rows = (template + own).filter { !map.hidden.contains($0.0) }
            guard !rows.isEmpty else { continue }
            add(String(localized: group.printTitle).uppercased(), .systemFont(ofSize: 9, weight: .semibold), color: .darkGray, after: 6)
            for (id, question) in rows {
                let e = map.entry(id) ?? KeyEntry(id: id)
                add((e.have ? "☑ " : "☐ ") + question, .systemFont(ofSize: 11, weight: .medium), after: 1)
                var details = [e.location.isEmpty ? "—" : e.location]
                if e.inVault { details.append(String(localized: "In an encrypted vault")) }
                if e.split { details.append(String(localized: "Split into shares")) }
                add("    " + details.joined(separator: " · "), .systemFont(ofSize: 11), color: .darkGray, after: 8)
            }
        }
        return out
    }

    /// Операция печати: только диалог системы, задание — в очередь принтера (или PDF туда, куда укажет человек).
    @MainActor static func operation(_ map: KeysMap, date: Date) -> NSPrintOperation {
        let info = NSPrintInfo()
        info.jobDisposition = .spool
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.topMargin = 48; info.bottomMargin = 48; info.leftMargin = 54; info.rightMargin = 54
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(text(map, date: date))
        view.backgroundColor = .white
        view.sizeToFit()
        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.jobTitle = String(localized: "Keys")
        return op
    }
}

extension KeysGroup {
    /// Заголовок группы на листе (тот же текст, что на экране).
    var printTitle: String.LocalizationValue {
        switch self {
        case .family: "For Family"
        case .accounts: "Accounts"
        case .devices: "Devices"
        case .money: "Money"
        case .documents: "Documents"
        case .health: "Health"
        }
    }
}

struct KeysView: View {
    @State private var keys = KeysModel()
    /// Раскрытая строка — одна за раз.
    @State private var expanded: String?
    @State private var showHidden = false
    @State private var deleting: String?
    @State private var adding: KeysGroup?
    @State private var newQuestion = ""
    @State private var printing = false

    var body: some View {
        Page(title: "Keys", subtitle: "Where the things you can't lose are kept") {
            PageSection("About the map") {
                Note("A map of what you can't lose and can't replace after a leak — without the secrets themselves. For your family: what exists and where it is.")
                Note("The app doesn't sync the map. It won't move to a new Mac — paper is for that.")
                Note("The map opens after Touch ID or your Mac password and closes when you leave this section or lock the Mac. Anyone who knows this Mac account's password can see it.")
            }
            if let failure = keys.failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textPrimary)
            }
            if let map = keys.map { content(map) } else { locked }
        }
        .navigationTitle("Keys")
        .onDisappear { keys.lock() }
        .onChange(of: keys.map == nil) { _, closed in
            guard closed else { return }
            // Закрыли — ни черновиков, ни открытых диалогов, ни поля в редактировании.
            expanded = nil; adding = nil; deleting = nil; printing = false; newQuestion = ""; showHidden = false
        }
        .confirmationDialog("Delete this entry?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Entry", role: .destructive) {
                if let id = deleting { keys.edit { $0.delete(id) }; if expanded == id { expanded = nil } }
                deleting = nil
            }
        } message: {
            Text("Copies you've already printed stay as they are. To keep the entry but not see it, use Hide.")
        }
        .alert("Print the map?", isPresented: $printing) {
            Button("Print…") {
                Task { await keys.print() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A shared or office printer may keep a copy of the job. If you choose Save as PDF, don't put the file in iCloud Drive, and remember that Spotlight indexes PDFs in most folders. Keep the paper like a document.")
        }
        .alert("New entry", isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            TextField("Where is …?", text: $newQuestion)
            Button("Add") {
                if let group = adding { var id: String?; keys.edit { id = $0.addOwn(question: newQuestion, group: group) }; expanded = id }
                adding = nil
            }
            Button("Cancel", role: .cancel) { adding = nil }
        } message: {
            Text("Ask “where?”, not what the secret is: for example, “Where is the spare key to the cottage?”")
        }
    }

    private var locked: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                // Снимок окна для восстановления после перезапуска не должен содержать карту.
                NSApp.windows.forEach { $0.disableSnapshotRestoration() }
                keys.window = NSApp.keyWindow   // окно, где нажали «Показати карту», — владелец карты
                Task { await keys.unlock() }
            } label: { Label("Show Map", systemImage: "touchid") }
                .buttonStyle(OutlineButtonStyle())
                .disabled(keys.unlocking)
                .help("Touch ID or your Mac password")
        }
    }

    @ViewBuilder private func content(_ map: KeysMap) -> some View {
        HStack {
            Button { keys.lock() } label: { Label("Hide Map", systemImage: "lock") }
            Button { printing = true } label: { Label("Print Map…", systemImage: "printer") }
                .help("Print on paper or save as PDF where you choose")
            Spacer()
            if !map.hidden.isEmpty || showHidden {
                Button(showHidden ? String(localized: "Done") : String(localized: "Show Hidden (\(map.hidden.count))")) { showHidden.toggle() }
            }
        }
        ForEach(KeysGroup.allCases, id: \.self) { group in
            PageSection(verbatimLabel: Text(group.title)) {
                ForEach(rows(group, map), id: \.id) { r in row(r.id, r.question, map) }
                Button { newQuestion = ""; adding = group } label: { Label("Add Entry…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent).padding(.top, 2)
            }
        }
    }

    private func rows(_ group: KeysGroup, _ map: KeysMap) -> [(id: String, question: String)] {
        let template = KeysTemplate.items.filter { $0.group == group }.map { (id: $0.id, question: $0.question) }
        let own = map.entries.filter { $0.group == group && $0.question != nil }.map { (id: $0.id, question: $0.question ?? "") }
        return (template + own).filter { showHidden || !map.hidden.contains($0.id) }
    }

    private func row(_ id: String, _ question: String, _ map: KeysMap) -> some View {
        KeysRow(question: question, entry: map.entry(id) ?? KeyEntry(id: id), hidden: map.hidden.contains(id),
                open: expanded == id,
                location: field(id, \.location, ""), inVault: field(id, \.inVault, false), split: field(id, \.split, false),
                vaultChecked: check(id, .vault), drillChecked: check(id, .drill),
                onToggle: { expanded = expanded == id ? nil : id },
                onHide: {
                    let hidden = map.hidden.contains(id)
                    keys.edit { $0.setHidden(id, !hidden) }
                    if !hidden && !showHidden && expanded == id { expanded = nil }
                },
                onDelete: { deleting = id })
            .id(id)
    }

    /// Поле строки: значение читается из открытой карты; закрыта — пустое (`empty`), старое значение не захватывается.
    private func field<T>(_ id: String, _ path: WritableKeyPath<KeyEntry, T>, _ empty: T) -> Binding<T> {
        Binding(get: { keys.map?.entry(id)?[keyPath: path] ?? empty },
                set: { value in keys.edit { $0.update(id) { $0[keyPath: path] = value } } })
    }

    private func check(_ id: String, _ kind: KeysMap.Check) -> Binding<Bool> {
        Binding(get: { keys.map?.entry(id).map { kind == .vault ? $0.vaultChecked : $0.drillChecked } ?? false },
                set: { on in keys.edit { $0.confirm(id, kind, on) } })
    }
}

/// Строка карты (Pack 2.3): свёрнутая — вопрос и ответ «де» справа; раскрытая — поле, «Готово», «Додатково» с флажками,
/// проверки; «Сховати» и «Видалити запис…» — в меню «⋯». Кружок слева — признак заполненного «де», не кнопка.
struct KeysRow: View {
    let question: String
    let entry: KeyEntry
    let hidden: Bool
    let open: Bool
    @Binding var location: String
    @Binding var inVault: Bool
    @Binding var split: Bool
    @Binding var vaultChecked: Bool
    @Binding var drillChecked: Bool
    let onToggle: () -> Void
    let onHide: () -> Void
    let onDelete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var saved = false
    /// «Додатково» раскрыто, если хоть один флажок уже включён.
    @State private var more: Bool

    init(question: String, entry: KeyEntry, hidden: Bool, open: Bool, location: Binding<String>, inVault: Binding<Bool>,
         split: Binding<Bool>, vaultChecked: Binding<Bool>, drillChecked: Binding<Bool>, onToggle: @escaping () -> Void,
         onHide: @escaping () -> Void, onDelete: @escaping () -> Void) {
        self.question = question; self.entry = entry; self.hidden = hidden; self.open = open
        _location = location; _inVault = inVault; _split = split; _vaultChecked = vaultChecked; _drillChecked = drillChecked
        self.onToggle = onToggle; self.onHide = onHide; self.onDelete = onDelete
        _more = State(initialValue: entry.inVault || entry.split)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button(action: onToggle) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: entry.have ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(entry.have ? Theme.accent : Theme.textTertiary).accessibilityHidden(true)
                        Text(verbatim: question).foregroundStyle(hidden ? Theme.textTertiary : Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)   // длинный вопрос переносится, ответ не сжимается в «…»
                        Spacer(minLength: 12)
                        if !open {
                            Group {
                                if entry.have { Text(verbatim: entry.location).foregroundStyle(Theme.textSecondary) }
                                else { Text("not specified").foregroundStyle(Theme.textTertiary) }
                            }
                            .lineLimit(1).truncationMode(.tail)
                            .frame(minWidth: 120, maxWidth: 220, alignment: .trailing)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(entry.have ? Text(verbatim: entry.location) : Text("not specified"))
                .accessibilityHint(open ? Text("Collapse") : Text("Edit"))
                Menu {
                    Button(hidden ? String(localized: "Unhide") : String(localized: "Hide"), action: onHide)
                    Button("Delete Entry…", role: .destructive, action: onDelete)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("More actions")
            }
            if open { editor }
            if saved {
                Label("Saved", systemImage: "checkmark").font(Theme.Font.caption).foregroundStyle(Theme.accent)
                    .padding(.leading, 26)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Where", text: $location)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(done)
                    .accessibilityLabel("Where")
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
            if location.isEmpty {
                Note("For example: “paper in the safe at home”, “Vault on the Ark disk”, “instructions with a trusted person”.")
            }
            Text("Only say where it's kept, for example “in the blue folder at home”. Don't enter passwords, codes, recovery phrases, document numbers or contact details.")
                .font(Theme.Font.caption).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            Button { more.toggle() } label: {
                Label("More", systemImage: more ? "chevron.down" : "chevron.right").labelStyle(.titleAndIcon)
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent)
            .accessibilityAddTraits(more ? [.isSelected] : [])
            if more {
                flag("In an encrypted vault", $inVault,
                     caption: "Kept in an encrypted vault on a disk — a check that the vault opens without the network will appear")
                flag("Split into shares", $split,
                     caption: "The secret is split into parts between several people — a recovery check on training shares will appear")
            }
            if entry.inVault {
                Toggle("The vault opens without the network", isOn: $vaultChecked).toggleStyle(.checkbox)
                Link("How to make an encrypted vault", destination: Links.paranoidVault).font(Theme.Font.caption)
            }
            if entry.split {
                Toggle("Recovery tested on training shares", isOn: $drillChecked).toggleStyle(.checkbox)
                Note("Practise on a separate training set. Never gather the real shares for a check.")
                Link("Recovery drill", destination: Links.paranoidDrill).font(Theme.Font.caption)
            }
            if entry.inVault || entry.split {
                Text("A check is reset when you change where it's kept or the checkboxes above.")
                    .font(Theme.Font.caption).foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.leading, 26).padding(.bottom, 6)
        .onAppear { focused = true }
    }

    private func flag(_ title: LocalizedStringKey, _ isOn: Binding<Bool>, caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(title, isOn: isOn).toggleStyle(.checkbox)
            Text(caption).font(Theme.Font.caption).foregroundStyle(Theme.textMuted).padding(.leading, 20)
                .lineLimit(1).truncationMode(.tail).help(Text(caption))
        }
    }

    /// Enter или «Готово»: свернуть и на ~1,5 с показать «Збережено» (правка уже в Keychain). Reduce Motion — без анимации.
    private func done() {
        focused = false
        onToggle()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { saved = true }
        AccessibilityNotification.Announcement(String(localized: "Saved")).post()
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.2)) { saved = false }
        }
    }
}
