// Свои файлы ковчега (D-011): копия в `<папка набора>/Digital Ark/<раздел>/`, в позиции — путь относительно
// `Digital Ark/`. Обычная папка: читается в Finder без приложения, переносится на другой диск или Mac целиком.
import Foundation

enum ArkFiles {
    static let root = "Digital Ark"
    static let manifest = "collection.json"

    enum Failure: Error, Equatable { case noSpace, copyFailed }

    /// Имя папки раздела в Finder: без `/` и `:`, без точки в начале, не пустое, не длиннее 100 символов.
    static func folderName(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        s = String(s.prefix(100))
        return s.isEmpty ? "Chapter" : s
    }

    /// Путь из файла коллекции годится: относительный, `<раздел>/<файл>`, без `..` и пустых частей.
    static func isSafe(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && relative.count <= 400 && !relative.hasPrefix("/")
            && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }
    }

    /// Файл позиции внутри папки набора; nil — путь негодный.
    static func resolve(_ relative: String, in folder: URL) -> URL? {
        guard isSafe(relative) else { return nil }
        return folder.appendingPathComponent(root, isDirectory: true).appendingPathComponent(relative)
    }

    /// Копирует файл в папку раздела; имя занято — «имя 2.ext», «имя 3.ext»… Возвращает путь относительно `Digital Ark/`.
    /// На одном томе APFS копия — клон, место не тратится.
    static func copy(_ source: URL, into folder: URL, section: String) throws(Failure) -> String {
        let fm = FileManager.default
        let dir = folder.appendingPathComponent(root, isDirectory: true).appendingPathComponent(folderName(section), isDirectory: true)
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage).flatMap { $0 } ?? Int64.max
        // ponytail: клон на том же APFS места не занимает, но проверяем как копию — запас лучше ложного «влезет».
        guard Int64(size) < free else { throw .noSpace }
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch { throw .copyFailed }
        let stem = source.deletingPathExtension().lastPathComponent, ext = source.pathExtension
        for n in 1...1000 {
            let name = n == 1 ? source.lastPathComponent : "\(stem) \(n)" + (ext.isEmpty ? "" : ".\(ext)")
            let target = dir.appendingPathComponent(name)
            guard !fm.fileExists(atPath: target.path) else { continue }
            do { try fm.copyItem(at: source, to: target) } catch { throw .copyFailed }
            return dir.lastPathComponent + "/" + name
        }
        throw .copyFailed
    }

    /// Опись рядом с файлами: та же коллекция, что «Экспорт коллекции» (D-010, v2).
    static func writeManifest(_ data: Data, in folder: URL) -> Bool {
        let dir = folder.appendingPathComponent(root, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dir.appendingPathComponent(manifest), options: .atomic)
            return true
        } catch { return false }
    }
}
