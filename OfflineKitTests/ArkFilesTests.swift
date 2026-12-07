import Foundation
import Testing
@testable import OfflineKit

private func tempDir() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("ark-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

@Test func copyPutsFileInSectionFolderAndAvoidsOverwrite() throws {
    let src = try tempDir(), kit = try tempDir()
    let file = src.appendingPathComponent("Wedding 1998.mov")
    try Data("video".utf8).write(to: file)
    let first = try ArkFiles.copy(file, into: kit, section: "Family/Archive")
    let second = try ArkFiles.copy(file, into: kit, section: "Family/Archive")
    #expect(first == "Family-Archive/Wedding 1998.mov")
    #expect(second == "Family-Archive/Wedding 1998 2.mov")
    let url = try #require(ArkFiles.resolve(second, in: kit))
    #expect(url.path.hasPrefix(kit.appendingPathComponent("Digital Ark").path))
    #expect(try Data(contentsOf: url) == Data("video".utf8))
    #expect(FileManager.default.fileExists(atPath: file.path))   // исходник на месте
}

@Test func unsafePathsAreRejected() {
    for bad in ["../x.mov", "/etc/passwd", "a/../../b", "a/b/c", "a", ".hidden/x", "a/.x", "a//b", ""] {
        #expect(!ArkFiles.isSafe(bad), "\(bad)")
        #expect(ArkFiles.resolve(bad, in: URL(fileURLWithPath: "/tmp")) == nil)
    }
    #expect(ArkFiles.isSafe("Books/Мій щоденник.pdf"))
    #expect(ArkFiles.folderName("  ..:secret ") == "-secret")
    #expect(ArkFiles.folderName("   ") == "Chapter")
}

@Test func collectionImportSkipsItemsWithUnsafeFile() throws {
    let ok = OwnItems.make(id: "own:" + UUID().uuidString, title: "Ok", creator: "", year: nil, file: "Books/a.pdf")
    let evil = OwnItems.make(id: "own:" + UUID().uuidString, title: "Evil", creator: "", year: nil, file: "../../x")
    let c = try #require(ArkCollection.decode(ArkCollection(own: ["books": [ok, evil]], have: []).encoded()))
    let r = c.merged(into: [:], have: [], known: [])
    #expect(r.own["books"] == [ok])
    #expect(r.skipped == 1)
}

@Test func manifestIsWrittenNextToFiles() throws {
    let kit = try tempDir()
    #expect(ArkFiles.writeManifest(Data("{}".utf8), in: kit))
    #expect(FileManager.default.fileExists(atPath: kit.appendingPathComponent("Digital Ark/collection.json").path))
}
