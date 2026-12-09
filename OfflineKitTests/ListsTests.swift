import Foundation
import Testing
import PDFKit
import KitCore
@testable import OfflineKit

@Test(arguments: MediaList.allCases)
func bundledListHasUniqueRowsWithCreatorsWithinGenreQuota(_ list: MediaList) throws {
    let items = list.load()
    #expect(!items.isEmpty)
    let url = try #require(Bundle.main.url(forResource: "genres", withExtension: "json", subdirectory: "lists"))
    let quota = try #require((try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String: Any]])?[list.rawValue]?["quota"] as? Int)
    #expect(Dictionary(grouping: items, by: { $0.genre ?? "" }).values.allSatisfy { $0.count <= quota })   // D-019
    #expect(Set(items.map(\.id)).count == items.count)
    #expect(items.allSatisfy { $0.creator != nil && !$0.title.en.isEmpty && !$0.title.ru.isEmpty && !$0.title.uk.isEmpty })
    let genres = Set(list.genres().map(\.id))
    #expect(!genres.isEmpty)
    #expect(items.allSatisfy { genres.contains($0.genre ?? "") })   // D-019: каждая позиция — в известном жанре
}

@Test func genreGroupsFollowGenreOrderSkipEmptyAndPutOwnLast() {
    func item(_ id: String, _ genre: String?) -> MediaItem {
        MediaItem(id: id, title: Localized(en: id, ru: id, uk: id), genre: genre)
    }
    let t = Localized(en: "", ru: "", uk: "")
    let genres = [ArkGenre(id: "rock", title: t), ArkGenre(id: "metal", title: t), ArkGenre(id: "jazz", title: t)]
    let groups = GenreGroup.grouped([item("a", "jazz"), item("own:x", nil), item("b", "rock"), item("c", "jazz"),
                                     item("d", "gone"), item("own:y", "rock")], genres: genres)
    #expect(groups.map(\.id) == ["rock", "jazz", "own"])
    #expect(groups.map { $0.items.map(\.id) } == [["b"], ["a", "c"], ["own:x", "d", "own:y"]])   // своё — не в жанре каталога
}

@Test func ownItemsMergeByYearAndUndatedGoLast() {
    let base = [MediaItem(id: "a", title: Localized(en: "A", ru: "A", uk: "A"), year: nil),
                MediaItem(id: "b", title: Localized(en: "B", ru: "B", uk: "B"), year: 1900),
                MediaItem(id: "c", title: Localized(en: "C", ru: "C", uk: "C"), year: 2000)]
    let undated = OwnItems.make(id: "own:u", title: "U", creator: "", year: nil)
    let mid = OwnItems.make(id: "own:m", title: "M", creator: " Me ", year: 1950)
    let tie = OwnItems.make(id: "own:t", title: "T", creator: "", year: 2000)
    let merged = OwnItems.merged(base, [undated, mid, tie])
    #expect(merged.map(\.id) == ["a", "b", "own:m", "c", "own:t", "own:u"])
    #expect(mid.creator?.en == "Me")
    #expect(undated.creator == nil)
}

@MainActor @Test func arkPDFPaginatesEveryRowOnceWithCoverAndAdditionsPage() throws {
    let sections = MediaList.allCases.map { (ArkSection.list($0), $0.load()) }
    let chunks = sections.map { ArkPDF.chunks($0.1) }
    for (s, c) in zip(sections, chunks) {
        #expect(c.flatMap(\.items).map(\.id) == s.1.map(\.id))   // ни одна строка не потеряна и не повторена
        #expect(c.map(\.start) == c.indices.map { i in 1 + c[..<i].reduce(0) { $0 + $1.items.count } })
    }
    let doc = try #require(PDFDocument(data: ArkPDF.render(sections, have: [], date: .now)))
    #expect(doc.pageCount == 2 + chunks.reduce(0) { $0 + $1.count })
}

@Test func collectionRoundTripsAndImportAddsWithoutErasing() throws {
    let a = "own:" + UUID().uuidString, b = "own:" + UUID().uuidString, f = "own:" + UUID().uuidString
    let mine = OwnItems.make(id: a, title: "Mine", creator: "", year: 1990)
    let film = OwnItems.make(id: f, title: "Film", creator: "", year: 1990)
    let theirs = OwnItems.make(id: b, title: "Theirs", creator: "X", year: nil)
    let edited = OwnItems.make(id: a, title: "Mine, edited", creator: "", year: 1991)
    let bad = OwnItems.make(id: "own:not-a-uuid", title: "Bad", creator: "", year: nil)
    let stolen = OwnItems.make(id: f, title: "Same id as a film", creator: "", year: nil)
    let file = ArkCollection(own: ["books": [theirs, edited, bad, stolen], "unknown": [theirs]],
                             have: [b, "base1", "nobody"]).encoded()
    let c = try #require(ArkCollection.decode(file))
    let r = c.merged(into: ["books": [mine], "films": [film]], have: ["base2"], known: ["base1", "base2"])
    #expect(r.own["books"]?.map(\.title.en) == ["Mine, edited", "Theirs"])
    #expect(r.own["films"]?.map(\.id) == [f])
    #expect(r.own["unknown"] == nil)
    #expect(r.have == ["base1", "base2", b])
    #expect(r.added == 1 && r.checked == 2 && r.skipped == 2)
    var newer = try #require(ArkCollection.decode(file)); newer.version = 3
    #expect(ArkCollection.decode(newer.encoded()) == nil)
    #expect(ArkCollection.decode(Data(#"{"own":{},"have":[]}"#.utf8)) == nil)
}

@Test func arkCSVQuotesCellsAndMarksHaveAndOwn() throws {
    let base = MediaItem(id: "b", title: Localized(en: "Say \"Hi\", Bob", ru: "Say \"Hi\", Bob", uk: "Say \"Hi\", Bob"), creator: nil, year: 1900)
    let own = OwnItems.make(id: "own:1", title: "Mine", creator: "Me", year: nil)
    let data = ArkCSV.render([(.list(.books), [base, own])], have: ["b"])
    #expect(data.prefix(3) == Data([0xEF, 0xBB, 0xBF]))
    let text = try #require(String(data: data.dropFirst(3), encoding: .utf8))
    let lines = text.components(separatedBy: "\r\n")
    #expect(lines[0] == #""List","Title","Creator","Year","Have","Added by me""#)
    #expect(lines[1] == #""books","Say ""Hi"", Bob","",1900,"yes","""#)
    #expect(lines[2] == #""books","Mine","Me","","","yes""#)
}

@Test func arkCSVNeutralizesFormulas() throws {
    let formula = OwnItems.make(id: "own:2", title: "=HYPERLINK(\"x\")", creator: "@me", year: nil)
    let text = try #require(String(data: ArkCSV.render([(.list(.books), [formula])], have: []).dropFirst(3), encoding: .utf8))
    #expect(text.components(separatedBy: "\r\n")[1] == #""books","'=HYPERLINK(""x"")","'@me","","","yes""#)
}

@Test func collectionV2CarriesChaptersAndHiddenAndStillReadsV1() throws {
    let family = ArkChapter.make("  Family Archive ")
    #expect(family.name == "Family Archive")
    let video = OwnItems.make(id: "own:" + UUID().uuidString, title: "Wedding 1998", creator: "", year: 1998)
    let badChapter = ArkChapter(id: "chapter:nope", name: "Bad")
    let file = ArkCollection(own: [family.id: [video], "chapter:" + UUID().uuidString: [video]], have: [video.id],
                             chapters: [family, badChapter], hidden: ["base1", "nobody"]).encoded()
    let c = try #require(ArkCollection.decode(file))
    #expect(c.version == 2)
    let r = c.merged(into: [:], have: [], known: ["base1"], chapters: [], hidden: [])
    #expect(r.chapters == [family])
    #expect(r.own[family.id] == [video])           // позиции главы приехали
    #expect(r.own.count == 1)                       // позиции неизвестной главы — нет
    #expect(r.hidden == ["base1"])                  // скрыть можно только известную встроенную
    #expect(r.have == [video.id])
    #expect(r.skipped == 1)                         // негодная глава; позиции неизвестных разделов отбрасываются молча, как в v1
    // v1 без глав читается и сливается как раньше.
    let v1 = Data(#"{"format":"digital-ark-collection","version":1,"own":{},"have":["base1"]}"#.utf8)
    let old = try #require(ArkCollection.decode(v1))
    #expect(old.merged(into: [:], have: [], known: ["base1"]).have == ["base1"])
}

@Test func hiddenBuiltInLeavesSectionButOwnStays() {
    let list = MediaList.books, base = list.load()
    let own = OwnItems.make(id: "own:" + UUID().uuidString, title: "Mine", creator: "", year: nil)
    let items = ArkSection.list(list).items(own: [list.rawValue: [own]], hidden: [base[0].id])
    #expect(items.count == base.count)              // одна скрыта, одна своя добавлена
    #expect(!items.contains { $0.id == base[0].id })
    #expect(items.last?.id == own.id)
    #expect(ArkSection.chapter(ArkChapter.make("X")).items(own: [:], hidden: []).isEmpty)
}
