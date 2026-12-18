// «Імпортувати з Rubis…» (ark-hub D-006, «Связка 2»): список альбомов из Rubis → галочки «уже есть».
// Отдельный маршрут, не импорт ArkCollection: из файла берутся только artist/title/year, id — никогда.
// Ничего не пишет до «Позначити»; снимать, скрывать и удалять не умеет.
import SwiftUI
import KitCore

enum RubisImport {
    /// Всё, что нужно экрану предпросмотра; считается вне главного потока.
    struct Preview: Identifiable {
        let id = UUID()
        var outcome: ArkAlbumImport.Outcome
        var unreadable: Int
    }

    /// Индекс по встроенным спискам музыки и классики, три локализации и `aliases` — один раз за запуск.
    static let index = ArkAlbumImport.Index(
        [MediaList.music, .classical].flatMap { list in
            list.load().map { i in
                ArkAlbumImport.CatalogItem(
                    id: i.id, creators: i.creator.map { [$0.en, $0.uk, $0.ru] } ?? [],
                    titles: [i.title.en, i.title.uk, i.title.ru], aliases: i.aliases ?? [],
                    year: i.year, yearIsAlbum: list == .music)
            }
        })

    static let items: [String: MediaItem] = Dictionary(
        [MediaList.music, .classical].flatMap { $0.load() }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    /// Только обычный файл; один дескриптор, не больше предела + 1 байт; доступ закрывается сразу после чтения.
    /// Тип проверяется на уже открытом дескрипторе (fstat), а не по пути: подменить файл между проверкой и
    /// чтением нельзя. O_NONBLOCK — чтобы FIFO не повесил open.
    static func read(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        let limit = ArkAlbumImport.maxFileBytes + 1
        var data = Data(count: limit), total = 0
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            while total < limit {
                let n = Darwin.read(fd, buf.baseAddress! + total, limit - total)
                if n == 0 { return true }
                if n < 0 { if errno == EINTR { continue }; return false }
                total += n
            }
            return true
        }
        guard ok else { return nil }
        data.count = total
        return data
    }

    enum Failure: Error { case unreadable, invalid(ArkAlbumImport.ParseError) }

    /// Чтение, разбор и сопоставление — целиком вне главного потока.
    static func evaluate(_ url: URL) -> Result<Preview, Failure> {
        guard let data = read(url) else { return .failure(.unreadable) }
        return evaluate(data).mapError { .invalid($0) }
    }

    static func evaluate(_ data: Data) -> Result<Preview, ArkAlbumImport.ParseError> {
        do {
            let parsed = try ArkAlbumImport.parse(data)
            return .success(Preview(outcome: index.match(parsed.albums), unreadable: parsed.unreadable))
        } catch {
            return .failure(error)
        }
    }

    /// Варианты, уже отмеченные или найденные по другой записи, из выбора убираются; пустая группа — тоже.
    static func openChoices(_ o: ArkAlbumImport.Outcome, have: Set<String>) -> [ArkAlbumImport.Choice] {
        let settled = have.union(o.found)
        return o.choices.compactMap { c in
            let ids = c.ids.filter { !settled.contains($0) }
            return ids.isEmpty ? nil : ArkAlbumImport.Choice(album: c.album, ids: ids)
        }
    }

    static func message(_ f: Failure) -> String {
        guard case .invalid(let e) = f else { return String(localized: "Couldn't open the file. Choose it again.") }
        return switch e {
        case .tooLarge: String(localized: "This file is too large (over 8 MB) — it doesn't look like an album list. Choose the file saved from Rubis.")
        case .tooManyAlbums: String(localized: "The file has more than 20,000 albums — the app doesn't accept it.")
        default: String(localized: "This isn't a list from Rubis. Open Rubis, click File → Export Albums for Ark… in the menu bar at the top of the screen, save the file and choose it here.")
        }
    }
}

/// Предпросмотр: найденные (галочки стоят, можно снять), уже отмеченные, «выбрать» (галочек нет), чего нет.
struct RubisImportSheet: View {
    let preview: RubisImport.Preview
    let have: Set<String>
    let onMark: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String>
    /// Выбор в каждой неоднозначной записи: один вариант или ничего (по умолчанию ничего).
    @State private var chosen: [Int: String] = [:]
    private let choices: [ArkAlbumImport.Choice]

    init(preview: RubisImport.Preview, have: Set<String>, onMark: @escaping (Set<String>) -> Void) {
        self.preview = preview; self.have = have; self.onMark = onMark
        _picked = State(initialValue: Set(preview.outcome.found.filter { !have.contains($0) }))
        choices = RubisImport.openChoices(preview.outcome, have: have)
    }

    private var marking: Set<String> { picked.union(chosen.values) }
    /// Отмечать нечего: всё найденное уже отмечено или совпадений нет.
    private var done: Bool { choices.isEmpty && !preview.outcome.found.contains { !have.contains($0) } }

    var body: some View {
        let fresh = preview.outcome.found.filter { !have.contains($0) }
        let already = preview.outcome.found.filter { have.contains($0) }
        let missing = preview.outcome.missing
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Albums from Rubis").font(Theme.Font.title).foregroundStyle(Theme.textPrimary)
                if done {
                    Text(preview.outcome.found.isEmpty && preview.outcome.choices.isEmpty
                         ? "No matches found in the collection." : "All found albums are already marked.")
                        .foregroundStyle(Theme.textPrimary)
                } else {
                    Text("This only adds “I have it” checkmarks — your recordings stay in Rubis. Nothing changes until you press Mark Selected, and you can uncheck any album later in the list.")
                        .foregroundStyle(Theme.textPrimary)
                }
                if !choices.isEmpty {
                    group("Choose the matching album: \(choices.count)") {
                        Text("The collection has several similar titles. Pick yours, or leave “Skip this album” if you're not sure.")
                            .foregroundStyle(Theme.textSecondary)
                        ForEach(Array(choices.enumerated()), id: \.offset) { n, c in
                            Divider().overlay(Theme.strokeHairline)
                            VStack(alignment: .leading, spacing: 6) {
                                let rubis = Text("In your Rubis: \(c.album.artist) — \(c.album.title)")
                                rubis.foregroundStyle(Theme.textSecondary)
                                Picker(selection: Binding(get: { chosen[n] ?? "" }, set: { chosen[n] = $0.isEmpty ? nil : $0 })) {
                                    ForEach(c.ids, id: \.self) { label($0).tag($0) }
                                    Text("Skip this album").tag("")
                                } label: { rubis }
                                .pickerStyle(.radioGroup)
                                .labelsHidden()
                            }
                        }
                    }
                }
                if !fresh.isEmpty {
                    group("Matched in the collection: \(fresh.count)") {
                        Text("Already checked as “I have this album”. Uncheck any you don't want marked.").foregroundStyle(Theme.textSecondary)
                        ForEach(fresh, id: \.self) { toggle($0) }
                    }
                }
                if !already.isEmpty {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(already, id: \.self) { id in
                                Label { label(id) } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.textSecondary) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Text("Already marked earlier: \(already.count)").font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                if !missing.isEmpty {
                    Text("The collection holds only selected works, so most of your albums won't be here — that's normal. Classical works are listed under the composer, not the performer: you can mark them yourself in Classical.")
                        .foregroundStyle(Theme.textSecondary)
                    DisclosureGroup {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(missing.enumerated()), id: \.offset) { _, a in
                                Text(verbatim: "\(a.artist) — \(a.title)").foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Text("Not in the collection: \(missing.count)").font(Theme.Font.headline).foregroundStyle(Theme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                if preview.unreadable > 0 {
                    Text("Skipped \(preview.unreadable) entries the app couldn't read — the rest of the file was checked.").foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 560, height: 600)
        .background(Theme.bgBase)
        .toolbar {
            if !done { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                if done {
                    Button("Close") { dismiss() }
                } else {
                    Button("Mark Selected (\(marking.count))") { onMark(marking); dismiss() }.disabled(marking.isEmpty)
                }
            }
        }
    }

    private func group(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.Font.headline).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func toggle(_ id: String) -> some View {
        Toggle(isOn: Binding(get: { picked.contains(id) }, set: { if $0 { picked.insert(id) } else { picked.remove(id) } })) {
            label(id)
        }
        .toggleStyle(.checkbox)
    }

    /// Позиция ковчега так, как она в списке: название, автор, год — с переносом, без обрезки.
    private func label(_ id: String) -> some View {
        let item = RubisImport.items[id]
        let line = [item?.creator?.current, item?.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item?.title.current ?? id).foregroundStyle(Theme.textPrimary)
            if !line.isEmpty { Text(verbatim: line).foregroundStyle(Theme.textSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
