import Foundation
import Testing
@testable import KitCore

@Test func musicSearchBuildsBothLinks() {
    #expect(MusicSearch.url(.appleMusic, title: "Kind of Blue", creator: "Miles Davis")?.absoluteString
            == "https://music.apple.com/search?term=Miles%20Davis%20Kind%20of%20Blue")
    #expect(MusicSearch.url(.spotify, title: "Kind of Blue", creator: "Miles Davis")?.absoluteString
            == "https://open.spotify.com/search/Miles%20Davis%20Kind%20of%20Blue")
}

@Test func musicSearchEncodesSpecialCharacters() {
    let s = MusicSearch.url(.spotify, title: "A/B? #1 & 2+3", creator: "AC/DC")!.absoluteString
    #expect(s == "https://open.spotify.com/search/AC%2FDC%20A%2FB%3F%20%231%20%26%202%2B3")
    let a = MusicSearch.url(.appleMusic, title: "a&b=c", creator: nil)!
    #expect(URLComponents(url: a, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "a&b=c")
}

@Test func musicSearchEncodesCyrillicAndEmoji() {
    let s = MusicSearch.url(.appleMusic, title: "Океан 🌊", creator: "Океан Ельзи")!.absoluteString
    #expect(s == "https://music.apple.com/search?term=%D0%9E%D0%BA%D0%B5%D0%B0%D0%BD%20%D0%95%D0%BB%D1%8C%D0%B7%D0%B8%20%D0%9E%D0%BA%D0%B5%D0%B0%D0%BD%20%F0%9F%8C%8A")
}

@Test func musicSearchWithoutCreatorUsesTitleOnly() {
    for c in [nil, "", "  "] as [String?] {
        #expect(MusicSearch.url(.spotify, title: "Thriller", creator: c)?.absoluteString == "https://open.spotify.com/search/Thriller")
    }
    #expect(MusicSearch.url(.spotify, title: " ", creator: nil) == nil)
    for dots in [".", ".."] { #expect(MusicSearch.url(.spotify, title: dots, creator: nil) == nil) }
}
