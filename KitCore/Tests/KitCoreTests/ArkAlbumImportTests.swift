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
        let index = Imp.Index(try catalog())
        for c in cases {
            let name = c["name"] as? String ?? "?"
            let a = try #require(c["album"] as? [String: Any])
            let album = Imp.Album(artist: a["artist"] as! String, title: a["title"] as! String, year: a["year"] as? Int)
            let expect = try #require(c["expect"] as? [String: Any])
            let out = index.match([album])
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

    /// Каждый вариант из поставляемого каталога находит ровно свою позицию: ни опечатки, ни пересечения.
    @Test func shippedAliasesFindTheirOwnItem() throws {
        let items = try catalog()
        let index = Imp.Index(items)
        let withAliases = items.filter { !$0.aliases.isEmpty }
        #expect(withAliases.count >= 20)
        for item in withAliases {
            for alias in item.aliases {
                #expect(index.match([Imp.Album(artist: alias.artist, title: alias.title)]).found == [item.id], "\(item.id): \(alias)")
            }
        }
    }

    @Test func aliasesAreMatchedLikeNames() {
        let item = Imp.CatalogItem(id: "x", creators: ["Umm Kulthum"], titles: ["Enta Omri (You Are My Life)"],
                                   aliases: [Imp.Alias(artist: "Oum Kalthoum", title: "Enta Omri")], year: 1964, yearIsAlbum: true)
        let index = Imp.Index([item])
        #expect(index.match([Imp.Album(artist: "Umm Kulthum", title: "Enta Omri")]).found.isEmpty)
        #expect(index.match([Imp.Album(artist: "oum kalthoum", title: "Enta Omri!")]).found == ["x"])
        #expect(index.match([Imp.Album(artist: "Umm Kulthum", title: "Enta Omri (You Are My Life)")]).found == ["x"])
    }

    @Test func cyrillicLettersKeepTheirMarks() {
        #expect(Imp.stripLatinMarks("café") == "cafe")
        #expect(Imp.stripLatinMarks("a×\u{301}") == "a×\u{301}".precomposedStringWithCanonicalMapping)
        #expect(Imp.stripLatinMarks("\u{251}\u{301}") == "\u{251}")
        #expect(Imp.stripLatinMarks("\u{1D2B}\u{301}") == "\u{1D2B}\u{301}")   // кириллица из фонетических расширений   // ɑ — латиница вне Latin-1/Extended-A/B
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
        // Повтор ключа: буквальный и через JSON-экранирование.
        #expect(throws: Imp.ParseError.duplicateKey) { try Imp.parse(doc(#"{"artist":"a","artist":"b","title":"t"}"#)) }
        #expect(throws: Imp.ParseError.duplicateKey) { try Imp.parse(doc(#"{"artist":"a","\u0061rtist":"b","title":"t"}"#)) }
        #expect(throws: Imp.ParseError.notAlbumList) {
            try Imp.parse(Data(#"{"format":"ark-album-list","version":true,"albums":[]}"#.utf8))
        }
        // Строки, похожие на структуру, — не структура.
        let tricky = try Imp.parse(doc(#"{"artist":"{[\"x\"]}","title":"a,b","year":3000},{"title":"t"},{"artist":"\#(String(repeating: "x", count: 301))","title":"t"},7"#))
        #expect(tricky.albums == [Imp.Album(artist: #"{["x"]}"#, title: "a,b")])
        #expect(tricky.unreadable == 3)
        // Пустые после обрезки поля — «не прочитано», а не «нет в ковчезі».
        #expect(try Imp.parse(doc(#"{"artist":"  ","title":"t"}"#)).unreadable == 1)
        // BOM, NUL (UTF-16 угадала бы Foundation), мусор после корня, большой вложенный массив.
        let ok = doc(one)
        #expect(throws: Imp.ParseError.notUTF8) { try Imp.parse(Data([0xEF, 0xBB, 0xBF]) + ok) }
        #expect(throws: Imp.ParseError.notUTF8) { try Imp.parse(Data(String(decoding: ok, as: UTF8.self).utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })) }
        #expect(throws: Imp.ParseError.notJSON) { try Imp.parse(ok + Data(#"{"format":"x"}"#.utf8)) }
        let big = "[" + Array(repeating: "1", count: Imp.maxAlbums + 1).joined(separator: ",") + "]"
        // Огромное неизвестное поле — «не список», не «понад 20 000 альбомів».
        #expect(throws: Imp.ParseError.notAlbumList) { try Imp.parse(doc(#"{"artist":"a","title":"t","x":\#(big)}"#)) }
        #expect(throws: Imp.ParseError.notAlbumList) {
            try Imp.parse(Data(#"{"format":"ark-album-list","version":1,"albums":[],"other":\#(big)}"#.utf8))
        }
    }
}
