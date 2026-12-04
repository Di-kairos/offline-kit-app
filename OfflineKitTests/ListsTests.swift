import Foundation
import Testing
import PDFKit
import KitCore
@testable import OfflineKit

@Test(arguments: MediaList.allCases)
func bundledListHas50UniqueRowsWithCreators(_ list: MediaList) {
    let items = list.load()
    #expect(items.count == 50)
    #expect(Set(items.map(\.id)).count == items.count)
    #expect(items.allSatisfy { $0.creator != nil && !$0.title.en.isEmpty && !$0.title.ru.isEmpty && !$0.title.uk.isEmpty })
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
    let sections = MediaList.allCases.map { ($0, $0.load()) }
    let chunks = sections.map { ArkPDF.chunks($0.1) }
    for (s, c) in zip(sections, chunks) {
        #expect(c.flatMap(\.items).map(\.id) == s.1.map(\.id))   // ни одна строка не потеряна и не повторена
        #expect(c.map(\.start) == c.indices.map { i in 1 + c[..<i].reduce(0) { $0 + $1.items.count } })
    }
    let doc = try #require(PDFDocument(data: ArkPDF.render(sections, have: [], date: .now)))
    #expect(doc.pageCount == 2 + chunks.reduce(0) { $0 + $1.count })
}
