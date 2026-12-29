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

/// Где лежит пам'ятка: Keychain этого Mac (`KeysVault`); в тестах — подмена, например с ошибкой записи.
protocol KeysStore {
    func load() throws(KeysVault.Failure) -> KeysMap
    func save(_ map: KeysMap) throws(KeysVault.Failure)
}
extension KeysVault: KeysStore {}

/// Что печатать: заполненные строки или пустой бланк (без мест — только вопросы).
enum KeysPrintMode { case filled, blank }

/// Индикатор «Збережено»: id строки на ~3 с. Таймер держит слабую ссылку только на этот индикатор — ни строки, ни
/// черновика, ни карты; `cancel()` (при закрытии пам'ятки) снимает его сразу.
@MainActor @Observable
final class SavedIndicator {
    private(set) var id: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    func show(_ id: String, for duration: Duration = .seconds(3)) {
        task?.cancel()
        self.id = id
        task = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.id = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        id = nil
    }
}

/// Состояние раздела: карта в памяти только после проверки владельца и до первой причины закрыться.
@MainActor @Observable
final class KeysModel {
    /// nil — раздел закрыт (или карту не удалось прочитать).
    private(set) var map: KeysMap?
    private(set) var failure: String?
    private(set) var unlocking = false
    /// Черновик «де» раскрытой строки — часть открытого сеанса: `lock()` стирает его сразу.
    struct Draft: Equatable { let id: String; var text: String }
    private(set) var draft: Draft?
    enum SaveResult: Equatable { case saved, failed, tooLong }
    let saved = SavedIndicator()

    /// Пам'ятку закрыли, потому что человек перешёл к другой программе (или скрыл эту) — показать причину и «Відкрити знову».
    private(set) var closedBySwitch = false
    let vault: any KeysStore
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
    init(vault: any KeysStore = KeysVault.app, authenticate: @escaping @MainActor (String) async -> Bool = KeysModel.deviceOwner,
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
        let wasOpen = map != nil
        lock()
        if wasOpen && (name == NSApplication.didResignActiveNotification || name == NSApplication.willHideNotification) {
            closedBySwitch = true
        }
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
        guard await authenticate(String(localized: "open the note of where your documents and keys are kept")), attempt == locks else { return }
        // Окно Touch ID уходит не мгновенно: ждём возврата активности до 1 с; не вернулась, окно скрыто или попытку
        // перебило закрытие — карту не открываем.
        // ponytail: опрос раз в 50 мс; если окажется мало — ждать didBecomeActive.
        for _ in 0..<20 where !canShow(window) && attempt == locks { try? await Task.sleep(for: .milliseconds(50)) }
        guard attempt == locks, canShow(window) else { return }
        do {
            map = try vault.load()
            failure = nil
            closedBySwitch = false
        } catch {
            // Нечитаемую карту не подменяем пустой и не перезаписываем: раздел остаётся закрытым.
            failure = String(localized: "Couldn't read the note on this computer. Nothing was changed.")
        }
    }

    func lock() {
        locks += 1
        map = nil
        draft = nil
        saved.cancel()
        closedBySwitch = false
        window?.makeFirstResponder(nil)   // поле «де» не остаётся в редактировании
        cancelPrinting()
    }

    /// Операция печати открытой карты, привязанная к этому сеансу; карта закрыта — nil.
    func printOperation(date: Date, mode: KeysPrintMode = .filled) -> NSPrintOperation? {
        guard let map else { return nil }
        let op = KeysPrint.operation(map, date: date, mode: mode)
        printing = op
        printView = op.view as? NSTextView
        return op
    }

    /// Системный диалог печати — листом на окне-владельце. Не печатаем без окна и поверх чужого листа: панель в очереди
    /// за другим листом не снять при закрытии.
    func print(_ mode: KeysPrintMode = .filled) async {
        // Лист подтверждения («Друкувати карту?») уходит с окна не мгновенно — ждём до 1 с.
        for _ in 0..<20 where window?.attachedSheet != nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard printing == nil, let window, window.attachedSheet == nil, let op = printOperation(date: .now, mode: mode) else { return }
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

    /// Раскрыть строку для правки: черновик — текущее «де»; nil — ни одна строка не раскрыта.
    /// Раскрытие снимает прежнее «Збережено» (иначе оно горит рядом с новой ошибкой); сворачивание после сохранения — нет.
    func beginEditing(_ id: String?) {
        if id != nil { saved.cancel() }
        draft = id.flatMap { id in map?.entry(id).map { Draft(id: id, text: $0.location) } }
    }

    func setDraft(_ text: String) { draft?.text = text }

    /// «Зберегти»: длину проверяем до записи — длинный текст не обрезаем молча; не записалось — черновик цел.
    func saveDraft() -> SaveResult {
        guard let d = draft else { return .failed }
        guard d.text.count <= KeysMap.maxLength else { return .tooLong }
        guard edit({ $0.update(d.id) { $0.location = d.text } }) else { return .failed }
        failure = nil   // на экране то же, что в Keychain: прежняя ошибка не висит рядом с «Збережено»
        draft = nil
        saved.show(d.id)
        return .saved
    }

    /// Своя позиция: id — только если вопрос не пустой и запись удалась; иначе nil, раскрытая строка и черновик целы.
    func addOwn(question: String, group: KeysGroup) -> String? {
        var id: String?
        return edit { id = $0.addOwn(question: question, group: group) } ? id : nil
    }

    /// Правка открытой карты: сначала Keychain, потом экран — на экране только то, что сохранено.
    /// false — не записалось (или пам'ятка закрыта): на экране прежнее, вызывающий оставляет черновик.
    @discardableResult
    func edit(_ change: (inout KeysMap) -> Void) -> Bool {
        guard var next = map else { return false }
        change(&next)
        guard next != map else { return true }
        do {
            try vault.save(next)
            map = next
            failure = nil
            return true
        } catch {
            failure = String(localized: "Couldn't save on this computer. Try again.")
            return false
        }
    }
}

/// Печать карты (Codex №6): сразу системный диалог — принтер или «Зберегти як PDF», место выбирает человек.
/// Приложение само файл не пишет: ни промежуточного PDF, ни «Завантажень». Общий PDF ковчега карту не содержит.
enum KeysPrint {
    /// Текст листа: строка «зберігайте як документ», дата, группы; скрытые позиции не печатаются.
    /// `.filled` — только заполненные строки; `.blank` — все вопросы с пустой линией, без мест и флажков.
    @MainActor static func text(_ map: KeysMap, date: Date, mode: KeysPrintMode = .filled) -> NSAttributedString {
        let out = NSMutableAttributedString()
        func add(_ s: String, _ font: NSFont, color: NSColor = .black, after: CGFloat = 4) {
            let p = NSMutableParagraphStyle(); p.paragraphSpacing = after
            out.append(NSAttributedString(string: s + "\n", attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p]))
        }
        let serif = NSFont(descriptor: NSFont.systemFont(ofSize: 22, weight: .semibold).fontDescriptor.withDesign(.serif) ?? NSFont.systemFont(ofSize: 22).fontDescriptor, size: 22) ?? .systemFont(ofSize: 22)
        add(String(localized: "Keys"), serif, after: 2)
        add(String(localized: "A note of where the keys are kept. Keep it like a document."), .systemFont(ofSize: 11, weight: .medium), after: 2)
        add(date.formatted(date: .long, time: .omitted), .systemFont(ofSize: 10), color: .darkGray, after: 14)
        for group in KeysGroup.allCases {
            let template = KeysTemplate.items.filter { $0.group == group }.map { ($0.id, $0.question) }
            let own = map.entries.filter { $0.group == group && $0.question != nil }.map { ($0.id, $0.question ?? "") }
            let rows = (template + own).filter { !map.hidden.contains($0.0) && (mode == .blank || map.entry($0.0)?.have == true) }
            guard !rows.isEmpty else { continue }
            add(String(localized: group.printTitle).uppercased(), .systemFont(ofSize: 9, weight: .semibold), color: .darkGray, after: 6)
            for (id, question) in rows {
                let e = mode == .blank ? KeyEntry(id: id) : (map.entry(id) ?? KeyEntry(id: id))
                add((e.have ? "☑ " : "☐ ") + question, .systemFont(ofSize: 11, weight: .medium), after: 1)
                var details = [e.location.isEmpty ? "______________________________" : e.location]
                if e.inVault { details.append(String(localized: "In a protected vault file on a disk")) }
                if e.split { details.append(String(localized: "Split into parts between several people")) }
                add("    " + details.joined(separator: " · "), .systemFont(ofSize: 11), color: .darkGray, after: 8)
            }
        }
        return out
    }

    /// Сколько строк попадёт в «Роздрукувати заповнені»: заполненные и не скрытые.
    static func filledCount(_ map: KeysMap) -> Int {
        let ids = KeysTemplate.items.map(\.id) + map.entries.filter { $0.question != nil }.map(\.id)
        return ids.filter { !map.hidden.contains($0) && map.entry($0)?.have == true }.count
    }

    /// Операция печати: только диалог системы, задание — в очередь принтера (или PDF туда, куда укажет человек).
    @MainActor static func operation(_ map: KeysMap, date: Date, mode: KeysPrintMode = .filled) -> NSPrintOperation {
        let info = NSPrintInfo()
        info.jobDisposition = .spool
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false   // короткая памятка начинается сверху листа, а не посередине
        info.topMargin = 48; info.bottomMargin = 48; info.leftMargin = 54; info.rightMargin = 54
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(text(map, date: date, mode: mode))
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
    @State private var printing: KeysPrintMode?
    @State private var whoCanOpen = false

    var body: some View {
        Page(title: "Keys", subtitle: "Where the things you can't lose are kept") {
            PageSection("What is this") {
                Note("A note for your family: where your documents, cards and important records are — without the passwords and codes themselves.")
            }
            // Ошибка записи строки показывается у поля; здесь — чтение и флажки.
            if let failure = keys.failure, expanded == nil {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.textPrimary)
            }
            if let map = keys.map { content(map) } else { locked }
        }
        .navigationTitle("Keys")
        .onDisappear { keys.lock() }
        .onChange(of: expanded) { _, id in keys.beginEditing(id) }
        .onChange(of: keys.map == nil) { _, closed in
            guard closed else { return }
            // Закрыли — ни черновиков, ни открытых диалогов, ни поля в редактировании.
            expanded = nil; adding = nil; deleting = nil; printing = nil; newQuestion = ""; showHidden = false
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(deleting.map(KeysTemplate.ids.contains) == true ? String(localized: "Clear Answer") : String(localized: "Delete Entry"),
                   role: .destructive) {
                if let id = deleting, keys.edit({ $0.delete(id) }), expanded == id { expanded = nil }
                deleting = nil
            }
        } message: {
            Text("Copies you've already printed stay as they are. To keep the entry but not see it, use Hide.")
        }
        .alert(printing == .blank ? "Print a blank form?" : "Print the filled entries?",
               isPresented: Binding(get: { printing != nil }, set: { if !$0 { printing = nil } })) {
            Button("Print…") {
                let mode = printing ?? .filled
                Task { await keys.print(mode) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Print on your home printer — someone else's or an office printer may keep a copy. Put the sheet with your important documents.\n\nIf you save a PDF, don't put it in iCloud Drive.")
        }
        // Окно, а не alert: alert закрывается от любой кнопки и при повторном открытии не показывал оставленный текст.
        // Не добавилось (длина, сбой записи) — окно остаётся открытым, вопрос перед глазами, молча не обрезаем.
        .sheet(isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            KeysNewEntrySheet(question: $newQuestion) {
                guard let group = adding, let id = keys.addOwn(question: newQuestion, group: group) else { return false }
                expanded = id; newQuestion = ""; adding = nil
                return true
            } onCancel: { adding = nil; newQuestion = "" }
        }
    }

    /// Шаблонная строка — «Очистити відповідь?», своя — «Видалити запис?».
    private var deleteTitle: Text {
        deleting.map(KeysTemplate.ids.contains) == true ? Text("Clear the answer?") : Text("Delete this entry?")
    }

    private var locked: some View {
        VStack(alignment: .leading, spacing: 12) {
            if keys.closedBySwitch {
                Label("The note was closed because you switched to another app", systemImage: "lock")
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            }
            Button {
                // Снимок окна для восстановления после перезапуска не должен содержать пам'ятку.
                NSApp.windows.forEach { $0.disableSnapshotRestoration() }
                keys.window = NSApp.keyWindow   // окно, где открыли, — владелец пам'ятки
                Task { await keys.unlock() }
            } label: {
                Label(keys.closedBySwitch ? "Open Again" : "Open the Note", systemImage: "touchid")
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(keys.unlocking)
            Note("Fingerprint (Touch ID) or this computer's password")
            Button { whoCanOpen.toggle() } label: {
                Label("Who can open it?", systemImage: whoCanOpen ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.accent)
            .accessibilityValue(whoCanOpen ? Text("expanded") : Text("collapsed"))
            if whoCanOpen {
                VStack(alignment: .leading, spacing: 6) {
                    Note("The note stays only on this Mac: the app doesn't sync it, and it won't move to a new Mac — paper is for that.")
                    Note("It closes when you leave this section, switch to another app or lock the Mac. Anyone who knows this Mac account's password can open it.")
                }
                .padding(.leading, 20)
            }
        }
    }

    @ViewBuilder private func content(_ map: KeysMap) -> some View {
        let filled = KeysPrint.filledCount(map)
        HStack {
            Button { keys.lock() } label: { Label("Close the Note", systemImage: "lock") }
            Spacer()
            if !map.hidden.isEmpty || showHidden {
                Button(showHidden ? String(localized: "Done") : String(localized: "Show Hidden (\(map.hidden.count))")) { showHidden.toggle() }
            }
        }
        printButtons(filled)
        Note("Fill in only what you have. You can skip the rest.")
        ForEach(KeysGroup.allCases, id: \.self) { group in
            PageSection(verbatimLabel: Text(group.title)) {
                ForEach(rows(group, map), id: \.id) { r in row(r.id, r.question, map) }
                Button { adding = group } label: { Label("Add Entry…", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent).padding(.top, 2)
                    .disabled(!map.canAddOwn)
            }
        }
        printButtons(filled)
    }

    /// Печать: по умолчанию заполненные; отдельно — пустой бланк. Сверху и внизу списка.
    private func printButtons(_ filled: Int) -> some View {
        HStack(spacing: 12) {
            Button { printing = .filled } label: { Label("Print Filled (\(filled))", systemImage: "printer") }
                .disabled(filled == 0)
            Button("Blank Form") { printing = .blank }
        }
    }

    private func rows(_ group: KeysGroup, _ map: KeysMap) -> [(id: String, question: String)] {
        let template = KeysTemplate.items.filter { $0.group == group }.map { (id: $0.id, question: $0.question) }
        let own = map.entries.filter { $0.group == group && $0.question != nil }.map { (id: $0.id, question: $0.question ?? "") }
        return (template + own).filter { showHidden || !map.hidden.contains($0.id) }
    }

    private func row(_ id: String, _ question: String, _ map: KeysMap) -> some View {
        KeysRow(question: question, entry: map.entry(id) ?? KeyEntry(id: id), hidden: map.hidden.contains(id),
                own: !KeysTemplate.ids.contains(id), open: expanded == id, saved: keys.saved.id == id, failure: keys.failure,
                draft: Binding(get: { keys.draft?.id == id ? keys.draft?.text ?? "" : "" }, set: { keys.setDraft($0) }),
                inVault: field(id, \.inVault, false), split: field(id, \.split, false),
                vaultChecked: check(id, .vault), drillChecked: check(id, .drill),
                onToggle: { expanded = expanded == id ? nil : id },
                onSave: {
                    let result = keys.saveDraft()
                    if result == .saved { expanded = nil }
                    return result
                },
                onHide: {
                    let hidden = map.hidden.contains(id)
                    if keys.edit({ $0.setHidden(id, !hidden) }), !hidden && !showHidden && expanded == id { expanded = nil }
                },
                onDelete: { deleting = id })
            .id(id)
    }

    /// Флажок строки: значение читается из открытой пам'ятки; закрыта — пустое (`empty`), старое не захватывается.
    private func field<T>(_ id: String, _ path: WritableKeyPath<KeyEntry, T>, _ empty: T) -> Binding<T> {
        Binding(get: { keys.map?.entry(id)?[keyPath: path] ?? empty },
                set: { value in keys.edit { $0.update(id) { $0[keyPath: path] = value } } })
    }

    private func check(_ id: String, _ kind: KeysMap.Check) -> Binding<Bool> {
        Binding(get: { keys.map?.entry(id).map { kind == .vault ? $0.vaultChecked : $0.drillChecked } ?? false },
                set: { on in keys.edit { $0.confirm(id, kind, on) } })
    }
}

/// Строка пам'ятки (Pack 2.4): вопрос, под ним ответ целиком или «Вписати місце»; вся строка — кнопка. Раскрытая —
/// предупреждение, поле с черновиком, «Зберегти» (запись только по нажатию или Enter); «Для досвідчених» — флажки и
/// проверки; меню «⋯» — «Змінити», «Сховати», «Очистити відповідь…» / «Видалити запис…».
struct KeysRow: View {
    let question: String
    let entry: KeyEntry
    let hidden: Bool
    let own: Bool
    let open: Bool
    /// Показать «Збережено» — флаг из `SavedIndicator` модели; таймера в строке нет.
    let saved: Bool
    /// Ошибка записи модели (флажки, «Сховати», удаление): в раскрытой строке показывается у поля.
    let failure: String?
    /// Черновик «де» живёт в модели сеанса, строка только показывает его.
    @Binding var draft: String
    @Binding var inVault: Bool
    @Binding var split: Bool
    @Binding var vaultChecked: Bool
    @Binding var drillChecked: Bool
    let onToggle: () -> Void
    /// Записать черновик; не `.saved` — строка остаётся открытой, черновик цел.
    let onSave: () -> KeysModel.SaveResult
    let onHide: () -> Void
    let onDelete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var rowFocused: Bool
    @State private var problem: KeysModel.SaveResult?
    /// «Для досвідчених» раскрыто, если хоть один флажок уже включён.
    @State private var more: Bool

    init(question: String, entry: KeyEntry, hidden: Bool, own: Bool, open: Bool, saved: Bool = false, failure: String? = nil,
         draft: Binding<String>,
         inVault: Binding<Bool>, split: Binding<Bool>, vaultChecked: Binding<Bool>, drillChecked: Binding<Bool>,
         onToggle: @escaping () -> Void, onSave: @escaping () -> KeysModel.SaveResult, onHide: @escaping () -> Void,
         onDelete: @escaping () -> Void) {
        self.question = question; self.entry = entry; self.hidden = hidden; self.own = own; self.open = open
        self.saved = saved; self.failure = failure
        _draft = draft; _inVault = inVault; _split = split; _vaultChecked = vaultChecked; _drillChecked = drillChecked
        self.onToggle = onToggle; self.onSave = onSave; self.onHide = onHide; self.onDelete = onDelete
        _more = State(initialValue: entry.inVault || entry.split)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button(action: toggle) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: entry.have ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(entry.have ? Theme.accent : Theme.textTertiary).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: question).foregroundStyle(hidden ? Theme.textTertiary : Theme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !open {
                                if entry.have {
                                    Text(verbatim: entry.location).foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Label("Write down where", systemImage: "pencil").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityFocused($rowFocused)
                .accessibilityValue(Text(open ? "expanded" : "collapsed") + Text(verbatim: ", ")
                                    + (entry.have ? Text(verbatim: entry.location) : Text("not specified")))
                Menu {
                    Button("Change", action: { if !open { toggle() } })
                    Button(hidden ? String(localized: "Unhide") : String(localized: "Hide"), action: onHide)
                    Button(own ? String(localized: "Delete Entry…") : String(localized: "Clear Answer…"), role: .destructive, action: onDelete)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(Text("Actions: \(question)"))
            }
            if open { editor }
            if saved {
                Label("Saved", systemImage: "checkmark").font(Theme.Font.body).foregroundStyle(Theme.accent)
                    .padding(.leading, 26)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: saved)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Write only where it is. Don't enter passwords or codes here.")
                .font(Theme.Font.headline).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField(text: $draft, prompt: Text("For example: in the blue folder in the wardrobe")) { Text(verbatim: question) }
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(save)
                    .onChange(of: draft) { problem = nil }
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
            }
            if let problem {
                Label(problem == .tooLong ? String(localized: "Too long: up to \(KeysMap.maxLength) characters")
                                          : String(localized: "Couldn't save. Try again."),
                      systemImage: "exclamationmark.triangle")
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            }
            // Ошибка записи флажка видна и рядом с «слишком длинно»; при `.failed` не дублируем.
            if let failure, problem != .failed {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(Theme.Font.body).foregroundStyle(Theme.textPrimary)
            }
            Button { more.toggle() } label: {
                Label("For experienced users (optional)", systemImage: more ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.textSecondary)
            .accessibilityValue(more ? Text("expanded") : Text("collapsed"))
            if more {
                VStack(alignment: .leading, spacing: 8) {
                    Note("If you don't know what this is, just skip it.")
                    Toggle("In a protected vault file on a disk", isOn: $inVault).toggleStyle(.checkbox)
                    Toggle("Split into parts between several people", isOn: $split).toggleStyle(.checkbox)
                    if entry.inVault {
                        Toggle("Checked: the vault file opens without the internet", isOn: $vaultChecked).toggleStyle(.checkbox)
                        guide("How to make a vault file", Links.paranoidVault)
                    }
                    if entry.split {
                        Toggle("Checked on a training example (without the real parts)", isOn: $drillChecked).toggleStyle(.checkbox)
                        guide("Recovery drill", Links.paranoidDrill)
                    }
                    if entry.inVault || entry.split {
                        Note("A check is reset when you change where it's kept or the checkboxes above.")
                    }
                }
                .padding(.leading, 20)
            }
        }
        .padding(.leading, 26).padding(.bottom, 6)
        .onAppear { focused = true }
    }

    /// Ссылка на GUIDE Paranoid Tools: выглядит как ссылка, с пометкой про язык и браузер.
    private func guide(_ title: LocalizedStringKey, _ url: URL) -> some View {
        HStack(spacing: 4) {
            Link(destination: url) { Text(title).underline() }.foregroundStyle(Theme.accent)
            Text("(in English, opens in the browser)").foregroundStyle(Theme.textSecondary)
        }
        .font(Theme.Font.body)
    }

    private func toggle() {
        if !open { problem = nil }
        onToggle()
    }

    /// Enter или «Зберегти»: «Збережено» (3 с, `SavedIndicator`) — только после успешной записи; ошибка — строка открыта, черновик цел,
    /// сообщение у поля. Фокус VoiceOver — обратно на строку.
    private func save() {
        let result = onSave()
        guard result == .saved else { problem = result; return }
        problem = nil
        focused = false
        rowFocused = true
        AccessibilityNotification.Announcement(String(localized: "Saved")).post()
    }
}

/// «Новий запис»: свой вопрос. Слишком длинный не уходит в «Додати» — причина тут же, текст остаётся в поле.
private struct KeysNewEntrySheet: View {
    @Binding var question: String
    /// false — не записалось: окно остаётся, причина — здесь же.
    let onAdd: () -> Bool
    let onCancel: () -> Void
    /// Отказ только своей попытки «Додати»: чужая прежняя ошибка памятки в новом окне не показывается.
    @State private var failed = false

    private var trimmed: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { trimmed.count > KeysMap.maxLength }

    var body: some View {
        Form {
            Section("New entry") {
                TextField("Where is …?", text: $question, prompt: Text("Where is …?"), axis: .vertical)
                    .lineLimit(1...6)   // длинная вставка прокручивается в поле, причина отказа остаётся на экране
                    .labelsHidden().onSubmit(add)
                Text("Ask “where?”, not what the secret is: for example, “Where is the spare key to the cottage?”")
                    .foregroundStyle(.secondary)
                if tooLong {
                    Label(tooLongText, systemImage: "exclamationmark.triangle")
                } else if failed {
                    Label(failedText, systemImage: "exclamationmark.triangle")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onChange(of: question) { failed = false }
        // Причина появляется молча — VoiceOver её называет сам.
        .onChange(of: tooLong) { _, long in if long { announce(tooLongText) } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add", action: add).disabled(trimmed.isEmpty || tooLong)
            }
        }
    }

    private var tooLongText: String { String(localized: "Too long: up to \(KeysMap.maxLength) characters") }
    private var failedText: String { String(localized: "Couldn't save on this computer. Try again.") }

    private func add() {
        guard !trimmed.isEmpty, !tooLong else { return }
        failed = !onAdd()
        if failed { announce(failedText) }
    }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}
