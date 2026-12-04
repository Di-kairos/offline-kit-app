import Foundation
import Testing
@testable import OfflineKit

@Test(arguments: MediaList.allCases)
func bundledListHas25UniqueRowsWithCreators(_ list: MediaList) {
    let items = list.load()
    #expect(items.count == 25)
    #expect(Set(items.map(\.id)).count == items.count)
    #expect(items.allSatisfy { $0.creator != nil && !$0.title.en.isEmpty && !$0.title.ru.isEmpty && !$0.title.uk.isEmpty })
}
