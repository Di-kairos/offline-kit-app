// Импорт из Rubis (ark-hub D-006, «Связка 2»): общий cases.json контракта + живой каталог lists/*.json.
import Foundation
import Testing
@testable import KitCore

private typealias Imp = ArkAlbumImport

private func contract(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "ark-album-list.v1.\(name)", withExtension: "json",
                                             subdirectory: "Fixtures/ark-album-list"))
    return try Data(contentsOf: url)
}

/// Встроенные списки приложения — тот же файл, что уходит в бандл.
private func catalog(aliases: [String: [Imp.Alias]] = [:]) throws -> [Imp.CatalogItem] {
    struct L: Decodable { var en: String, ru: String, uk: String }
    struct Item: Decodable { var id: String, title: L, creator: L?, year: Int?, aliases: [Imp.Alias]? }
    let lists = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("catalog/lists")
    return try ["music", "classical"].flatMap { list in
        try JSONDecoder().decode([Item].self, from: Data(contentsOf: lists.appendingPathComponent("\(list).json"))).map { i in
            Imp.CatalogItem(id: i.id, creators: i.creator.map { [$0.en, $0.uk, $0.ru] } ?? [],
                            titles: [i.title.en, i.title.uk, i.title.ru],
                            aliases: (i.aliases ?? []) + (aliases[i.id] ?? []), year: i.year, yearIsAlbum: list == "music")
        }
    }
}

private func doc(_ albums: String) -> Data { Data(#"{"format":"ark-album-list","version":1,"albums":[\#(albums)]}"#.utf8) }

struct ArkAlbumImportTests {
    @Test func sharedMatchCases() throws {
        let root = try #require(try JSONSerialization.jsonObject(with: contract("cases")) as? [String: Any])
        let cases = try #require(root["match"] as? [[String: Any]])
        let plain = Imp.Index(try catalog())
        let enta = Imp.Alias(artist: "Umm Kulthum", title: "Enta Omri")
        let withAlias = Imp.Index(try catalog(aliases: ["ark:enta-omri": [enta]]))
        for c in cases {
            let name = c["name"] as? String ?? "?"
            let a = try #require(c["album"] as? [String: Any])
            let album = Imp.Album(artist: a["artist"] as! String, title: a["title"] as! String, year: a["year"] as? Int)
            let expect = try #require(c["expect"] as? [String: Any])
            if expect["requiresAlias"] as? Bool == true {
                #expect(plain.match([album]).found.isEmpty, "\(name): без alias не находится")
            }
            let out = (expect["requiresAlias"] as? Bool == true ? withAlias : plain).match([album])
            if let found = expect["found"] as? [String] {
                #expect(out.found == found, "\(name)")
            } else {
                #expect(out.found.isEmpty && out.choices.isEmpty && out.missing == [album], "\(name)")
            }
        }
    }

    @Test func sharedRejectCasesAndExample() throws {
        let root = try #require(try JSONSerialization.jsonObject(with: contract("cases")) as? [String: Any])
        for c in try #require(root["reject"] as? [[String: Any]]) {
            #expect(throws: Imp.ParseError.self, "\(c["name"] ?? "?")") { try Imp.parse(Data((c["json"] as! String).utf8)) }
        }
        let parsed = try Imp.parse(contract("example"))
        #expect(parsed.unreadable == 0)
        #expect(parsed.albums.contains(Imp.Album(artist: "Miles Davis", title: "Kind of Blue", year: 1959)))
        #expect(Imp.Index(try catalog()).match(parsed.albums).found.contains("Q283221"))
    }

    @Test func localizedTagsFindTheSameItem() throws {
        let index = Imp.Index(try catalog())
        for artist in ["Майлз Девіс", "Майлз Дэвис", "MILES DAVIS"] {
            #expect(index.match([Imp.Album(artist: artist, title: "Kind of Blue")]).found == ["Q283221"], "\(artist)")
        }
        // Второй проход снимает латинскую диакритику с обеих сторон.
        let condor = Imp.Album(artist: "Daniel Alomia Robles, Peru", title: "El Condor Pasa")
        #expect(index.match([condor]).found == ["ark:el-condor-pasa"])
    }

    @Test func cyrillicLettersKeepTheirMarks() {
        #expect(Imp.stripLatinMarks("café") == "cafe")
        #expect(Imp.stripLatinMarks("чайковський їжак") == "чайковський їжак")
        let index = Imp.Index([Imp.CatalogItem(id: "x", creators: ["Чайковський"], titles: ["Лебедине озеро"], year: nil, yearIsAlbum: false)])
        #expect(index.match([Imp.Album(artist: "Чаиковськии", title: "Лебедине озеро")]).found.isEmpty)
        #expect(index.match([Imp.Album(artist: "чайковський", title: "Лебедине Озеро.")]).found == ["x"])
    }

    @Test func candidatesYearAndRepeats() {
        let index = Imp.Index([
            Imp.CatalogItem(id: "a", creators: ["The Band"], titles: ["Live"], year: 1970, yearIsAlbum: true),
            Imp.CatalogItem(id: "b", creators: ["Band"], titles: ["Live"], year: 1980, yearIsAlbum: true),
            Imp.CatalogItem(id: "c", creators: ["Bach"], titles: ["Mass"], year: 1724, yearIsAlbum: false),
            Imp.CatalogItem(id: "d", creators: ["Bach"], titles: ["Mass"], year: 1733, yearIsAlbum: false),
        ])
        let out = index.match([
            Imp.Album(artist: "Band", title: "Live"),                // два кандидата → выбрать
            Imp.Album(artist: "the band", title: "live", year: 1970), // год альбома решает
            Imp.Album(artist: "Band", title: "Live", year: 1970),    // повтор id — один раз
            Imp.Album(artist: "Band", title: "Live", year: 1999),    // год никого не выделил
            Imp.Album(artist: "Bach", title: "Mass", year: 1724),    // у классики год не решает
        ])
        #expect(out.found == ["a"])
        #expect(out.choices.map(\.ids) == [["a", "b"], ["c", "d"]])
        #expect(out.missing.isEmpty)
    }

    @Test func fileLimits() throws {
        #expect(throws: Imp.ParseError.tooLarge) { try Imp.parse(Data(count: Imp.maxFileBytes + 1)) }
        #expect(throws: Imp.ParseError.notUTF8) { try Imp.parse(Data([0x7B, 0xFF, 0x7D])) }
        let one = #"{"artist":"a","title":"t"}"#
        #expect(throws: Imp.ParseError.tooManyAlbums) {
            try Imp.parse(doc(Array(repeating: one, count: Imp.maxAlbums + 1).joined(separator: ",")))
        }
        #expect(try Imp.parse(doc(Array(repeating: one, count: Imp.maxAlbums).joined(separator: ","))).albums.count == Imp.maxAlbums)
        // Повтор ключа через экранирование — тот же ключ.
        #expect(throws: Imp.ParseError.duplicateKey) { try Imp.parse(doc(#"{"artist":"a","artist":"b","title":"t"}"#)) }
        #expect(throws: Imp.ParseError.notAlbumList) {
            try Imp.parse(Data(#"{"format":"ark-album-list","version":true,"albums":[]}"#.utf8))
        }
        // Строки, похожие на структуру, — не структура.
        let tricky = try Imp.parse(doc(#"{"artist":"{[\"x\"]}","title":"a,b","year":3000},{"title":"t"},{"artist":"\#(String(repeating: "x", count: 301))","title":"t"},7"#))
        #expect(tricky.albums == [Imp.Album(artist: #"{["x"]}"#, title: "a,b")])
        #expect(tricky.unreadable == 3)
    }
}
