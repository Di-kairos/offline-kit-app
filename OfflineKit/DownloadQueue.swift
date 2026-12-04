// Очередь «Загрузок» (SPEC §3, §6): закрепление выпуска, постановка в загрузчик, сохранение между запусками.
// Отложенное из ревью S02: очередь переживает выход из приложения; при возобновлении закладка папки
// разрешается заново, и BookmarkFolderStore.open() сверяет UUID тома (другой диск → differentVolume).
import Foundation
import Observation
import KitCore

struct QueueItem: Codable, Identifiable, Equatable {
    var id: TaskID { release.taskID }
    var entryID: String
    var title: Localized
    var release: PinnedRelease
    /// Готовый файл; nil — ещё не скачан.
    var finished: URL?
}

@MainActor @Observable
final class DownloadQueue {
    private(set) var items: [QueueItem] = []
    private(set) var phases: [TaskID: DownloadPhase] = [:]
    /// Проблема всей очереди: нет папки, диск отключён, нет сети при закреплении.
    private(set) var problem: String?
    private(set) var isAdding = false

    private let downloader: any DownloadManaging
    private let resolver: KiwixResolving
    private let folders: FolderAccessStoring
    private let file: URL
    private var listener: Task<Void, Never>?

    init(downloader: any DownloadManaging = Downloader(), resolver: KiwixResolving = OPDSClient(),
         folders: FolderAccessStoring = BookmarkFolderStore(),
         file: URL = URL.applicationSupportDirectory.appendingPathComponent("queue.json")) {
        self.downloader = downloader; self.resolver = resolver; self.folders = folders; self.file = file
    }

    /// При запуске: прочитать сохранённую очередь и продолжить незаконченное в той же папке.
    func start() async {
        let stream = await downloader.phases()
        listener = Task { [weak self] in
            for await (id, phase) in stream { self?.apply(id, phase) }
        }
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([QueueItem].self, from: data) {
            items = saved
        }
        let unfinished = items.filter { $0.finished == nil }.map(\.release)
        if !unfinished.isEmpty { await enqueue(unfinished) }
    }

    /// Закрепить выпуски архивов и поставить их в очередь. Уже стоящие в очереди пропускаются.
    func add(_ entries: [KiwixEntry]) async {
        isAdding = true
        defer { isAdding = false }
        problem = nil
        var pinned: [PinnedRelease] = []
        for e in entries where !items.contains(where: { $0.entryID == e.id }) {
            do {
                let release = try await resolver.pin(latest(e), taskID: UUID())
                items.append(QueueItem(entryID: e.id, title: e.title, release: release))
                pinned.append(release)
            } catch {
                problem = String(localized: "Couldn't reach the Kiwix library. Check the connection and try again.")
            }
        }
        save()
        await enqueue(pinned)
    }

    func pause(_ item: QueueItem) { Task { await downloader.pause(item.id) } }
    func resume(_ item: QueueItem) {
        if phases[item.id] == nil {              // после ошибки доступа к папке задачи в загрузчике нет
            Task { await enqueue([item.release]) }
        } else {
            Task { await downloader.resume(item.id) }
        }
    }

    /// Убрать из очереди. Недокачанный `.part` загрузчик удаляет сам (только свой).
    func remove(_ item: QueueItem) {
        Task { await downloader.cancel(item.id) }
        items.removeAll { $0.id == item.id }
        phases[item.id] = nil
        save()
    }

    private func latest(_ e: KiwixEntry) async throws -> OPDSEntry {
        let all = try await resolver.releases(name: e.name)
        guard let hit = latestRelease(all, name: e.name, flavour: e.flavour.rawValue) else {
            throw KiwixError.notFound(name: e.name, flavour: e.flavour.rawValue)
        }
        return hit
    }

    private func enqueue(_ releases: [PinnedRelease]) async {
        guard !releases.isEmpty else { return }
        let folder: FolderAccess
        do { folder = try folders.open() } catch {
            problem = switch error {
            case .noBookmark: String(localized: "Choose a disk for the kit on My Mac first.")
            case .differentVolume, .unresolvable:
                String(localized: "The disk you chose isn't connected. Connect it to continue the downloads.")
            case .accessDenied: String(localized: "No access to the chosen folder. Choose it again on My Mac.")
            }
            return
        }
        var queued = 0
        for r in releases {
            do { _ = try await downloader.enqueue(r, into: folder); queued += 1 }
            catch { phases[r.taskID] = .failed(error) }
        }
        // Загрузчик держит доступ, пока у него есть задачи; если ни одна не встала — закрываем сами.
        if queued == 0 { folder.close() }
    }

    private func apply(_ id: TaskID, _ phase: DownloadPhase) {
        phases[id] = phase
        if case .done(let url) = phase, let i = items.firstIndex(where: { $0.id == id }) {
            items[i].finished = url
            save()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
