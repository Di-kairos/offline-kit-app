// «Списки» (SPEC §3, возвращены в 1.0 — D-006): что иметь офлайн. Только названия и авторы, галочка «уже есть».
// Источников скачивания нет. Данные — catalog/lists/*.json в бандле (обновляются с выпуском приложения).
import SwiftUI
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

    /// Порядок строк — как в файле: его утверждает Di-kairos (tools/lists_pick.json).
    func load(bundle: Bundle = .main) -> [MediaItem] {
        guard let url = bundle.url(forResource: rawValue, withExtension: "json", subdirectory: "lists"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }
}

struct ListsView: View {
    @Environment(AppModel.self) private var model
    @State private var list: MediaList = .music
    /// Отмеченные «уже есть», id через перевод строки.
    @AppStorage("lists.have") private var haveRaw = ""

    /// Без покупки видна только начальная часть каждого списка (SPEC §8).
    static let previewCount = 5

    var body: some View {
        let items = list.load()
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
                            Text(item.title.current)
                            if let line = subtitle(item) {
                                Text(line).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!unlocked)
                }
            } header: {
                Text("Have \(items.filter { have.contains($0.id) }.count) of \(items.count)")
            }
            if !unlocked { UnlockSection() }
        }
        .formStyle(.grouped)
        .navigationTitle("Lists")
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
