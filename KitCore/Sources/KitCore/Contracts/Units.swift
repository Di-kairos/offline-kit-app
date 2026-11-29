// Контракт: единицы. Владелец — ведущий. Все размеры внутри — целые байты (SPEC §4).
import Foundation

/// Размер в байтах. Нигде внутри не используем Double и ГБ.
public typealias Bytes = Int64

public extension Bytes {
    /// Десятичный гигабайт, как в Finder (10^9).
    static let gigabyte: Bytes = 1_000_000_000
}

/// Строка для экрана: десятичные ГБ, как в Finder. Единственное место перевода байтов в текст.
public func formatBytes(_ b: Bytes) -> String {
    ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
}
