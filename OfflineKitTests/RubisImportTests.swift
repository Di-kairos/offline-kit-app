import Foundation
import Testing
import KitCore
@testable import OfflineKit

/// Импорт из Rubis (ark-hub D-006): индекс собран из бандла, читается только обычный файл.
@Test func rubisImportUsesBundledListsAndRegularFilesOnly() throws {
    let file = #"{"format":"ark-album-list","version":1,"albums":[{"artist":"Майлз Девіс","title":"Kind of Blue"},{"artist":"x","title":"y"}]}"#
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("Rubis albums.ark.json")
    try Data(file.utf8).write(to: url)
    #expect(RubisImport.read(dir) == nil)
    let data = try #require(RubisImport.read(url))
    guard case .success(let p) = RubisImport.evaluate(data) else { Issue.record("файл не принят"); return }
    #expect(p.outcome.found == ["Q283221"])
    #expect(p.outcome.missing.map(\.artist) == ["x"])
    #expect(RubisImport.items["Q283221"] != nil)
}

@Test func rubisChoicesDropSettledVariantsOnly() {
    let a = ArkAlbumImport.Album(artist: "x", title: "y")
    let o = ArkAlbumImport.Outcome(found: ["b"], choices: [.init(album: a, ids: ["a", "b", "c"]), .init(album: a, ids: ["b", "d"]),
                                                           .init(album: a, ids: ["b", "h"])], missing: [])
    #expect(RubisImport.openChoices(o, have: ["h"]).map(\.ids) == [["a", "c"], ["d"]])
}
