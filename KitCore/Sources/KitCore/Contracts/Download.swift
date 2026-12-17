// Контракт: загрузчик по SPEC §6. Реализация — Pack 1d; поведение подтверждено spike (DECISIONS D-003).
import Foundation

public typealias TaskID = UUID

public enum DownloadPhase: Sendable, Equatable {
    case queued
    /// `host` — сервер, который реально отдаёт файл (после перенаправлений; без пути и параметров). nil — ответа ещё нет.
    case downloading(written: Bytes, total: Bytes, bytesPerSecond: Double, host: String? = nil)
    case paused(PauseReason)
    case verifying(read: Bytes, total: Bytes)
    case done(URL)
    case failed(DownloadError)
}

public enum PauseReason: Sendable, Equatable { case user, noNetwork, diskMissing, noSpace }

public enum DownloadError: Error, Sendable, Equatable {
    /// Размер из `Content-Range`/`Content-Length` не совпал с закреплённым → «выпуск изменился». Задача НЕ
    /// перезакрепляется молча: событие пользователю, новая задача — его действием.
    case releaseChanged
    case checksumMismatch
    /// Все зеркала по кругу дали ошибку.
    case allMirrorsFailed(lastError: String)
    case fileTooLargeForVolume(size: Bytes, max: Bytes)
    /// Файл с конечным именем уже есть и сумма не совпала — спрашиваем пользователя (SPEC §6 п. 6).
    case foreignFileExists(String)
    case folderAccessLost
    /// Закреплённый выпуск не годится до любой записи: имя не один компонент с `.zim`, нет зеркал, размер ≤ 0,
    /// или `.part.json` той же задачи описывает другой выпуск (имя/размер/сумма). `.part` при этом не трогаем.
    case invalidRelease(String)
    /// Том не умеет атомарное переименование без замены; проверенный `.part` сохранён, файл не опубликован.
    case cannotPublishSafely(String)
}

/// Правила протокола, которые реализация обязана соблюдать (проверяются тестами 1d на локальном сервере):
/// 1. Точка продолжения N — фактический размер `.part` на диске.
/// 2. Запрос: `Range: bytes=N-`, `If-Range: <PinnedRelease.lastModified>` (если есть).
/// 3. `206`: `Content-Range` = `bytes N-(size−1)/size`, иначе `releaseChanged`.
///    `200`: `Content-Length` == size → `.part` обрезается до 0 и пишется с нуля; иначе `releaseChanged`.
///    `416` при N == size → сразу проверка. `416` при N ≠ size → `.part` обрезается до 0, одна попытка с нуля;
///    повтор → следующее зеркало.
/// 4. Запись — синхронно в колбэке делегата `URLSession` на последовательной `delegateQueue`; это и есть обратное
///    давление: следующий кусок не приходит, пока текущий не записан (факт D-003: память 11–18 МБ на 364 МБ и при
///    медленной записи). Актору — только счётчики прогресса, не чаще 4 раз в секунду; `Data` актору не передаётся.
/// 5. Завершение: размер → SHA-256 порциями по 8 МБ → `renamex_np(.part, .zim, RENAME_EXCL)`; существующий файл
///    никогда не перезаписывается (EEXIST → правило п. 6 SPEC). Сбой между проверкой и переименованием → при
///    следующем запуске `.part` полного размера проверяется заново.
/// 6. Удаляются только свои `.part`/`.part.json` (совпал `taskID`).
/// 7. Пока фаза `downloading`/`verifying` — `ProcessInfo.beginActivity(.idleSystemSleepDisabled)`; на паузе, ошибке,
///    завершении — `endActivity` (факт D-003: `pmset -g assertions` видит и отпускает).
public protocol DownloadManaging: Actor {
    func enqueue(_ release: PinnedRelease, into folder: FolderAccess) throws(DownloadError) -> TaskID
    func pause(_ id: TaskID)
    func resume(_ id: TaskID)
    func cancel(_ id: TaskID)
    /// Поток фаз для экрана «Загрузки». Один файл за раз (SPEC §3).
    func phases() -> AsyncStream<(TaskID, DownloadPhase)>
}

/// Доступ к выбранной папке. Единственный владелец пары start/stopAccessingSecurityScopedResource:
/// `open()` вызывает start, `close()` — stop, ровно один раз; держится всё время жизни задачи загрузки.
/// Закладка — app-scoped (`.withSecurityScope`), хранится в UserDefaults вместе с UUID тома.
/// Факты D-003: переживает перезапуск, пересборку с той же подписью, отключение и возврат диска, переименование тома;
/// другой диск с тем же именем не открывает (`NSCocoaErrorDomain 4`).
public protocol FolderAccess: AnyObject, Sendable {
    var url: URL { get }
    var volumeUUID: String { get }
    func close()
}

public enum FolderAccessError: Error, Sendable, Equatable {
    case noBookmark
    /// Закладка не разрешилась (диск отключён или другой) → «подключи диск или выбери папку заново».
    case unresolvable
    /// Разрешилась, но UUID тома не тот, что сохранён.
    case differentVolume
    case accessDenied
}

public protocol FolderAccessStoring: Sendable {
    /// Сохраняет закладку на папку, выбранную в NSOpenPanel.
    func save(_ url: URL) throws(FolderAccessError)
    /// Открывает доступ; устаревшая закладка освежается, пока доступ открыт.
    func open() throws(FolderAccessError) -> FolderAccess
    /// Куда указывает запомненная закладка, без открытия доступа: узнать ту же папку, когда доступа к ней нет.
    func savedURL() -> URL?
}

public extension FolderAccessStoring {
    /// Куда указывает запомненная закладка, без открытия доступа; nil — неизвестно.
    func savedURL() -> URL? { nil }
}
