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
    /// Последняя попытка проверки SHA-256 готового файла (при загрузке или «Перевірити ще раз»). nil в старых файлах.
    var checked: ArchiveCheck?
    /// Последний ОКОНЧАТЕЛЬНЫЙ итог: false — сумма не совпала, и снимает это только новое совпадение
    /// (неудавшаяся проверка его не трогает). nil — не было несовпадения.
    var verified: Bool?
    /// UUID тома, на который ставилась загрузка: другой диск под тем же путём — не наш файл (не проверяет,
    /// не снимает несовпадение, не засчитывается). nil в старых файлах — штампуется томом первой проверки,
    /// дошедшей до самого файла.
    var volumeUUID: String?
}

/// Попытка проверки суммы с датой («Перевір сам», контракт честности v1). Сохраняется в очереди. nil у готового
/// файла — проверен загрузчиком при скачивании (до этой версии дата не записывалась).
struct ArchiveCheck: Codable, Equatable {
    enum Outcome: Codable, Equatable { case matched, mismatch, unavailable(UnavailableReason) }
    var date: Date
    var outcome: Outcome
}

/// Почему проверить не удалось. Хранится кодом, текст — на языке интерфейса в момент показа.
enum UnavailableReason: String, Codable, Equatable {
    case noDiskChosen, diskNotConnected, noFolderAccess, outsideFolder, fileMissing, noFileAccess, unreadable, interrupted

    var text: String {
        switch self {
        case .noDiskChosen: String(localized: "no disk is chosen on This Mac")
        case .diskNotConnected: String(localized: "the disk with the archives isn't connected")
        case .noFolderAccess: String(localized: "no access to the folder chosen on This Mac")
        case .outsideFolder: String(localized: "the archive is outside the folder chosen on This Mac")
        case .fileMissing: String(localized: "the file isn't on the disk")
        case .noFileAccess: String(localized: "no access to the file")
        case .unreadable: String(localized: "couldn't read the file")
        case .interrupted: String(localized: "the check was interrupted")
        }
    }
}

extension QueueItem {
    /// Файл есть, но сумма не совпала (и с тех пор не совпала заново): не засчитывать, не открывать, не продолжать.
    var failedCheck: Bool { finished != nil && verified == false }
    /// Последняя попытка проверки не удалась: «не удалось проверить» никогда не выглядит как успех (контракт честности v1).
    var lastCheckUnavailable: Bool { if case .unavailable? = checked?.outcome { true } else { false } }
    /// Готовый файл, который можно показывать проверенным и засчитывать: последний итог — совпадение.
    var checkedOK: Bool { finished != nil && !failedCheck && !lastCheckUnavailable }
    /// Сервер, который отдаёт файл, — из списка зеркал `.meta4`. Нет — показываем: сюда привело перенаправление.
    /// Файл на этом томе (nil у старой записи — том ещё не известен, не отказываем).
    func isOn(volume uuid: String?) -> Bool { volumeUUID == nil || volumeUUID == uuid }
    func isListedMirror(_ host: String) -> Bool { release.mirrors.contains { $0.host?.lowercased() == host.lowercased() } }
}

@MainActor @Observable
final class DownloadQueue {
    private(set) var items: [QueueItem] = []
    private(set) var phases: [TaskID: DownloadPhase] = [:]
    /// Проблема всей очереди: нет папки, диск отключён, нет сети при закреплении.
    private(set) var problem: String?
    private(set) var isAdding = false
    /// Идёт пересчёт суммы этих архивов.
    private(set) var rechecking: Set<TaskID> = []
    /// Идёт «Завантажити заново…»: файл уходит в Корзину, затем архив ставится заново.
    private(set) var redownloading: Set<TaskID> = []

    private let downloader: any DownloadManaging
    private let resolver: KiwixResolving
    private let folders: FolderAccessStoring
    private let file: URL
    private var listener: Task<Void, Never>?
    private var network: NWPathMonitor?
    /// Стояли на паузе пользователя при запуске — в загрузчик не поставлены.
    private var notInDownloader: Set<TaskID> = []

    /// Есть незаконченные задачи: пока они есть, диск не меняем — их `.part` лежат в текущей папке.
    var hasUnfinished: Bool { isAdding || !redownloading.isEmpty || items.contains { $0.finished == nil } }

    init(downloader: any DownloadManaging = Downloader(), resolver: KiwixResolving = OPDSClient(),
         folders: FolderAccessStoring = BookmarkFolderStore(),
         file: URL = URL.applicationSupportDirectory.appendingPathComponent("queue.json")) {
        self.downloader = downloader; self.resolver = resolver; self.folders = folders; self.file = file
    }

    /// При запуске: прочитать сохранённую очередь и продолжить незаконченное в той же папке.
    /// Однократно: `.task` окна запускается заново при каждом открытии окна, а приложение живёт без окон.
    func start() async {
        guard listener == nil else { return }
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

    /// «Завантажити заново…» после несовпадения: убрать повреждённый файл этой записи в Корзину и поставить архив
    /// заново. Корзина, а не удаление: файл после проверки могли заменить исправным — действие обратимо.
    /// Только обычный файл с именем выпуска прямо в выбранной папке на известном диске записи; каталог, ссылку,
    /// чужое и запись без диска не трогаем. `limit` — как у `add`.
    func redownload(_ item: QueueItem, entry: KiwixEntry, limit: Bytes? = nil) async {
        guard entry.id == item.entryID, let cur = items.first(where: { $0.id == item.id }), cur.failedCheck,
              let url = cur.finished, let want = cur.volumeUUID,
              !rechecking.contains(item.id), redownloading.isEmpty, !isAdding else { return }   // по одной: общий бюджет
        redownloading.insert(item.id)   // до первого await: второй запуск, пересчёт и смена диска ждут
        defer { redownloading.remove(item.id) }
        let folders = self.folders, name = cur.release.fileName
        // true — убран или его уже нет; false — не файл набора; nil — нет доступа к диску. Вне главного потока.
        let moved: Bool? = await Task.detached { () -> Bool? in
            guard let folder = try? folders.open() else { return nil }
            defer { folder.close() }
            let dir = folder.url.standardizedFileURL
            guard want == folder.volumeUUID, url.lastPathComponent == name,
                  url.deletingLastPathComponent().standardizedFileURL.path == dir.path else { return false }
            let target = dir.appendingPathComponent(name)
            var st = stat()
            if lstat(target.path, &st) != 0 { return errno == ENOENT ? true : nil }
            guard st.st_mode & S_IFMT == S_IFREG else { return false }
            // ponytail: между lstat и trashItem путь могут подменить — не страшно, Корзина обратима
            return (try? FileManager.default.trashItem(at: target, resultingItemURL: nil)) != nil ? true : nil
        }.value
        switch moved {
        case true?:
            // пока шла операция, запись могли убрать — тогда не ставим заново.
            // ponytail: не закрепился выпуск (нет сети) — записи нет, архив снова «не в черзі» в «Мій набір»
            guard let now = items.first(where: { $0.id == item.id }) else { return }
            remove(now)
            await add([entry], limit: limit)
        case false?: problem = String(localized: "This file isn't in the kit folder on the chosen disk, so the app won't touch it.")
        case nil: problem = String(localized: "Couldn't move the damaged file to the Trash. Connect the kit disk and try again.")
        }
    }

    /// «Перевірити ще раз»: пересчитать SHA-256 готового файла и сверить с суммой из `.meta4` Kiwix.
    func recheck(_ item: QueueItem, hash: @escaping @Sendable (URL) async throws -> String = Downloader.sha256(of:)) async {
        guard let url = item.finished, !rechecking.contains(item.id), !redownloading.contains(item.id),
              let i0 = items.firstIndex(where: { $0.id == item.id }) else { return }
        // Сначала на диск «прервано»: если итог потом не сохранится (или приложение закроют), после перезапуска
        // будет «не удалось проверить», а не прежний успех. Не записалось — не проверяем.
        // Не записалось — прежний успех не возвращаем и в памяти: попытка видна как прерванная.
        items[i0].checked = ArchiveCheck(date: .now, outcome: .unavailable(.interrupted))
        guard save() else {
            problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.")
            return
        }
        rechecking.insert(item.id)
        defer { rechecking.remove(item.id) }
        // Закладка, UUID тома, файл и хеш — вне главного потока: зависший внешний диск не держит интерфейс.
        let want = items[i0].volumeUUID, expected = item.release.sha256, folders = self.folders
        let (outcome, volume) = await Task.detached { () -> (ArchiveCheck.Outcome, String?) in
            let folder: FolderAccess
            do throws(FolderAccessError) { folder = try folders.open() } catch {
                let reason: UnavailableReason = switch error {
                case .noBookmark: .noDiskChosen
                case .differentVolume, .unresolvable: .diskNotConnected
                case .accessDenied: .noFolderAccess
                }
                return (.unavailable(reason), nil)
            }
            defer { folder.close() }
            if let want, want != folder.volumeUUID { return (.unavailable(.diskNotConnected), nil) }
            return (await Self.check(url, expected: expected, in: folder.url, hash: hash), folder.volumeUUID)
        }.value
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        // Старая запись без UUID привязывается к тому, только если проверка дошла до файла в выбранной папке.
        // ponytail: старая запись с несовпадением, впервые проверенная на другом диске под тем же путём, этого
        // не отличит; до выхода в App Store такие записи есть только на машине разработки.
        if want == nil, let volume, outcome == .matched || outcome == .mismatch { items[i].volumeUUID = volume }
        items[i].checked = ArchiveCheck(date: .now, outcome: outcome)
        switch outcome {
        case .matched: items[i].verified = nil
        case .mismatch: items[i].verified = false
        case .unavailable: break   // несовпадение не снимается тем, что проверить не удалось
        }
        if !save() { problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.") }
    }

    /// Доступ есть только к выбранной сейчас папке: архив из прежней папки проверить нельзя — так и говорим.
    nonisolated private static func check(_ url: URL, expected: String, in folder: URL,
                              hash: @Sendable (URL) async throws -> String) async -> ArchiveCheck.Outcome {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(folder.standardizedFileURL.path + "/") else { return .unavailable(.outsideFolder) }
        // Вне главного потока: open на зависшем диске или FIFO не держит интерфейс. O_NONBLOCK — FIFO не ждёт писателя,
        // fstat — только обычный файл. errno, а не fileExists: та возвращает false и тогда, когда существование не определить.
        let probe = await Task.detached { () -> UnavailableReason? in
            let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            if fd < 0 { return errno == ENOENT ? .fileMissing : errno == EACCES || errno == EPERM ? .noFileAccess : .unreadable }
            defer { close(fd) }
            var st = stat()
            return fstat(fd, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG ? nil : .unreadable
        }.value
        if let probe { return .unavailable(probe) }
        guard let hex = try? await hash(url) else { return .unavailable(.unreadable) }
        return hex == expected ? .matched : .mismatch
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
        var queued = 0
        // Доступ к папке — свой у каждой задачи: загрузчик закрывает его, когда задача кончилась, и быстро
        // завершившаяся первая задача не закроет доступ следующей.
        for (n, r) in releases.enumerated() {
            // запись могли убрать, пока шла постановка предыдущих (await): удалённое не качаем
            guard items.contains(where: { $0.id == r.taskID }) else { continue }
            let folder: FolderAccess
            do { folder = try folders.open() } catch {
                // остаток пачки — с кнопкой «Продовжити», а не вечное «Очікування»
                for rest in releases[n...] { phases[rest.taskID] = .failed(.folderAccessLost) }
                problem = switch error {
                case .noBookmark: String(localized: "Choose a disk for the kit on This Mac first.")
                case .differentVolume, .unresolvable:
                    String(localized: "The disk you chose isn't connected. Connect it to continue the downloads.")
                case .accessDenied: String(localized: "No access to the chosen folder. Choose it again on This Mac.")
                }
                break
            }
            do {
                _ = try await downloader.enqueue(r, into: folder)
                guard let i = items.firstIndex(where: { $0.id == r.taskID }) else { await downloader.cancel(r.taskID); continue }
                queued += 1
                items[i].volumeUUID = folder.volumeUUID
            } catch { phases[r.taskID] = .failed(error); folder.close() }   // задача не встала — доступ закрываем сами
        }
        if queued > 0 && !save() {
            problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.")
        }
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
            items[i].checked = ArchiveCheck(date: .now, outcome: .matched)   // загрузчик публикует только совпавший файл
            items[i].verified = nil
            if !save() { problem = String(localized: "Couldn't save the download queue. Check free space on the Mac's disk and try again.") }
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
