// «Найти в Apple Music / Spotify» (D-011): только ссылка на поиск, которую система открывает в браузере по нажатию.
// Приложение само в сеть не ходит; запрос — «исполнитель название».
import Foundation

public enum MusicSearch {
    public enum Service: CaseIterable, Sendable {
        case appleMusic, spotify
        public var host: String { self == .appleMusic ? "music.apple.com" : "open.spotify.com" }
    }

    /// Хосты, куда уходит запрос после нажатия (для экрана «Перевір сам»).
    public static let hosts: [String] = Service.allCases.map(\.host)

    // Только незарезервированные символы RFC 3986: пробел, & / ? # + и т. п. кодируются.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// Пустой исполнитель — только название. nil, если искать нечего.
    public static func url(_ service: Service, title: String, creator: String?) -> URL? {
        let words = [creator, title].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let query = words.joined(separator: " ")
        // «.» и «..» браузер схлопывает как сегмент пути — запрос пропал бы.
        guard !query.isEmpty, query != ".", query != "..",
              let q = query.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        switch service {
        case .appleMusic: return URL(string: "https://music.apple.com/search?term=\(q)")
        case .spotify: return URL(string: "https://open.spotify.com/search/\(q)")
        }
    }
}
