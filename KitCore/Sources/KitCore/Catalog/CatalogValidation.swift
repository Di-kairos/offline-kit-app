// Разбор и проверка смысла каталога (SPEC §5). Любое нарушение отвергает каталог целиком.
import Foundation

/// Предел числа записей (models + kiwix) — защита от раздутого или подменённого файла.
public let maxCatalogEntries = 500
/// Предел размера одной записи каталога — 1 ПБ.
public let maxCatalogSize: Bytes = 1 << 50

/// Только чтобы прочитать версию до полного разбора: каталог новой версии может не лечь в наши типы.
private struct SchemaProbe: Decodable { var schemaVersion: Int }

/// Лицензия с запретом коммерческого использования (CC BY-NC…, «non-commercial»). SPEC §5, D-002.
func isNonCommercial(_ license: String) -> Bool {
    let l = license.lowercased()
    return l.contains("-nc") || l.contains(" nc") || l.contains("noncommercial") || l.contains("non-commercial")
        || l.contains("non commercial")
}

public func validate(_ data: Data) throws(CatalogError) -> Catalog {
    let decoder = JSONDecoder()
    let catalog: Catalog
    do {
        let probe = try decoder.decode(SchemaProbe.self, from: data)
        guard probe.schemaVersion <= supportedCatalogSchemaVersion else {
            throw CatalogError.unsupportedSchema(found: probe.schemaVersion)
        }
        catalog = try decoder.decode(Catalog.self, from: data)   // неизвестный runtime/flavour/category падает здесь
    } catch let e as CatalogError {
        throw e
    } catch {
        throw .malformed(String(describing: error))
    }

    let count = catalog.models.count + catalog.kiwix.count
    guard count <= maxCatalogEntries else { throw .tooManyEntries(count) }

    var seen = Set<String>()
    for id in catalog.models.map(\.id) { guard seen.insert("model:" + id).inserted else { throw .duplicateID(id) } }
    for id in catalog.kiwix.map(\.id) { guard seen.insert("kiwix:" + id).inserted else { throw .duplicateID(id) } }

    for m in catalog.models {
        guard m.sizeBytes > 0, m.minMemoryBytes > 0 else { throw .nonPositiveSize(id: m.id) }
        // Пределы, при которых суммы по всему каталогу не переполняют Int64 (500 × 1 ПБ < 2^63).
        guard m.sizeBytes <= maxCatalogSize, m.minMemoryBytes <= maxCatalogSize, (-1_000_000...1_000_000).contains(m.rank) else {
            throw .malformed("out of range: \(m.id)")
        }
        guard NetworkPolicy.isAllowedUserLink(m.hfURL) else { throw .linkNotAllowed(m.hfURL.absoluteString) }
        guard !isNonCommercial(m.license) else { throw .disallowedLicense(id: m.id) }
    }
    for k in catalog.kiwix {
        guard k.snapshotSizeBytes > 0 else { throw .nonPositiveSize(id: k.id) }
        guard k.snapshotSizeBytes <= maxCatalogSize, (-1_000_000...1_000_000).contains(k.priority) else { throw .malformed("out of range: \(k.id)") }
        guard !isNonCommercial(k.license) else { throw .disallowedLicense(id: k.id) }
    }
    return catalog
}
