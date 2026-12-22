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

@MainActor @Test func arkPDFPaginatesEveryRowOnceByGenreWithCoverContentsAndAdditionsPage() throws {
    let sections = MediaList.allCases.map { (ArkSection.list($0), $0.load()) }
    let chunks = sections.map { ArkPDF.chunks(ArkPDF.rows($0.0, $0.1, have: [])) }
    var flags: [Bool] = [], starts: [(String, Int)] = [], body = 0   // жанр → страница от начала разделов
    for (s, c) in zip(sections, chunks) {
        guard case .list(let list) = s.0 else { continue }
        let groups = GenreGroup.grouped(s.1, genres: list.genres())
        var ids: [String] = [], numbers: [[Int]] = [], open: ArkPDF.Shelf?
        for (n, chunk) in c.enumerated() {
            if case .item = chunk.rows[0] { #expect(chunk.continued == open) } else { #expect(chunk.continued == nil) }
            for row in chunk.rows {
                switch row {
                case .header(let shelf):
                    numbers.append([]); open = shelf
                    starts.append((ArkPDF.groupTitleString(shelf), body + n))
                case .item(let item, let number): ids.append(item.id); numbers[numbers.count - 1].append(number)
                }
            }
            if case .header = chunk.rows.last { Issue.record("genre heading left alone at the bottom of a page") }
            #expect(chunk.rows.map(ArkPDF.height).reduce(0, +)
                    <= ArkPDF.contentHeight - (n == 0 ? ArkPDF.headerHeight : ArkPDF.continuedHeight))
        }
        #expect(ids == groups.flatMap { $0.items.map(\.id) })   // ни одна строка не потеряна и не повторена
        #expect(numbers == groups.map { Array(1...$0.items.count) })   // номера от 1 в каждом жанре, как на экране
        flags += [false] + groups.map { _ in true }
        body += c.count
    }
    let doc = try #require(PDFDocument(data: ArkPDF.render(sections, have: [], date: .now)))
    let front = 1 + ArkPDF.contentsRanges(flags + [false]).count
    #expect(doc.pageCount == front + chunks.reduce(0) { $0 + $1.count } + 1)
    // Подзаголовок каждого жанра стоит на странице, которую считает раскладка…
    #expect(starts.count == 59)
    let pages = starts.map { front + $0.1 + 1 }
    for (title, page) in zip(starts.map(\.0), pages) { #expect(doc.page(at: page - 1)?.string?.contains(title) == true) }
    // …и содержание печатает именно эти номера: жанры, первая страница каждого раздела, «Наши дополнения».
    // PDFKit склеивает строки содержания как придётся, поэтому сверяем набор номеров, а не пары «название — номер».
    let toc = (1..<front).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n").components(separatedBy: "\n")
    let printed = toc.filter { !$0.contains(" / ") }.compactMap { $0.split(separator: " ").last.flatMap { Int($0) } }
    var first: [Int] = [], offset = 0
    for c in chunks { first.append(front + offset + 1); offset += c.count }
    #expect(printed.sorted() == (pages + first + [doc.pageCount]).sorted())
}

@Test func arkPDFContentsNeverLeavesASectionTitleAtTheBottomOfAPage() {
    let per = ArkPDF.contentsPerPage
    // Заголовок раздела выпал бы последней строкой первой страницы — уходит на вторую вместе с жанрами.
    let split = ArkPDF.contentsRanges([false] + Array(repeating: true, count: per - 2) + [false, true, true])
    #expect(split == [0..<(per - 1), (per - 1)..<(per + 2)])
    // Раздел без жанров («Наши дополнения», своя глава) внизу страницы остаётся: тащить за ним нечего.
    #expect(ArkPDF.contentsRanges(Array(repeating: true, count: per - 1) + [false, false]) == [0..<per, per..<(per + 1)])
    #expect(ArkPDF.contentsRanges(Array(repeating: true, count: per)) == [0..<per])
}

@MainActor @Test func arkPDFMovesASectionTitleOffTheLastContentsLine() throws {
    // Два самых «жанровых» раздела + пустые главы до строки per − 1: заголовок третьего раздела выпал бы
    // последней строкой первой страницы содержания. Ещё главы — чтобы строк было ровно две страницы:
    // без переноса содержание заняло бы 2 страницы, с переносом — 3.
    let per = ArkPDF.contentsPerPage
    let lists = MediaList.allCases.map { (ArkSection.list($0), $0.load()) }
        .sorted { $0.0.genreLines(have: $0.1) > $1.0.genreLines(have: $1.1) }
    let lines = lists.map { 1 + $0.0.genreLines(have: $0.1) }
    let pad = per - 1 - lines[0] - lines[1]
    let tail = 2 * per - 1 - (per - 1) - lines[2...].reduce(0, +)
    try #require(pad >= 0 && tail >= 0)
    func chapters(_ n: Int) -> [(ArkSection, [MediaItem])] { (0..<n).map { (.chapter(ArkChapter.make("C\($0)")), []) } }
    let sections = Array(lists[..<2]) + chapters(pad) + Array(lists[2...]) + chapters(tail)
    let body = sections.reduce(0) { $0 + ArkPDF.chunks(ArkPDF.rows($1.0, $1.1, have: [])).count }
    let doc = try #require(PDFDocument(data: ArkPDF.render(sections, have: [], date: .now)))
    #expect(doc.pageCount == 1 + 3 + body + 1)
    // Сам перенос: на первой странице содержания на строку меньше, заголовок ушёл на вторую (счёт по номерам справа).
    func printed(_ page: Int) -> Int {
        (doc.page(at: page)?.string ?? "").components(separatedBy: "\n").filter { !$0.contains(" / ") }
            .filter { Int($0.split(separator: " ").last ?? "") != nil }.count
    }
    let counts: [Int] = [printed(1), printed(2), printed(3)], expected: [Int] = [per - 1, per, 1]
    #expect(counts == expected)
    // Номер в содержании ведёт на страницу раздела: первый жанр перенесённого раздела стоит там, где обещано.
    let before = sections[..<(2 + pad)].reduce(0) { $0 + ArkPDF.chunks(ArkPDF.rows($1.0, $1.1, have: [])).count }
    guard case .header(let shelf)? = ArkPDF.rows(lists[2].0, lists[2].1, have: []).first else { Issue.record("no genre"); return }
    #expect(doc.page(at: 4 + before)?.string?.contains(ArkPDF.groupTitleString(shelf)) == true)
}

private extension ArkSection {
    func genreLines(have items: [MediaItem]) -> Int {
        ArkPDF.rows(self, items, have: []).filter { if case .header = $0 { true } else { false } }.count
    }
}

@Test func arkCSVNeutralizesACellThatStartsWithALineBreak() throws {
    let items = ["\n=1+1", "\r\n=1+1"].enumerated().map { OwnItems.make(id: "own:\($0)", title: $1, creator: "", year: nil) }
    let text = try #require(String(data: ArkCSV.render([(.list(.books), items)], have: []).dropFirst(3), encoding: .utf8))
    #expect(text.contains(#""'"# + "\n=1+1\"") && text.contains(#""'"# + "\r\n=1+1\""))
}

@MainActor @Test func arkPDFKeepsAChapterFlatAndSurvivesAnEmptyOne() throws {
    let chapter = ArkSection.chapter(ArkChapter.make("Family"))
    let items = (1...3).map { OwnItems.make(id: "own:\($0)", title: "T\($0)", creator: "", year: nil) }
    let rows = ArkPDF.rows(chapter, items, have: [])
    #expect(rows.count == 3)   // без подзаголовков
    #expect(ArkPDF.chunks(rows).count == 1 && ArkPDF.chunks([]).count == 1)
    let doc = try #require(PDFDocument(data: ArkPDF.render([(chapter, [])], have: [], date: .now)))
    #expect(doc.pageCount == 4)   // обложка, содержание, пустая глава, «Наши дополнения»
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
    #expect(lines[0] == #""List","Genre","Title","Creator","Year","Have","Added by me""#)
    #expect(lines[1] == #""books","","Say ""Hi"", Bob","",1900,"yes","""#)
    #expect(lines[2] == #""books","","Mine","Me","","","yes""#)
}

@Test func arkCSVNamesTheGenreAndFollowsGenreOrder() throws {
    let items = MediaList.music.load()
    let text = try #require(String(data: ArkCSV.render([(.list(.music), items)], have: []).dropFirst(3), encoding: .utf8))
    let rows = text.components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }
    let groups = GenreGroup.grouped(items, genres: MediaList.music.genres())
    #expect(rows.count == items.count)
    let expected = groups.flatMap { g in
        g.items.map { "\"music\",\"" + (g.genre?.title.current ?? "") + "\",\"" + $0.title.current.replacingOccurrences(of: "\"", with: "\"\"") + "\"," }
    }
    #expect(zip(rows, expected).allSatisfy { $0.hasPrefix($1) })
}

@Test func arkCSVNeutralizesFormulas() throws {
    let formula = OwnItems.make(id: "own:2", title: "=HYPERLINK(\"x\")", creator: "@me", year: nil)
    let text = try #require(String(data: ArkCSV.render([(.list(.books), [formula])], have: []).dropFirst(3), encoding: .utf8))
    #expect(text.components(separatedBy: "\r\n")[1] == #""books","","'=HYPERLINK(""x"")","'@me","","","yes""#)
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
