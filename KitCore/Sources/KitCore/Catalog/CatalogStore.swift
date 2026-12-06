// Загрузка каталога: сеть → проверка → last-good → встроенный (SPEC §5). Не бросает.
import Foundation

public struct CatalogStore: CatalogLoading {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    let fetch: Fetch
    let url: URL
    let lastGoodFile: URL
    let builtIn: Data

    /// - Parameters:
    ///   - directory: папка для last-good (в приложении — Application Support; в тестах — временная).
    ///   - builtIn: `catalog.json` из бандла.
    public init(directory: URL, builtIn: Data, url: URL = NetworkPolicy.catalogURL,
                fetch: @escaping Fetch = CatalogStore.urlSessionFetch) {
        self.fetch = fetch
        self.url = url
        self.lastGoodFile = directory.appendingPathComponent("catalog-last-good.json")
        self.builtIn = builtIn
    }

    /// Продакшн-сеть: сессия метаданных, только статус 200.
    public static let urlSessionFetch: Fetch = { url in
        let (data, h) = try await NetworkPolicy.fetchMetadata(url)
        guard h.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    public func load() async -> (Catalog, CatalogSource) {
        if let data = try? await fetch(url), let catalog = try? validate(data) {
            // Перезаписываем только проверенное. Не сохранилось — не беда, каталог всё равно годен.
            try? FileManager.default.createDirectory(at: lastGoodFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: lastGoodFile, options: .atomic)
            return (catalog, .remote)
        }
        return cached()
    }

    /// Без сети, сразу: last-good → встроенный. Экраны не ждут сеть (запрос каталога может висеть до таймаута).
    public func cached() -> (Catalog, CatalogSource) {
        if let data = try? Data(contentsOf: lastGoodFile), let catalog = try? validate(data) {
            return (catalog, .lastGood)
        }
        // Встроенный сломан — ошибка сборки; не роняем приложение, отдаём пустой каталог.
        let empty = Catalog(schemaVersion: supportedCatalogSchemaVersion, models: [], kiwix: [])
        return ((try? validate(builtIn)) ?? empty, .builtIn)
    }
}
