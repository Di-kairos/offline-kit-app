// «Списки» = «Цифровой ковчег» (SPEC §3, D-006, D-007, D-008): только названия и авторы, галочка «уже есть».
// Источников скачивания нет. Данные — catalog/lists/*.json в бандле; свои позиции, PDF (D-008), обмен файлом (D-010).
import SwiftUI
import UniformTypeIdentifiers
import KitCore

struct MediaItem: Codable, Identifiable, Equatable {
    var id: String
    var title: Localized
    var creator: Localized?
    var year: Int?
}

enum MediaList: String, CaseIterable, Identifiable {
    case music, classical, films, books
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .music: "World Music"
        case .classical: "Classical"
        case .films: "Films"
        case .books: "Books"
        }
    }

    /// Чем открыть — только приложения Apple, без источников.
    var hint: LocalizedStringKey {
        switch self {
        case .music, .classical: "Play with the Music app. Keep the files on your Mac, not only in a streaming library."
        case .films: "Watch with the TV app. Keep the files on your Mac, not only in a streaming library."
        case .books: "Read with the Books app. Public-domain classics are also in the Project Gutenberg archive in your plan."
        }
    }

    /// Одна строка о разделе — для PDF.
    var blurb: LocalizedStringKey {
        switch self {
        case .music: "Traditions, songs and recordings from every continent."
        case .classical: "Written music from medieval chant to living composers."
        case .films: "Cinema from the Lumière brothers to our time."
        case .books: "Stories, myths and ideas from Gilgamesh to today."
        }
    }

    /// Порядок строк — как в файле: его утверждает Di-kairos (tools/lists_pick.json).
    func load(bundle: Bundle = .main) -> [MediaItem] {
        guard let url = bundle.url(forResource: rawValue, withExtension: "json", subdirectory: "lists"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }
}

/// Свои позиции (D-008): id `own:<UUID>`, одно название на все языки.
enum OwnItems {
    static func decode(_ data: Data) -> [String: [MediaItem]] {
        (try? JSONDecoder().decode([String: [MediaItem]].self, from: data)) ?? [:]
    }

    static func encode(_ items: [String: [MediaItem]]) -> Data {
        (try? JSONEncoder().encode(items)) ?? Data()
    }

    static func make(id: String = "own:" + UUID().uuidString, title: String, creator: String, year: Int?) -> MediaItem {
        let t = title.trimmingCharacters(in: .whitespaces), c = creator.trimmingCharacters(in: .whitespaces)
        return MediaItem(id: id, title: Localized(en: t, ru: t, uk: t),
                         creator: c.isEmpty ? nil : Localized(en: c, ru: c, uk: c), year: year)
    }

    /// Свои — в общий порядок по году (после ровесников); без года — в конец.
    static func merged(_ base: [MediaItem], _ own: [MediaItem]) -> [MediaItem] {
        var out = base
        for o in own {
            guard let y = o.year else { out.append(o); continue }
            let i = out.lastIndex { ($0.year ?? ($0.id.hasPrefix("own:") ? .max : .min)) <= y }.map { $0 + 1 } ?? 0
            out.insert(o, at: i)
        }
        return out
    }
}

/// Коллекция файлом (D-010): свои позиции и галочки «уже есть» — чтобы передать на другой Mac или другому человеку.
struct ArkCollection: Codable, Equatable {
    static let format = "digital-ark-collection"
    var format = ArkCollection.format
    var version = 1
    var own: [String: [MediaItem]]
    var have: [String]

    /// Пределы недоверенного файла: размер, число своих позиций, длина полей.
    /// Редактор не даёт превысить maxFieldLength и maxOwnItems, поэтому свой экспорт всегда меньше maxFileBytes.
    static let maxFileBytes = 8 << 20, maxOwnItems = 2000, maxFieldLength = 300

    static func decode(_ data: Data) -> ArkCollection? {
        guard data.count <= maxFileBytes, let c = try? JSONDecoder().decode(ArkCollection.self, from: data),
              c.format == format, c.version == 1 else { return nil }
        return c
    }

    /// Своя позиция годится: id `own:<UUID>`, непустое название, поля не длиннее предела.
    private static func isValid(_ i: MediaItem) -> Bool {
        guard i.id.hasPrefix("own:"), UUID(uuidString: String(i.id.dropFirst(4))) != nil, !i.title.en.isEmpty else { return false }
        let fields = [i.title.en, i.title.ru, i.title.uk, i.creator?.en ?? "", i.creator?.ru ?? "", i.creator?.uk ?? ""]
        return fields.allSatisfy { $0.count <= maxFieldLength }
    }

    func encoded() -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? e.encode(self)) ?? Data()
    }

    /// Импорт добавляет, ничего не стирает: позиция с тем же id в том же списке заменяется, новые — в конец.
    /// Пропускаются: неизвестные списки, негодные позиции, id из другого списка, всё сверх предела. Галочки — только
    /// на известные позиции (`known` — id встроенных списков). Возвращает сколько позиций и галочек прибавилось.
    func merged(into own: [String: [MediaItem]], have: Set<String>, known: Set<String>)
        -> (own: [String: [MediaItem]], have: Set<String>, added: Int, checked: Int, skipped: Int) {
        var out = own, added = 0, skipped = 0
        var where_ = [String: String]()   // own id → список
        for (list, items) in own { for i in items { where_[i.id] = list } }
        var total = where_.count
        for list in MediaList.allCases {
            var mine = out[list.rawValue] ?? []
            var index = Dictionary(mine.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            for item in self.own[list.rawValue] ?? [] {
                guard Self.isValid(item) else { skipped += 1; continue }
                if let other = where_[item.id], other != list.rawValue { skipped += 1; continue }
                if let i = index[item.id] { mine[i] = item; continue }
                guard total < Self.maxOwnItems else { skipped += 1; continue }
                index[item.id] = mine.count; mine.append(item); where_[item.id] = list.rawValue
                added += 1; total += 1
            }
            out[list.rawValue] = mine
        }
        let valid = known.union(where_.keys)
        let newHave = have.union(self.have.lazy.filter { valid.contains($0) })
        return (out, newHave, added, newHave.count - have.count, skipped)
    }
}

/// Таблица ковчега (D-010) для Google Sheets, Numbers, Excel: без аккаунтов и соединений — файл CSV (RFC 4180).
enum ArkCSV {
    static func render(_ sections: [(MediaList, [MediaItem])], have: Set<String>) -> Data {
        // Каждое поле в кавычках (RFC 4180) — разделители внутри не рвут запись; текст, который редактор принял бы
        // за формулу (= + - @, табуляция, CR), начинаем с апострофа (рекомендация OWASP для CSV).
        func cell(_ v: String) -> String {
            let safe = v.first.map { "=+-@\t\r".contains($0) } == true ? "'" + v : v
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func number(_ n: Int?) -> String { n.map(String.init) ?? "\"\"" }   // год — проверенное число, без защиты
        var lines = [["List", "Title", "Creator", "Year", "Have", "Added by me"].map(cell).joined(separator: ",")]
        for (list, items) in sections {
            for i in items {
                lines.append([cell(list.rawValue), cell(i.title.current), cell(i.creator?.current ?? ""), number(i.year),
                              cell(have.contains(i.id) ? "yes" : ""), cell(i.id.hasPrefix("own:") ? "yes" : "")]
                    .joined(separator: ","))
            }
        }
        // BOM — чтобы Excel узнал UTF-8 (кириллица); Sheets и Numbers его пропускают.
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}

struct ListsView: View {
    @Environment(AppModel.self) private var model
    @State private var list: MediaList = .music
    /// Отмеченные «уже есть», id через перевод строки.
    @AppStorage("lists.have") private var haveRaw = ""
    @AppStorage("lists.own") private var ownData = Data()
    /// Редактируемая своя позиция; новая — с пустым названием.
    @State private var editing: MediaItem?
    @State private var exporting = false
    @State private var file = ExportFile(data: Data(), type: .pdf)
    @State private var importing = false
    @State private var note: String?
    /// Своя позиция, ждущая подтверждения удаления (её нет больше нигде, кроме этого Mac).
    @State private var deleting: MediaItem?

    var body: some View {
        let own = OwnItems.decode(ownData)
        let items = OwnItems.merged(list.load(), own[list.rawValue] ?? [])
        let have = Set(haveRaw.split(separator: "\n").map(String.init))
        Form {
            Section {
                Picker("List", selection: $list) {
                    ForEach(MediaList.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } footer: {
                Text(list.hint).foregroundStyle(.secondary)
            }
            Section {
                ForEach(items) { item in
                    Toggle(isOn: Binding(get: { have.contains(item.id) }, set: { mark(item.id, $0, have) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            if item.id.hasPrefix("own:") {
                                Label(item.title.current, systemImage: "person.crop.circle").labelStyle(OwnLabel())
                                    .help("Added by you")
                                    .accessibilityHint("Added by you")
                            } else {
                                Text(item.title.current)
                            }
                            if let line = subtitle(item) {
                                Text(line).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .contextMenu {
                        if item.id.hasPrefix("own:") {
                            Button("Edit…") { editing = item }
                            Button("Delete…", role: .destructive) { deleting = item }
                        }
                    }
                }
            } header: {
                Text("Have \(items.filter { have.contains($0.id) }.count) of \(items.count)")
            } footer: {
                Button("Add Your Own…") { editing = OwnItems.make(id: "", title: "", creator: "", year: nil) }
                    .disabled(own.values.reduce(0) { $0 + $1.count } >= ArkCollection.maxOwnItems)
            }
            Section {
                HStack {
                    Text("All four lists on paper or as a table.")
                    Spacer()
                    Button("Save as Table…") {
                        file = ExportFile(data: ArkCSV.render(sections(own), have: have), type: .commaSeparatedText)
                        exporting = true
                    }
                    .help("A CSV file for Google Sheets, Numbers or Excel")
                    Button("Save Ark as PDF…") { exportPDF(own: own, have: have) }
                }
            }
            Section {
                HStack {
                    Text("Your titles and checkmarks as a file: move them to another Mac or share them.")
                    Spacer()
                    Button("Import Collection…") { importing = true }
                    Button("Export Collection…") {
                        file = ExportFile(data: ArkCollection(own: own, have: have.sorted()).encoded(), type: .json)
                        exporting = true
                    }
                }
                if let note { Text(note).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Lists")
        .sheet(item: $editing) { item in
            OwnItemSheet(item: item) { save($0, replacing: item.id) }
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: file.type,
                      defaultFilename: file.type == .json ? String(localized: "Digital Ark collection")
                                                          : String(localized: "Digital Ark")) { result in
            if case .failure = result { show(String(localized: "Couldn't save the file. Try another folder.")) }
        }
        .confirmationDialog(String(localized: "Delete “\(deleting?.title.current ?? "")”?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let d = deleting { save(nil, replacing: d.id) }
                deleting = nil
            }
        } message: {
            Text("This title is stored only on this Mac.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { importCollection($0) }
    }

    /// Добавить (`replacing` пустой), заменить или удалить (`new == nil`) свою позицию текущего списка.
    private func save(_ new: MediaItem?, replacing id: String) {
        var all = OwnItems.decode(ownData)
        var mine = all[list.rawValue] ?? []
        if let i = mine.firstIndex(where: { $0.id == id }) {
            if let new { mine[i] = new } else { mine.remove(at: i) }
        } else if let new {
            mine.append(new)
        }
        all[list.rawValue] = mine
        ownData = OwnItems.encode(all)
    }

    private func sections(_ own: [String: [MediaItem]]) -> [(MediaList, [MediaItem])] {
        MediaList.allCases.map { ($0, OwnItems.merged($0.load(), own[$0.rawValue] ?? [])) }
    }

    private func exportPDF(own: [String: [MediaItem]], have: Set<String>) {
        file = ExportFile(data: ArkPDF.render(sections(own), have: have, date: .now), type: .pdf)
        exporting = true
    }

    private func importCollection(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Читаем не больше предела + 1 байт из одного дескриптора: файл мог вырасти после проверки размера.
        let data = (try? FileHandle(forReadingFrom: url)).flatMap { h in defer { try? h.close() }; return try? h.read(upToCount: ArkCollection.maxFileBytes + 1) }
        guard let data, let c = ArkCollection.decode(data) else {
            show(String(localized: "This file isn't a Digital Ark collection. Choose a file saved with Export Collection…"))
            return
        }
        let have = Set(haveRaw.split(separator: "\n").map(String.init))
        let known = Set(MediaList.allCases.flatMap { $0.load().map(\.id) })
        let r = c.merged(into: OwnItems.decode(ownData), have: have, known: known)
        ownData = OwnItems.encode(r.own)
        haveRaw = r.have.sorted().joined(separator: "\n")
        show(r.skipped == 0 ? String(localized: "Added \(r.added) titles and \(r.checked) checkmarks.")
                            : String(localized: "Added \(r.added) titles and \(r.checked) checkmarks. Skipped \(r.skipped) that couldn't be read or didn't fit."))
    }

    /// Итог импорта/сохранения — строкой под кнопками и голосом VoiceOver.
    private func show(_ text: String) {
        note = text
        AccessibilityNotification.Announcement(text).post()
    }

    private func subtitle(_ item: MediaItem) -> String? {
        let parts = [item.creator?.current, item.year.map(String.init)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func mark(_ id: String, _ on: Bool, _ have: Set<String>) {
        var next = have
        if on { next.insert(id) } else { next.remove(id) }
        haveRaw = next.sorted().joined(separator: "\n")
    }
}

/// Своя позиция: значок «моё» перед названием.
private struct OwnLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.foregroundStyle(.secondary); configuration.title }
    }
}

/// Добавить или изменить свою позицию: название обязательно, автор и год — нет.
struct OwnItemSheet: View {
    let item: MediaItem
    let onSave: (MediaItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var creator = ""
    @State private var year = ""

    var body: some View {
        Form {
            TextField("Title", text: $title)
            TextField("Author or performer", text: $creator)
            TextField("Year", text: $year)
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(item.id.isEmpty ? "Add" : "Save") {
                    onSave(OwnItems.make(id: item.id.isEmpty ? "own:" + UUID().uuidString : item.id,
                                         title: title, creator: creator, year: Int(year.trimmingCharacters(in: .whitespaces))))
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                          || [title, creator].contains { $0.count > ArkCollection.maxFieldLength })
            }
        }
        .onAppear {
            title = item.title.current; creator = item.creator?.current ?? ""; year = item.year.map(String.init) ?? ""
        }
    }
}

/// Обёртка для `fileExporter`: PDF, таблица CSV или JSON коллекции — один экспортёр на экран.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf, .json, .commaSeparatedText]
    var data: Data
    var type: UTType
    init(data: Data, type: UTType) { self.data = data; self.type = type }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data(); type = configuration.contentType
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
