// «Списки» = «Цифровой ковчег» (SPEC §3, D-006, D-007, D-008): только названия и авторы, галочка «уже есть».
// Источников скачивания нет. Данные — catalog/lists/*.json в бандле; свои позиции и PDF — в полной версии (D-008).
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

struct ListsView: View {
    @Environment(AppModel.self) private var model
    @State private var list: MediaList = .music
    /// Отмеченные «уже есть», id через перевод строки.
    @AppStorage("lists.have") private var haveRaw = ""
    @AppStorage("lists.own") private var ownData = Data()
    /// Редактируемая своя позиция; новая — с пустым названием.
    @State private var editing: MediaItem?
    @State private var exporting = false
    @State private var pdf = PDFFile(data: Data())

    /// Без покупки видна только начальная часть каждого списка (SPEC §8).
    static let previewCount = 5

    var body: some View {
        let own = OwnItems.decode(ownData)
        let items = OwnItems.merged(list.load(), own[list.rawValue] ?? [])
        let have = Set(haveRaw.split(separator: "\n").map(String.init))
        let unlocked = model.purchases.isUnlocked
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
                ForEach(unlocked ? items : Array(items.prefix(Self.previewCount))) { item in
                    Toggle(isOn: Binding(get: { have.contains(item.id) }, set: { mark(item.id, $0, have) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            if item.id.hasPrefix("own:") {
                                Label(item.title.current, systemImage: "person.crop.circle").labelStyle(OwnLabel())
                            } else {
                                Text(item.title.current)
                            }
                            if let line = subtitle(item) {
                                Text(line).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!unlocked)
                    .contextMenu {
                        if unlocked && item.id.hasPrefix("own:") {
                            Button("Edit…") { editing = item }
                            Button("Delete", role: .destructive) { save(nil, replacing: item.id) }
                        }
                    }
                }
            } header: {
                Text("Have \(items.filter { have.contains($0.id) }.count) of \(items.count)")
            } footer: {
                if unlocked {
                    Button("Add Your Own…") { editing = OwnItems.make(id: "", title: "", creator: "", year: nil) }
                }
            }
            if unlocked {
                Section {
                    HStack {
                        Text("All four lists on paper: works without a computer or electricity.")
                        Spacer()
                        Button("Save Ark as PDF…") { exportPDF(own: own, have: have) }
                    }
                }
            } else {
                UnlockSection()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Lists")
        .sheet(item: $editing) { item in
            OwnItemSheet(item: item) { save($0, replacing: item.id) }
        }
        .fileExporter(isPresented: $exporting, document: pdf, contentType: .pdf,
                      defaultFilename: String(localized: "Digital Ark")) { _ in }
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

    private func exportPDF(own: [String: [MediaItem]], have: Set<String>) {
        let sections = MediaList.allCases.map { ($0, OwnItems.merged($0.load(), own[$0.rawValue] ?? [])) }
        pdf = PDFFile(data: ArkPDF.render(sections, have: have, date: .now))
        exporting = true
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
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            title = item.title.current; creator = item.creator?.current ?? ""; year = item.year.map(String.init) ?? ""
        }
    }
}

/// Обёртка для `fileExporter`.
struct PDFFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
