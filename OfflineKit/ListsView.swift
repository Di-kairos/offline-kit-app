// «Списки» = «Цифровой ковчег» (SPEC §3, D-006, D-007, D-008): только названия и авторы, галочка «уже есть».
// Источников скачивания нет. Данные — catalog/lists/*.json в бандле; свои позиции, PDF (D-008), обмен файлом (D-010).
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import KitCore

struct MediaItem: Codable, Identifiable, Equatable {
    var id: String
    var title: Localized
    var creator: Localized?
    var year: Int?
    /// Свой файл (D-011): путь относительно `Digital Ark/` в папке набора; nil — только название.
    var file: String? = nil
    /// Жанр встроенной позиции (D-018): id из `lists/genres.json`; у своих — nil.
    var genre: String? = nil
    /// Варианты «артист / альбом» для импорта из Rubis (ark-hub D-006); только у встроенных.
    var aliases: [ArkAlbumImport.Alias]? = nil
}

/// Жанр встроенного раздела (D-018, D-019): id и название — `catalog/lists/genres.json`, порядок — как в файле.
struct ArkGenre: Decodable, Identifiable, Equatable {
    var id: String
    var title: Localized
}

/// Группа строк раздела: жанр или «добавлено вами» (`genre == nil`).
struct GenreGroup: Identifiable {
    var genre: ArkGenre?
    var items: [MediaItem]
    var id: String { genre?.id ?? "own" }

    /// Позиции по жанрам в порядке жанров, внутри — в порядке раздела; пустые жанры пропускаются.
    /// Свои (`own:`, даже с полем genre из чужого файла) и встроенные без известного жанра — последней группой.
    static func grouped(_ items: [MediaItem], genres: [ArkGenre]) -> [GenreGroup] {
        var byGenre: [String: [MediaItem]] = [:], rest: [MediaItem] = []
        let known = Set(genres.map(\.id))
        for i in items {
            if let g = i.genre, known.contains(g), !i.id.hasPrefix("own:") { byGenre[g, default: []].append(i) } else { rest.append(i) }
        }
        let groups = genres.map { GenreGroup(genre: $0, items: byGenre[$0.id] ?? []) } + [GenreGroup(genre: nil, items: rest)]
        return groups.filter { !$0.items.isEmpty }
    }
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
        case .books: "Read with the Books app."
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
    func load() -> [MediaItem] { Self.items[self] ?? [] }

    func genres() -> [ArkGenre] { Self.genreTable[rawValue]?.genres ?? [] }

    // Бандл неизменен: читаем один раз, а не на каждый body (до 1600 строк в разделе, D-019).
    private static let items: [MediaList: [MediaItem]] = Dictionary(uniqueKeysWithValues: allCases.map { l in
        (l, bundled(l.rawValue).flatMap { try? JSONDecoder().decode([MediaItem].self, from: $0) } ?? [])
    })
    private struct GenreSection: Decodable { var genres: [ArkGenre] }
    private static let genreTable: [String: GenreSection] =
        bundled("genres").flatMap { try? JSONDecoder().decode([String: GenreSection].self, from: $0) } ?? [:]
    private static func bundled(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "lists").flatMap { try? Data(contentsOf: $0) }
    }
}

/// Своя глава (D-011): «Семейный архив», «Домашнее видео». id `chapter:<UUID>`; её позиции — в `own[id]`.
struct ArkChapter: Codable, Hashable, Identifiable {
    var id: String
    var name: String

    static func make(_ name: String) -> ArkChapter {
        ArkChapter(id: "chapter:" + UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces))
    }
    static func decode(_ data: Data) -> [ArkChapter] { (try? JSONDecoder().decode([ArkChapter].self, from: data)) ?? [] }
    static func encode(_ chapters: [ArkChapter]) -> Data { (try? JSONEncoder().encode(chapters)) ?? Data() }
}

/// Раздел ковчега: встроенный список или своя глава. Экран, PDF и таблица работают с разделами одинаково.
enum ArkSection: Hashable, Identifiable {
    case list(MediaList), chapter(ArkChapter)
    var id: String { key }

    /// Ключ в `own`: rawValue списка или id главы.
    var key: String {
        switch self { case .list(let l): l.rawValue; case .chapter(let c): c.id }
    }
    var title: Text {
        switch self { case .list(let l): Text(l.title); case .chapter(let c): Text(verbatim: c.name) }
    }
    var blurb: Text? {
        if case .list(let l) = self { Text(l.blurb) } else { nil }
    }
    /// Значок карточки раздела (SF Symbols).
    var symbol: String {
        switch self {
        case .list(.music): "music.note"
        case .list(.classical): "music.quarternote.3"
        case .list(.films): "film"
        case .list(.books): "book.closed"
        case .chapter: "archivebox"
        }
    }

    /// Папка раздела в `Digital Ark/`: у встроенных — английское имя, у глав — имя главы.
    var folderTitle: String {
        switch self {
        case .list(let l): ["music": "World Music", "classical": "Classical", "films": "Films", "books": "Books"][l.rawValue] ?? l.rawValue
        case .chapter(let c): c.name
        }
    }

    /// Столбец «List» таблицы: встроенные — rawValue (как в D-010), главы — имя.
    var csvName: String {
        switch self { case .list(let l): l.rawValue; case .chapter(let c): c.name }
    }

    /// Позиции раздела: встроенные без скрытых + свои по году.
    func items(own: [String: [MediaItem]], hidden: Set<String>) -> [MediaItem] {
        let base = if case .list(let l) = self { l.load().filter { !hidden.contains($0.id) } } else { [MediaItem]() }
        return OwnItems.merged(base, own[key] ?? [])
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

    static func make(id: String = "own:" + UUID().uuidString, title: String, creator: String, year: Int?,
                     file: String? = nil) -> MediaItem {
        let t = title.trimmingCharacters(in: .whitespaces), c = creator.trimmingCharacters(in: .whitespaces)
        return MediaItem(id: id, title: Localized(en: t, ru: t, uk: t),
                         creator: c.isEmpty ? nil : Localized(en: c, ru: c, uk: c), year: year, file: file)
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
/// v2 (D-011): ещё свои главы и скрытые встроенные позиции; v1 читается как раньше.
struct ArkCollection: Codable, Equatable {
    static let format = "digital-ark-collection"
    var format = ArkCollection.format
    var version = 2
    var own: [String: [MediaItem]]
    var have: [String]
    var chapters: [ArkChapter]? = nil
    var hidden: [String]? = nil

    /// Пределы недоверенного файла: размер, число своих позиций и глав, длина полей.
    /// Редактор не даёт превысить пределы, поэтому свой экспорт всегда меньше maxFileBytes.
    static let maxFileBytes = 8 << 20, maxOwnItems = 2000, maxFieldLength = 300, maxChapters = 100

    static func decode(_ data: Data) -> ArkCollection? {
        guard data.count <= maxFileBytes, let c = try? JSONDecoder().decode(ArkCollection.self, from: data),
              c.format == format, c.version == 1 || c.version == 2 else { return nil }
        return c
    }

    /// Глава годится: id `chapter:<UUID>`, непустое имя не длиннее предела.
    static func isValid(_ c: ArkChapter) -> Bool {
        c.id.hasPrefix("chapter:") && UUID(uuidString: String(c.id.dropFirst(8))) != nil
            && !c.name.trimmingCharacters(in: .whitespaces).isEmpty && c.name.count <= maxFieldLength
    }

    /// Своя позиция годится: id `own:<UUID>`, непустое название, поля не длиннее предела.
    private static func isValid(_ i: MediaItem) -> Bool {
        guard i.id.hasPrefix("own:"), UUID(uuidString: String(i.id.dropFirst(4))) != nil, !i.title.en.isEmpty else { return false }
        let fields = [i.title.en, i.title.ru, i.title.uk, i.creator?.en ?? "", i.creator?.ru ?? "", i.creator?.uk ?? ""]
        return fields.allSatisfy { $0.count <= maxFieldLength } && (i.file.map(ArkFiles.isSafe) ?? true)
    }

    func encoded() -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? e.encode(self)) ?? Data()
    }

    /// Импорт добавляет, ничего не стирает: глава и позиция с тем же id заменяются, новые — в конец.
    /// Пропускаются: неизвестные списки, негодные главы и позиции, id из другого списка, всё сверх предела. Галочки и
    /// скрытие — только на известные позиции (`known` — id встроенных списков). Возвращает сколько прибавилось.
    func merged(into own: [String: [MediaItem]], have: Set<String>, known: Set<String>,
                chapters: [ArkChapter] = [], hidden: Set<String> = [])
        -> (own: [String: [MediaItem]], have: Set<String>, chapters: [ArkChapter], hidden: Set<String>,
            added: Int, checked: Int, skipped: Int) {
        var out = own, added = 0, skipped = 0
        var outChapters = chapters
        for c in self.chapters ?? [] {
            guard Self.isValid(c) else { skipped += 1; continue }
            if let i = outChapters.firstIndex(where: { $0.id == c.id }) { outChapters[i] = c; continue }
            guard outChapters.count < Self.maxChapters else { skipped += 1; continue }
            outChapters.append(c); added += 1
        }
        var where_ = [String: String]()   // own id → список
        for (list, items) in own { for i in items { where_[i.id] = list } }
        var total = where_.count
        for key in MediaList.allCases.map(\.rawValue) + outChapters.map(\.id) {
            var mine = out[key] ?? []
            var index = Dictionary(mine.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            for item in self.own[key] ?? [] {
                guard Self.isValid(item) else { skipped += 1; continue }
                if let other = where_[item.id], other != key { skipped += 1; continue }
                if let i = index[item.id] { mine[i] = item; continue }
                guard total < Self.maxOwnItems else { skipped += 1; continue }
                index[item.id] = mine.count; mine.append(item); where_[item.id] = key
                added += 1; total += 1
            }
            if !mine.isEmpty || out[key] != nil { out[key] = mine }
        }
        let valid = known.union(where_.keys)
        let newHave = have.union(self.have.lazy.filter { valid.contains($0) })
        let newHidden = hidden.union((self.hidden ?? []).lazy.filter { known.contains($0) })
        return (out, newHave, outChapters, newHidden, added, newHave.count - have.count, skipped)
    }
}

/// Состояние ковчега из `lists.*` и всё, что из него выходит наружу: опись (collection.json и экспорт), CSV, PDF.
/// Одна подготовка для экрана и тестов; карта «Ключів» (D-020) сюда не входит.
struct ArkState {
    var own: [String: [MediaItem]], chapters: [ArkChapter], have: Set<String>, hidden: Set<String>

    init(defaults: UserDefaults = .standard) {
        func lines(_ key: String) -> Set<String> { Set((defaults.string(forKey: key) ?? "").split(separator: "\n").map(String.init)) }
        own = OwnItems.decode(defaults.data(forKey: "lists.own") ?? Data())
        chapters = ArkChapter.decode(defaults.data(forKey: "lists.chapters") ?? Data())
        have = lines("lists.have")
        hidden = lines("lists.hidden")
    }

    /// Опись = коллекция v2: и `Digital Ark/collection.json`, и «Экспорт коллекции».
    var manifest: Data {
        ArkCollection(own: own, have: have.sorted(), chapters: chapters, hidden: hidden.sorted()).encoded()
    }
    var sections: [(ArkSection, [MediaItem])] {
        (MediaList.allCases.map(ArkSection.list) + chapters.map(ArkSection.chapter)).map { ($0, $0.items(own: own, hidden: hidden)) }
    }
    var csv: Data { ArkCSV.render(sections, have: have) }

    /// Своя позиция в разделе `key`: новая — в конец, с тем же id — заменяется, nil — удаляется. Пишет `lists.own`.
    static func save(_ new: MediaItem?, replacing id: String, in key: String, defaults: UserDefaults = .standard) {
        var all = OwnItems.decode(defaults.data(forKey: "lists.own") ?? Data())
        var mine = all[key] ?? []
        if let i = mine.firstIndex(where: { $0.id == id }) {
            if let new { mine[i] = new } else { mine.remove(at: i) }
        } else if let new {
            mine.append(new)
        }
        all[key] = mine
        defaults.set(OwnItems.encode(all), forKey: "lists.own")
    }
    @MainActor func pdf(date: Date) -> Data { ArkPDF.render(sections, have: have, date: date) }
}

/// Таблица ковчега (D-010) для Google Sheets, Numbers, Excel: без аккаунтов и соединений — файл CSV (RFC 4180).
enum ArkCSV {
    static func render(_ sections: [(ArkSection, [MediaItem])], have: Set<String>) -> Data {
        // Каждое поле в кавычках (RFC 4180) — разделители внутри не рвут запись; текст, который редактор принял бы
        // за формулу (= + - @, табуляция, CR, LF), начинаем с апострофа (рекомендация OWASP для CSV).
        // Сверяем первый скаляр, а не Character: «\r\n» в Swift — один символ и в набор не попал бы.
        func cell(_ v: String) -> String {
            let safe = v.unicodeScalars.first.map { "=+-@\t\r\n".unicodeScalars.contains($0) } == true ? "'" + v : v
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        func number(_ n: Int?) -> String { n.map(String.init) ?? "\"\"" }   // год — проверенное число, без защиты
        var lines = [["List", "Genre", "Title", "Creator", "Year", "Have", "Added by me"].map(cell).joined(separator: ",")]
        for (section, items) in sections {
            // Порядок и жанр — как на экране (D-018); у своих позиций и глав жанра нет.
            let genres = if case .list(let l) = section { l.genres() } else { [ArkGenre]() }
            for g in GenreGroup.grouped(items, genres: genres) {
                for i in g.items {
                    lines.append([cell(section.csvName), cell(g.genre?.title.current ?? ""), cell(i.title.current),
                                  cell(i.creator?.current ?? ""), number(i.year),
                                  cell(have.contains(i.id) ? "yes" : ""), cell(i.id.hasPrefix("own:") ? "yes" : "")]
                        .joined(separator: ","))
                }
            }
        }
        // BOM — чтобы Excel узнал UTF-8 (кириллица); Sheets и Numbers его пропускают.
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}

struct ListsView: View {
    @Environment(AppModel.self) private var model
    /// Ключ открытого раздела: rawValue списка или id своей главы.
    @State private var selection = MediaList.music.rawValue
    /// Отмеченные «уже есть», id через перевод строки.
    @AppStorage("lists.have") private var haveRaw = ""
    @AppStorage("lists.own") private var ownData = Data()
    @AppStorage("lists.chapters") private var chaptersData = Data()
    /// Скрытые встроенные позиции (D-011), id через перевод строки.
    @AppStorage("lists.hidden") private var hiddenRaw = ""
    @State private var showHidden = false
    /// Редактируемая своя позиция; новая — с пустым названием.
    @State private var editing: MediaItem?
    @State private var exporting = false
    @State private var file = ExportFile(data: Data(), type: .pdf)
    @State private var importing = false
    @State private var rubisImporting = false
    @State private var rubisReading = false
    @State private var rubisPreview: RubisImport.Preview?
    @State private var note: String?
    /// Своя позиция, ждущая подтверждения удаления (её нет больше нигде, кроме этого Mac).
    @State private var deleting: MediaItem?
    /// Глава: новая (пустой id) или переименование; имя — в поле алерта.
    @State private var naming: ArkChapter?
    @State private var chapterName = ""
    @State private var deletingChapter: ArkChapter?
    @State private var copying = false
    /// Раскрытые жанры: «<раздел>/<жанр>». По умолчанию всё свёрнуто (D-018).
    @State private var expanded: Set<String> = []

    var body: some View {
        let own = OwnItems.decode(ownData)
        let chapters = ArkChapter.decode(chaptersData)
        let all = allSections(chapters)
        let section = all.first { $0.key == selection } ?? .list(.music)
        let hidden = lines(hiddenRaw)
        let have = lines(haveRaw)
        let items = section.items(own: own, hidden: showHidden ? [] : hidden)
        let visible = items.filter { !hidden.contains($0.id) }
        let haveCount = visible.filter { have.contains($0.id) }.count
        let hiddenHere = section.items(own: own, hidden: []).count - section.items(own: own, hidden: hidden).count
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    ArkEmblem(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your Collection").font(Theme.Font.display).tracking(-0.4).foregroundStyle(Theme.textPrimary)
                        Text("A hundred works in each section").font(Theme.Font.displayItalic).foregroundStyle(Theme.accent)
                    }
                }
                // Не «готовый канон», а предложение: как отбирали и что ковчег — ваш (D-007, D-008).
                Text("We suggest 100 works in each section: every era and continent, one work per author, from the oldest to today. One question guided the choice: will people still remember it in 500 years? It is not a ranking and not a final list. Mark what you have, hide what you don't need, add your own and create your own sections — your collection becomes your legacy.")
                    .font(Theme.Font.body).foregroundStyle(Theme.textSecondary).lineSpacing(3)
                    .frame(maxWidth: 640, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(all) { s in
                        let shown = s.items(own: own, hidden: hidden)
                        SectionCard(section: s, done: shown.filter { have.contains($0.id) }.count, total: shown.count,
                                    selected: s.key == section.key) { selection = s.key }
                    }
                    AddChapterCard { chapterName = ""; naming = ArkChapter(id: "", name: "") }
                        .disabled(chapters.count >= ArkCollection.maxChapters)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        section.title.font(Theme.Font.title).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if case .chapter(let c) = section {
                            Menu {
                                Button("Rename Chapter…") { chapterName = c.name; naming = c }
                                Button("Delete Chapter…", role: .destructive) { deletingChapter = c }
                            } label: {
                                Label("Chapter Actions", systemImage: "ellipsis.circle")
                            }
                            .labelStyle(.iconOnly)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                    }
                    Group {
                        switch section {
                        case .list(let l): Text(l.hint)
                        case .chapter: Text("Your own chapter. Its titles are stored only on this Mac.")
                        }
                    }
                    .font(.callout).foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 12) {
                        ProgressView(value: Double(haveCount), total: Double(max(visible.count, 1)))
                            .tint(Theme.accent)
                        Text("Have \(haveCount) of \(visible.count)").font(Theme.Font.numeric)
                            .foregroundStyle(Theme.textMuted).fixedSize()
                    }
                }
                if case .list(let l) = section, !items.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(GenreGroup.grouped(items, genres: l.genres())) { g in
                            genreGroup(g, key: section.key + "/" + g.id, have: have, hidden: hidden)
                            Rectangle().fill(Theme.strokeHairline).frame(height: 1)
                        }
                    }
                    .overlay(alignment: .top) { Rectangle().fill(Theme.strokeHairline).frame(height: 1) }
                } else {
                    rows(items, have: have, hidden: hidden)
                }
                HStack(spacing: 10) {
                    Button("Add Your Own…") { editing = OwnItems.make(id: "", title: "", creator: "", year: nil) }
                        .disabled(own.values.reduce(0) { $0 + $1.count } >= ArkCollection.maxOwnItems)
                    Button("Add Files…") { addFiles(to: section) }
                        .disabled(copying || own.values.reduce(0) { $0 + $1.count } >= ArkCollection.maxOwnItems)
                        .help("Copy files into the Digital Ark folder on the kit disk")
                    if copying { ProgressView().controlSize(.small); Text("Copying…").foregroundStyle(Theme.textSecondary) }
                    Spacer()
                    if hiddenHere > 0 || showHidden {
                        Button(showHidden ? String(localized: "Done") : String(localized: "Show Hidden (\(hiddenHere))")) {
                            showHidden.toggle()
                        }
                    }
                }
                Divider().overlay(Theme.strokeHairline)
                HStack {
                    Text("The whole collection on paper or as a table.").foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Save as Table…") {
                        file = ExportFile(data: ArkState().csv, type: .commaSeparatedText)
                        exporting = true
                    }
                    .help("A CSV file for Google Sheets, Numbers or Excel")
                    Button("Save Collection as PDF…") {
                        file = ExportFile(data: ArkState().pdf(date: .now), type: .pdf)
                        exporting = true
                    }
                }
                HStack {
                    Text("Have albums in the Rubis app? Save the list in Rubis (File → Export Albums for Ark…), then choose that file here.")
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if rubisReading { ProgressView().controlSize(.small); Text("Checking the file…").foregroundStyle(Theme.textSecondary) }
                    Button("Choose Rubis File…") { rubisImporting = true }.disabled(rubisReading)
                }
                .fileImporter(isPresented: $rubisImporting, allowedContentTypes: [.json]) { importFromRubis($0) }
                HStack {
                    Text("Your chapters, titles and checkmarks as a file: move them to another Mac or share them.")
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Import Collection…") { importing = true }
                    Button("Export Collection…") {
                        file = ExportFile(data: ArkState().manifest, type: .json)
                        exporting = true
                    }
                }
                if let note { Text(note).foregroundStyle(Theme.textSecondary) }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bgBase)
        .navigationTitle("Your Collection")
        .onChange(of: selection) { showHidden = false }
        .onChange(of: showHidden) {   // «Показати приховані» раскрывает жанры со скрытыми — иначе их не найти
            guard showHidden, let l = MediaList(rawValue: selection) else { return }
            let hidden = lines(hiddenRaw)
            expanded.formUnion(l.load().filter { hidden.contains($0.id) }.compactMap { $0.genre.map { selection + "/" + $0 } })
        }
        .sheet(item: $rubisPreview) { p in
            RubisImportSheet(preview: p, have: lines(haveRaw)) { ids in
                haveRaw = lines(haveRaw).union(ids).sorted().joined(separator: "\n")
                // Галочки — в музыке и классике: туда и переводим, если открыт другой раздел.
                if ![MediaList.music.rawValue, MediaList.classical.rawValue].contains(selection) { selection = MediaList.music.rawValue }
                show(String(localized: "Done: marked \(ids.count) albums in World Music and Classical. Scroll up to see them — any checkmark can be removed."))
            }
        }
        .sheet(item: $editing) { item in
            OwnItemSheet(item: item) { save($0, replacing: item.id) }
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: file.type,
                      defaultFilename: file.type == .json ? String(localized: "Digital Ark collection")
                                                          : String(localized: "Your Collection")) { result in
            if case .failure = result { show(String(localized: "Couldn't save the file. Try another folder.")) }
        }
        .confirmationDialog(String(localized: "Delete “\(deleting?.title.current ?? "")”?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let d = deleting { save(nil, replacing: d.id) }
                deleting = nil
            }
        } message: {
            if deleting?.file != nil {
                Text("The copy of the file stays in the Digital Ark folder on the kit disk.")
            } else {
                Text("This title is stored only on this Mac.")
            }
        }
        .alert(naming?.id.isEmpty == false ? String(localized: "Rename Chapter") : String(localized: "New Chapter"),
               isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Chapter name", text: $chapterName)
            Button("Cancel", role: .cancel) { naming = nil }
            Button(naming?.id.isEmpty == false ? String(localized: "Save") : String(localized: "Create")) {
                if let c = naming { saveChapter(c, name: chapterName) }
                naming = nil
            }
            .disabled(chapterName.trimmingCharacters(in: .whitespaces).isEmpty || chapterName.count > ArkCollection.maxFieldLength)
        } message: {
            Text("For example: Family Archive, Home Videos.")
        }
        .confirmationDialog(String(localized: "Delete the chapter “\(deletingChapter?.name ?? "")”?"),
                            isPresented: Binding(get: { deletingChapter != nil }, set: { if !$0 { deletingChapter = nil } })) {
            Button("Delete", role: .destructive) {
                if let c = deletingChapter { deleteChapter(c) }
                deletingChapter = nil
            }
        } message: {
            Text("Its titles are stored only on this Mac and will be deleted with it.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { importCollection($0) }
    }

    /// Жанр — свёрнутая группа: название и «есть X из Y»; внутри — строки с номерами от 1.
    private func genreGroup(_ g: GenreGroup, key: String, have: Set<String>, hidden: Set<String>) -> some View {
        let shown = g.items.filter { !hidden.contains($0.id) }
        let done = shown.filter { have.contains($0.id) }.count
        let isOpen = Binding(get: { expanded.contains(key) },
                             set: { if $0 { expanded.insert(key) } else { expanded.remove(key) } })
        return DisclosureGroup(isExpanded: isOpen) {
            rows(g.items, have: have, hidden: hidden)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Group {
                    if let genre = g.genre { Text(genre.title.current) } else { Text("Added by you") }
                }
                .font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(verbatim: "\(done) / \(shown.count)").font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
                    .accessibilityLabel(Text("Have \(done) of \(shown.count)"))
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .onTapGesture { isOpen.wrappedValue.toggle() }
        }
        .tint(Theme.accent)
    }

    private func rows(_ items: [MediaItem], have: Set<String>, hidden: Set<String>) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { n, item in
                if n > 0 { Rectangle().fill(Theme.strokeHairline).frame(height: 1).padding(.leading, 40) }
                row(item, number: n + 1, have: have, hidden: hidden)
            }
            if items.isEmpty {
                Text("Nothing here yet. Add a title or your own files.")
                    .foregroundStyle(Theme.textSecondary).padding(16)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.strokeHairline).frame(height: 1) }
    }

    /// Строка: номер, галочка «есть», название и автор; свои — со значком, скрытые — бледнее.
    private func row(_ item: MediaItem, number: Int, have: Set<String>, hidden: Set<String>) -> some View {
        let isHidden = hidden.contains(item.id)
        let isMusic = [MediaList.music.rawValue, MediaList.classical.rawValue].contains(selection)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: String(format: "%02d", number)).font(Theme.Font.numeric)
                .foregroundStyle(Theme.textMuted).frame(width: 26, alignment: .trailing)
                .accessibilityHidden(true)
            Toggle(isOn: Binding(get: { have.contains(item.id) }, set: { haveRaw = toggled(item.id, $0, have) })) {
                VStack(alignment: .leading, spacing: 2) {
                    if item.file != nil {
                        Label(item.title.current, systemImage: "doc").labelStyle(OwnLabel())
                            .help("Your file in the Digital Ark folder")
                            .accessibilityHint("Your file in the Digital Ark folder")
                    } else if item.id.hasPrefix("own:") {
                        Label(item.title.current, systemImage: "person.crop.circle").labelStyle(OwnLabel())
                            .help("Added by you")
                            .accessibilityHint("Added by you")
                    } else {
                        Text(item.title.current)
                    }
                    if let c = item.creator?.current {
                        Text(c).font(Theme.Font.body).foregroundStyle(Theme.textSecondary)
                    }
                }
                .font(Theme.Font.headline)
                .foregroundStyle(isHidden ? Theme.textSecondary : Theme.textPrimary)
            }
            .toggleStyle(.checkbox)
            .tint(Theme.accent)
            .disabled(isHidden)
            .layoutPriority(1)
            // Трек-лист Rubis: лидер до года — как длительность на конверте пластинки.
            if let year = item.year {   // без года — без лидера: линия в пустоту только шумит
                DottedLeader().frame(minWidth: 24)
                Text(verbatim: String(year)).font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            } else {
                Spacer(minLength: 0)
            }
            if isMusic, !isHidden {
                Menu("Find Online") { findButtons(item) }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel(Text("Find \(item.title.current) online"))
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if isMusic {
                findButtons(item)
                Divider()
            }
            if let file = item.file {
                Button("Open") { reveal(file, select: false) }
                Button("Show in Finder") { reveal(file, select: true) }
                Divider()
            }
            if item.id.hasPrefix("own:") {
                Button("Edit…") { editing = item }
                Button("Delete…", role: .destructive) { deleting = item }
            } else if isHidden {
                Button("Show in List") { hiddenRaw = toggled(item.id, false, hidden) }
            } else {
                Button("Hide") { hiddenRaw = toggled(item.id, true, hidden) }
            }
        }
    }

    /// D-011: только ссылка на поиск в браузере по умолчанию; отметку «есть» нажатие не ставит.
    @ViewBuilder private func findButtons(_ item: MediaItem) -> some View {
        Button("Find in Apple Music") { find(.appleMusic, item) }
        Button("Find in Spotify") { find(.spotify, item) }
    }

    private func find(_ service: MusicSearch.Service, _ item: MediaItem) {
        if let url = MusicSearch.url(service, title: item.title.current, creator: item.creator?.current) { NSWorkspace.shared.open(url) }
    }

    private func allSections(_ chapters: [ArkChapter]) -> [ArkSection] {
        MediaList.allCases.map(ArkSection.list) + chapters.map(ArkSection.chapter)
    }

    /// Добавить (`replacing` пустой), заменить или удалить (`new == nil`) свою позицию открытого раздела.
    private func save(_ new: MediaItem?, replacing id: String) {
        ArkState.save(new, replacing: id, in: selection)
    }

    /// Новая глава (пустой id) или новое имя существующей. Новая сразу открывается.
    private func saveChapter(_ c: ArkChapter, name: String) {
        var chapters = ArkChapter.decode(chaptersData)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let i = chapters.firstIndex(where: { $0.id == c.id }) {
            chapters[i].name = trimmed
        } else {
            let new = ArkChapter.make(trimmed)
            chapters.append(new)
            selection = new.id
        }
        chaptersData = ArkChapter.encode(chapters)
    }

    /// Глава уходит вместе со своими позициями и их галочками.
    private func deleteChapter(_ c: ArkChapter) {
        var own = OwnItems.decode(ownData)
        let ids = Set((own.removeValue(forKey: c.id) ?? []).map(\.id))
        ownData = OwnItems.encode(own)
        haveRaw = lines(haveRaw).subtracting(ids).sorted().joined(separator: "\n")
        chaptersData = ArkChapter.encode(ArkChapter.decode(chaptersData).filter { $0.id != c.id })
        selection = MediaList.music.rawValue
    }

    /// Скопировать выбранные файлы в папку раздела; на каждый — своя позиция с именем файла. Затем — опись рядом.
    private func addFiles(to section: ArkSection) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let folder: FolderAccess
        do { folder = try model.openKitFolder() } catch {
            show(String(localized: "Choose a disk for the kit on This Mac first.")); return
        }
        let urls = panel.urls, key = section.key, title = section.folderTitle
        copying = true
        Task {
            var added: [MediaItem] = [], failure: ArkFiles.Failure?
            for url in urls {
                let result = await Task.detached { () -> Result<String, ArkFiles.Failure> in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return Result { () throws(ArkFiles.Failure) in try ArkFiles.copy(url, into: folder.url, section: title) }
                }.value
                switch result {
                case .success(let path):
                    added.append(OwnItems.make(title: String(url.deletingPathExtension().lastPathComponent.prefix(ArkCollection.maxFieldLength)),
                                               creator: "", year: nil, file: path))
                case .failure(let f): failure = f
                }
            }
            var all = OwnItems.decode(ownData)
            all[key, default: []] += added
            ownData = OwnItems.encode(all)
            let wrote = ArkFiles.writeManifest(ArkState().manifest, in: folder.url)
            folder.close()
            copying = false
            switch failure {
            case .noSpace?: show(String(localized: "Not enough free space on the kit disk for this file."))
            case .copyFailed?: show(String(localized: "Couldn't copy the file. Check the kit disk and try again."))
            case nil where !wrote: show(String(localized: "Files copied, but the list next to them wasn't saved. Check the kit disk."))
            case nil: show(String(localized: "Copied \(added.count) files to the Digital Ark folder."))
            }
        }
    }

    /// Открыть файл или показать его в Finder. Доступ к папке набора — на время вызова: Finder и приложение
    /// получают свой доступ к файлу от системы.
    private func reveal(_ relative: String, select: Bool) {
        guard let folder = try? model.openKitFolder() else {
            show(String(localized: "Choose a disk for the kit on This Mac first.")); return
        }
        defer { folder.close() }
        guard let url = ArkFiles.resolve(relative, in: folder.url), FileManager.default.fileExists(atPath: url.path) else {
            show(String(localized: "The file isn't in the Digital Ark folder. Connect the kit disk or put the folder back."))
            return
        }
        if select { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSWorkspace.shared.open(url) }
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
        let known = Set(MediaList.allCases.flatMap { $0.load().map(\.id) })
        let r = c.merged(into: OwnItems.decode(ownData), have: lines(haveRaw), known: known,
                         chapters: ArkChapter.decode(chaptersData), hidden: lines(hiddenRaw))
        ownData = OwnItems.encode(r.own)
        chaptersData = ArkChapter.encode(r.chapters)
        haveRaw = r.have.sorted().joined(separator: "\n")
        hiddenRaw = r.hidden.sorted().joined(separator: "\n")
        show(r.skipped == 0 ? String(localized: "Added \(r.added) titles and \(r.checked) checkmarks.")
                            : String(localized: "Added \(r.added) titles and \(r.checked) checkmarks. Skipped \(r.skipped) that couldn't be read or didn't fit."))
    }

    /// Файл читается здесь, разбор и сопоставление — вне главного потока; запись — только из предпросмотра.
    private func importFromRubis(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        rubisReading = true
        note = nil
        Task {
            let r = await Task.detached { RubisImport.evaluate(url) }.value
            rubisReading = false
            switch r {
            case .success(let p): rubisPreview = p
            case .failure(let e): show(RubisImport.message(e))
            }
        }
    }

    /// Итог импорта/сохранения — строкой под кнопками и голосом VoiceOver.
    private func show(_ text: String) {
        note = text
        AccessibilityNotification.Announcement(text).post()
    }

    private func lines(_ raw: String) -> Set<String> { Set(raw.split(separator: "\n").map(String.init)) }

    /// Набор id с добавленным или убранным id — строкой для AppStorage.
    private func toggled(_ id: String, _ on: Bool, _ set: Set<String>) -> String {
        var next = set
        if on { next.insert(id) } else { next.remove(id) }
        return next.sorted().joined(separator: "\n")
    }
}

/// Карточка раздела: значок, название, кольцо «N из M». Выбранная — золотая рамка.
private struct SectionCard: View {
    let section: ArkSection, done: Int, total: Int, selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Image(systemName: section.symbol).font(.system(size: 16)).foregroundStyle(selected ? Theme.accent : Theme.textTertiary)
                    Spacer()
                    ProgressRing(done: done, total: total)
                }
                section.title.font(Theme.Font.headline).foregroundStyle(Theme.textPrimary).lineLimit(2, reservesSpace: true)
                Text(verbatim: "\(done) / \(total)").font(Theme.Font.numeric).foregroundStyle(Theme.textMuted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.bgSelected : Theme.bgRaised, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.strokeHairline))
            .overlay(alignment: .leading) {   // метка выбора: дымка слабая (1.3:1), черта — самостоятельный признак
                if selected { Rectangle().fill(Theme.accent).frame(width: 2) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.title)
        .accessibilityValue(Text("Have \(done) of \(total)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }   // children: .ignore снимает с кнопки нажатие — VoiceOver не мог выбрать раздел
    }
}

/// Пунктирная карточка «+ Свой раздел» — в той же сетке, что и разделы.
private struct AddChapterCard: View {
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.title2)
                Text("New Chapter…").font(.headline).multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 104)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.textSecondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .help("Add your own chapter: family archive, home videos, anything you want to keep")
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
                                         title: title, creator: creator, year: Int(year.trimmingCharacters(in: .whitespaces)),
                                         file: item.file))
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
