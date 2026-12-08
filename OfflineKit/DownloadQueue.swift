// Очередь «Загрузок» (SPEC §3, §6): закрепление выпуска, постановка в загрузчик, сохранение между запусками.
// Отложенное из ревью S02: очередь переживает выход из приложения; при возобновлении закладка папки
// разрешается заново, и BookmarkFolderStore.open() сверяет UUID тома (другой диск → differentVolume).
import Foundation
import Network
import Observation
import KitCore

struct QueueItem: Codable, Identifiable, Equatable {
    var id: TaskID { release.taskID }
    var entryID: String
    var title: Localized
    var release: PinnedRelease
    /// Готовый файл; nil — ещё не скачан.
    var finished: URL?
    /// Пауза поставлена пользователем: после перезапуска задача не стартует сама (nil в старых файлах = нет).
    var pausedByUser: Bool?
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
    private var network: NWPathMonitor?
    /// Стояли на паузе пользователя при запуске — в загрузчик не поставлены.
    private var notInDownloader: Set<TaskID> = []

    /// Есть незаконченные задачи: пока они есть, диск не меняем — их `.part` лежат в текущей папке.
    var hasUnfinished: Bool { isAdding || items.contains { $0.finished == nil } }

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
        for i in items where i.finished == nil && i.pausedByUser == true {
            phases[i.id] = .paused(.user); notInDownloader.insert(i.id)
        }
        let unfinished = items.filter { $0.finished == nil && $0.pausedByUser != true }.map(\.release)
        if !unfinished.isEmpty { await enqueue(unfinished) }
        watchNetwork()
    }

    /// Сеть вернулась — продолжаем то, что встало из-за сети (не трогаем паузы пользователя и диска).
    private func watchNetwork() {
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self else { return }
                for (id, phase) in self.phases where phase == .paused(.noNetwork) { await self.downloader.resume(id) }
            }
        }
        m.start(queue: .global(qos: .utility))
        network = m
    }

    /// Выбранный диск снова подключён: продолжить вставшее из-за диска и то, что не встало при запуске без диска.
    /// Паузы пользователя не трогаем.
    func diskReturned() async {
        problem = nil
        for (id, phase) in phases where phase == .paused(.diskMissing) { await downloader.resume(id) }
        let lost = items.filter { i in
            guard i.finished == nil, i.pausedByUser != true else { return false }
            return switch phases[i.id] { case nil, .failed(.folderAccessLost)?: true; default: false }
        }
        if await enqueue(lost.map(\.release)) > 0 { for i in lost { notInDownloader.remove(i.id) } }
    }

    /// Закрепить выпуски архивов и поставить их в очередь. Уже стоящие в очереди пропускаются.
    /// `limit` — сколько места в бюджете есть под эти архивы: выпуски могли вырасти со времени снимка каталога.
    func add(_ entries: [KiwixEntry], limit: Bytes? = nil) async {
        isAdding = true
        defer { isAdding = false }
        problem = nil
        // Папку проверяем до сети: без неё задачи не создаём (иначе очередь заблокировала бы выбор диска).
        do { try folders.open().close() } catch {
            problem = String(localized: "Choose a disk for the kit on This Mac first.")
            return
        }
        var added: [QueueItem] = []
        for e in entries where !items.contains(where: { $0.entryID == e.id }) {
            do {
                let release = try await resolver.pin(latest(e), taskID: UUID())
                added.append(QueueItem(entryID: e.id, title: e.title, release: release))
            } catch {
                problem = String(localized: "Couldn't reach the Kiwix library. Check the connection and try again.")
            }
        }
        let need = added.reduce(0) { $0 + $1.release.sizeBytes }   // размеры ≤ 1 ПБ (OPDSClient), сумма не переполняется
        if let limit, need > limit {
            problem = String(localized: "The archives grew since the catalog: they need \(formatBytes(need)), and \(formatBytes(limit)) is free in the space you set aside. Give the kit more space on This Mac.")
            return
        }
        items += added
        // Сначала задача на диске, потом передача: иначе после сбоя новый запуск не узнает свой .part.
        guard save() else {
            items.removeAll { a in added.contains { $0.id == a.id } }
            problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.")
            return
        }
        await enqueue(added.map(\.release))
    }

    func pause(_ item: QueueItem) {
        setPausedByUser(item, true)
        Task { await downloader.pause(item.id) }
    }

    func resume(_ item: QueueItem) {
        setPausedByUser(item, false)
        switch phases[item.id] {
        case _ where notInDownloader.contains(item.id), nil, .failed(.allMirrorsFailed)?, .failed(.folderAccessLost)?:
            // Задачи в загрузчике нет или она завершена — тот же выпуск с тем же taskID ставится заново, .part докачивается.
            Task { if await enqueue([item.release]) > 0 { notInDownloader.remove(item.id) } }
        default:
            Task { await downloader.resume(item.id) }
        }
    }

    private func setPausedByUser(_ item: QueueItem, _ on: Bool) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), (items[i].pausedByUser == true) != on else { return }
        items[i].pausedByUser = on
        if !save() { problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.") }
    }

    /// Убрать из очереди. Недокачанный `.part` загрузчик удаляет сам (только свой).
    func remove(_ item: QueueItem) {
        if notInDownloader.remove(item.id) != nil, item.finished == nil, let folder = try? folders.open() {
            Downloader.discard(item.release, in: folder.url)   // задачи нет в загрузчике — его отмена файлы не уберёт
            folder.close()
        }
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

    @discardableResult
    private func enqueue(_ releases: [PinnedRelease]) async -> Int {
        guard !releases.isEmpty else { return 0 }
        let folder: FolderAccess
        do { folder = try folders.open() } catch {
            problem = switch error {
            case .noBookmark: String(localized: "Choose a disk for the kit on This Mac first.")
            case .differentVolume, .unresolvable:
                String(localized: "The disk you chose isn't connected. Connect it to continue the downloads.")
            case .accessDenied: String(localized: "No access to the chosen folder. Choose it again on This Mac.")
            }
            return 0
        }
        var queued = 0
        for r in releases {
            do { _ = try await downloader.enqueue(r, into: folder); queued += 1 }
            catch { phases[r.taskID] = .failed(error) }
        }
        // Загрузчик держит доступ, пока у него есть задачи; если ни одна не встала — закрываем сами.
        if queued == 0 { folder.close() }
        return queued
    }

    private func apply(_ id: TaskID, _ phase: DownloadPhase) {
        phases[id] = phase
        // Сеть могла вернуться раньше, чем пришла эта пауза: событие монитора уже прошло — проверяем сами.
        if phase == .paused(.noNetwork) {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.phases[id] == .paused(.noNetwork), self.network?.currentPath.status == .satisfied else { return }
                await self.downloader.resume(id)
            }
        }
        if case .done(let url) = phase, let i = items.firstIndex(where: { $0.id == id }) {
            items[i].finished = url
            save()
        }
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: file, options: .atomic)
            return true
        } catch { return false }
    }
}
