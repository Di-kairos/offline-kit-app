// Pack 1b: проверка смысла каталога и цепочка remote → lastGood → builtIn.
import Foundation
import Testing
@testable import KitCore

private func fixture() throws -> String {
    let url = try #require(Bundle.module.url(forResource: "valid-min", withExtension: "json", subdirectory: "Fixtures/catalog"))
    return try String(contentsOf: url, encoding: .utf8)
}

/// Валидный каталог с одной подменой текста.
private func patched(_ from: String, _ to: String) throws -> Data {
    let s = try fixture()
    #expect(s.contains(from), "в фикстуре нет \(from)")
    return Data(s.replacingOccurrences(of: from, with: to).utf8)
}

private func expectError(_ data: Data, _ expected: CatalogError) {
    do { _ = try validate(data); Issue.record("ожидали \(expected)") } catch { #expect(error == expected) }
}

private func expectMalformed(_ data: Data) {
    do { _ = try validate(data); Issue.record("ожидали malformed") }
    catch { if case .malformed = error {} else { Issue.record("\(error)") } }
}

@Test func validFixtureParses() throws {
    let c = try validate(Data(try fixture().utf8))
    #expect(c.models.count == 1 && c.kiwix.count == 1 && c.models[0].tested == nil)
}

@Test func brokenJSONIsMalformed() {
    expectMalformed(Data("{ nope".utf8))
}

@Test func unknownRuntimeIsMalformed() throws {
    expectMalformed(try patched("\"lmstudio\"", "\"ollama\""))
}

@Test func newerSchemaIsRejectedEvenIfShapeChanged() throws {
    expectError(try patched("\"schemaVersion\": 1", "\"schemaVersion\": 2"), .unsupportedSchema(found: 2))
    expectError(Data(#"{"schemaVersion": 2, "models": 5}"#.utf8), .unsupportedSchema(found: 2))
}

@Test func duplicateIDs() throws {
    let s = try fixture()
    func doubled(from: String, to: String) throws -> Data {
        let a = try #require(s.range(of: from)?.lowerBound)
        let b = try #require(s.range(of: to)?.upperBound)
        let one = String(s[a..<b])
        return Data(s.replacingOccurrences(of: one, with: one + "," + one).utf8)
    }
    expectError(try doubled(from: "{\"id\": \"m1\"", to: "\"tested\": null}"), .duplicateID("m1"))
    expectError(try doubled(from: "{\"name\": \"wikipedia_ru_medicine\"", to: "\"snapshotSizeBytes\": 320864256}"),
                .duplicateID("wikipedia_ru_medicine/maxi"))
}

@Test func nonPositiveSizes() throws {
    expectError(try patched("\"sizeBytes\": 7000000000", "\"sizeBytes\": 0"), .nonPositiveSize(id: "m1"))
    expectError(try patched("\"minMemoryBytes\": 16000000000", "\"minMemoryBytes\": -1"), .nonPositiveSize(id: "m1"))
    expectError(try patched("\"snapshotSizeBytes\": 320864256", "\"snapshotSizeBytes\": 0"),
                .nonPositiveSize(id: "wikipedia_ru_medicine/maxi"))
}

@Test func linkOutsideWhitelist() throws {
    expectError(try patched("https://huggingface.co/a/b", "https://evil.example/a/b"), .linkNotAllowed("https://evil.example/a/b"))
    expectError(try patched("https://huggingface.co/a/b", "http://huggingface.co/a/b"), .linkNotAllowed("http://huggingface.co/a/b"))
}

@Test func nonCommercialLicense() throws {
    expectError(try patched("CC BY-SA 4.0", "CC BY-NC-SA 4.0"), .disallowedLicense(id: "wikipedia_ru_medicine/maxi"))
    expectError(try patched("Apache-2.0", "CC BY-NC 4.0"), .disallowedLicense(id: "m1"))
    #expect(!isNonCommercial("CC BY-SA 4.0") && !isNonCommercial("Public domain (US)") && !isNonCommercial("Apache-2.0"))
}

@Test func tooManyEntries() throws {
    let c = try validate(Data(try fixture().utf8))
    let kiwix = (0...maxCatalogEntries).map { i -> KiwixEntry in
        var k = c.kiwix[0]; k.name = "n\(i)"; return k
    }
    let big = try JSONEncoder().encode(Catalog(schemaVersion: 1, models: [], kiwix: kiwix))
    expectError(big, .tooManyEntries(maxCatalogEntries + 1))
}

// MARK: - Store

private struct Boom: Error {}

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("catalog-test-\(UUID().uuidString)")
}

@Test func storeFallbackChain() async throws {
    let good = Data(try fixture().utf8)
    let builtIn = try patched("\"id\": \"m1\"", "\"id\": \"built\"")
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let lastGood = dir.appendingPathComponent("catalog-last-good.json")

    // Нет сети, нет last-good → встроенный.
    var store = CatalogStore(directory: dir, builtIn: builtIn) { _ in throw Boom() }
    var (c, src) = await store.load()
    #expect(src == .builtIn && c.models[0].id == "built")

    // Сеть дала валидное → remote, сохранено.
    store = CatalogStore(directory: dir, builtIn: builtIn) { _ in good }
    (c, src) = await store.load()
    #expect(src == .remote && c.models[0].id == "m1")

    // Сеть упала → last-good.
    store = CatalogStore(directory: dir, builtIn: builtIn) { _ in throw Boom() }
    (c, src) = await store.load()
    #expect(src == .lastGood && c.models[0].id == "m1")

    // Сеть дала мусор / каталог новой версии → тоже last-good, файл не тронут.
    for bad in [Data("junk".utf8), try patched("\"schemaVersion\": 1", "\"schemaVersion\": 2")] {
        store = CatalogStore(directory: dir, builtIn: builtIn) { _ in bad }
        (c, src) = await store.load()
        #expect(src == .lastGood && c.models[0].id == "m1")
    }
    #expect(try Data(contentsOf: lastGood) == good)

    // Повреждённый last-good → встроенный.
    try Data("junk".utf8).write(to: lastGood)
    store = CatalogStore(directory: dir, builtIn: builtIn) { _ in throw Boom() }
    (c, src) = await store.load()
    #expect(src == .builtIn)
}

@Test func lastGoodOverwrittenOnlyByValid() async throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let v1 = Data(try fixture().utf8)
    let v2 = try patched("\"id\": \"m1\"", "\"id\": \"m2\"")
    let file = dir.appendingPathComponent("catalog-last-good.json")
    _ = await CatalogStore(directory: dir, builtIn: v1) { _ in v1 }.load()
    _ = await CatalogStore(directory: dir, builtIn: v1) { _ in v2 }.load()
    #expect(try Data(contentsOf: file) == v2)
}

// MARK: - Настоящий каталог

@Test func shippedCatalogIsValid() throws {
    // CatalogTests.swift → KitCoreTests → Tests → KitCore → корень репо
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    let c = try validate(try Data(contentsOf: root.appendingPathComponent("catalog/catalog.json")))
    #expect(c.models.count == 4 && c.models.allSatisfy { $0.tested == nil && !$0.gated })
    #expect(!c.kiwix.isEmpty)
}

@Test func extremeRankIsRejectedBeforePlannerSeesIt() throws {
    expectMalformed(try patched("\"rank\": 1", "\"rank\": \(Int.min)"))
}
