import Foundation

/// Импорт списка альбомов из Rubis — контракт `ark-album-list` v1 (ark-hub D-006, «Связка 2»).
///
/// Файл приходит снаружи: id из него не принимаются никогда, только artist/title/year. Сопоставление
/// точное, в два прохода, без нечёткого поиска. Ничего не пишет — решает экран предпросмотра.
public enum ArkAlbumImport {
    public static let maxFileBytes = 8_388_608
    public static let maxAlbums = 20_000
    public static let maxDepth = 4
    public static let maxStringLength = 300
    public static let years = 1000...2100

    public struct Album: Equatable, Hashable, Sendable {
        public var artist: String, title: String, year: Int?
        public init(artist: String, title: String, year: Int? = nil) {
            self.artist = artist; self.title = title; self.year = year
        }
    }

    public struct Parsed: Equatable, Sendable {
        public var albums: [Album]
        /// Элементы без непустых строковых artist/title или длиннее предела: файл принят, они — нет.
        public var unreadable: Int
    }

    public enum ParseError: Error, Equatable, Sendable {
        case tooLarge, notUTF8, notJSON, duplicateKey, tooDeep, notAlbumList, tooManyAlbums
    }

    /// Разбор целиком; любой отказ уровня файла — ошибка, файл не принимается частично.
    public static func parse(_ data: Data) throws(ParseError) -> Parsed {
        guard data.count <= maxFileBytes else { throw .tooLarge }
        // NUL и BOM — отказ: иначе Foundation сама угадает UTF-16/32, и сканер повторов ключей
        // проверил бы не те символы, что потом разберёт JSONSerialization.
        guard String(data: data, encoding: .utf8) != nil, !data.contains(0), !data.starts(with: [0xEF, 0xBB, 0xBF])
        else { throw .notUTF8 }
        try JSONShape.check(Array(data), maxDepth: maxDepth)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            root["format"] as? String == "ark-album-list",
            let version = root["version"] as? NSNumber, !isBool(version), version == 1,
            let items = root["albums"] as? [Any]
        else { throw .notAlbumList }
        guard items.count <= maxAlbums else { throw .tooManyAlbums }
        var albums: [Album] = [], unreadable = 0
        for item in items {
            guard let o = item as? [String: Any], let artist = field(o["artist"]), let title = field(o["title"]) else {
                unreadable += 1; continue
            }
            // Год вне контракта или не число — «неизвестно», как у экспорта Rubis.
            let year = (o["year"] as? NSNumber).flatMap { isBool($0) ? nil : Int(exactly: $0) }.flatMap { years.contains($0) ? $0 : nil }
            albums.append(Album(artist: artist, title: title, year: year))
        }
        return Parsed(albums: albums, unreadable: unreadable)
    }

    private static func field(_ v: Any?) -> String? {
        guard let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let nfc = s.precomposedStringWithCanonicalMapping
        // `count` — графемные кластеры, как считает контракт.
        return nfc.count <= maxStringLength ? nfc : nil
    }

    private static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }

    // MARK: - Сопоставление

    /// Вариант названия у конкретной позиции каталога (`aliases` в lists/*.json).
    public struct Alias: Codable, Equatable, Hashable, Sendable {
        public var artist: String, title: String
        public init(artist: String, title: String) { self.artist = artist; self.title = title }
    }

    /// Позиция каталога в том виде, в каком её знает сопоставление: все локализации и варианты.
    public struct CatalogItem: Sendable {
        public var id: String
        public var creators: [String], titles: [String], aliases: [Alias]
        public var year: Int?
        /// Год в каталоге — год альбома (музыка); у классики это год произведения, он не решает.
        public var yearIsAlbum: Bool
        public init(id: String, creators: [String], titles: [String], aliases: [Alias] = [], year: Int?, yearIsAlbum: Bool) {
            self.id = id; self.creators = creators; self.titles = titles; self.aliases = aliases
            self.year = year; self.yearIsAlbum = yearIsAlbum
        }
    }

    public struct Choice: Equatable, Sendable {
        public var album: Album
        public var ids: [String]
        public init(album: Album, ids: [String]) { self.album = album; self.ids = ids }
    }

    public struct Outcome: Equatable, Sendable {
        /// Однозначно найденные id, каждый один раз, в порядке файла.
        public var found: [String]
        /// Несколько кандидатов — галочки заранее не ставятся.
        public var choices: [Choice]
        public var missing: [Album]
        public init(found: [String], choices: [Choice], missing: [Album]) {
            self.found = found; self.choices = choices; self.missing = missing
        }
    }

    /// Индекс строится один раз; сопоставление — чистая функция, можно вне главного потока.
    public struct Index: Sendable {
        private var exact: [String: Set<String>] = [:], loose: [String: Set<String>] = [:]
        private var items: [String: CatalogItem] = [:]

        public init(_ catalog: [CatalogItem]) {
            for item in catalog {
                items[item.id] = item
                let pairs = item.creators.flatMap { c in item.titles.map { (c, $0) } } + item.aliases.map { ($0.artist, $0.title) }
                for (artist, title) in pairs {
                    guard let a = key(artist), let t = key(title) else { continue }
                    exact[a + "\u{1F}" + t, default: []].insert(item.id)
                    loose[stripLatinMarks(a) + "\u{1F}" + stripLatinMarks(t), default: []].insert(item.id)
                }
            }
        }

        public func match(_ albums: [Album]) -> Outcome {
            var out = Outcome(found: [], choices: [], missing: [])
            var seen = Set<String>(), seenChoices = Set<[String]>()
            for album in albums {
                guard let a = key(album.artist), let t = key(album.title) else { out.missing.append(album); continue }
                let hit = exact[a + "\u{1F}" + t] ?? loose[stripLatinMarks(a) + "\u{1F}" + stripLatinMarks(t)] ?? []
                var ids = hit.sorted()
                if ids.count > 1, let y = album.year {
                    let byYear = ids.filter { items[$0]?.yearIsAlbum == true && items[$0]?.year == y }
                    if byYear.count == 1 { ids = byYear }
                }
                switch ids.count {
                case 0: out.missing.append(album)
                case 1: if seen.insert(ids[0]).inserted { out.found.append(ids[0]) }
                default: if seenChoices.insert(ids).inserted { out.choices.append(Choice(album: album, ids: ids)) }
                }
            }
            return out
        }
    }

    /// Ключ сопоставления: NFC → отказ при bidi-символах → регистровое свёртывание без локали →
    /// пунктуация в пробел, пробелы схлопнуть → артикль `the ` в начале убрать. Пустой — nil.
    static func key(_ raw: String) -> String? {
        let nfc = raw.precomposedStringWithCanonicalMapping
        guard !nfc.unicodeScalars.contains(where: isBidiControl) else { return nil }
        let folded = nfc.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
        let words = folded.unicodeScalars
            .split { CharacterSet.punctuationCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }
            .map { String(String.UnicodeScalarView($0)) }
        let k = (words.first == "the" && words.count > 1 ? words.dropFirst() : words[...]).joined(separator: " ")
        return k.isEmpty ? nil : k
    }

    /// Снимает диакритику только с латинских букв (é → e, ã → a); й, ї, ё остаются собой.
    static func stripLatinMarks(_ s: String) -> String {
        var out = String.UnicodeScalarView(), latinBase = false
        for u in s.decomposedStringWithCanonicalMapping.unicodeScalars {
            if u.properties.generalCategory == .nonspacingMark {
                if latinBase { continue }
            } else {
                // ponytail: латиница — буквы из латинских блоков Unicode; свойства Script в stdlib нет.
                latinBase = u.properties.isAlphabetic && [
                    0x41...0x5A, 0x61...0x7A, 0xC0...0x2AF, 0x1E00...0x1EFF,
                    0x2C60...0x2C7F, 0xA720...0xA7FF, 0xAB30...0xAB6F, 0xFF21...0xFF5A,
                ].contains { $0.contains(u.value) }
            }
            out.append(u)
        }
        return String(out).precomposedStringWithCanonicalMapping
    }

    static func isBidiControl(_ s: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(s.value) || (0x2066...0x2069).contains(s.value)
    }
}

/// Проверка формы JSON до разбора: повторённые ключи объекта, вложенность, число элементов, мусор после
/// корня. JSONSerialization молча берёт одно из повторённых значений — для файла снаружи это подмена.
/// Элементы считаются здесь, чтобы 8 МБ из «1,1,1…» не разворачивались в миллионы объектов Foundation.
/// ponytail: предел на каждый контейнер, а не только на `albums`; неизвестное поле больше 20 000 — отказ файла.
enum JSONShape {
    private struct Container { var keys: Set<String>?; var count = 0 }   // keys == nil — массив

    static func check(_ b: [UInt8], maxDepth: Int, maxEntries: Int = ArkAlbumImport.maxAlbums) throws(ArkAlbumImport.ParseError) {
        var stack: [Container] = []
        var last: UInt8 = 0   // последний значимый символ вне строк
        var closed = false    // корень закрыт — дальше только пробелы
        var rootKey: String?  // последний ключ корневого объекта
        var i = 0
        while i < b.count {
            let c = b[i]
            if c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { i += 1; continue }
            guard !closed else { throw .notJSON }
            // Начало элемента массива или пары объекта.
            if let top = stack.last, last == UInt8(ascii: "[") || last == UInt8(ascii: "{") || last == UInt8(ascii: ","),
               c != UInt8(ascii: "]"), c != UInt8(ascii: "}") {
                stack[stack.count - 1].count += 1
                // Массив поля `albums` корня — «понад 20 000 альбомів»; любой другой большой контейнер — не наш файл.
                if top.count + 1 > maxEntries {
                    throw stack.count == 2 && top.keys == nil && rootKey == "albums" ? .tooManyAlbums : .notAlbumList
                }
            }
            switch c {
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                stack.append(Container(keys: c == UInt8(ascii: "{") ? [] : nil))
                guard stack.count <= maxDepth else { throw .tooDeep }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard !stack.isEmpty else { throw .notJSON }
                stack.removeLast()
                closed = stack.isEmpty
            case UInt8(ascii: "\""):
                var j = i + 1
                while j < b.count, b[j] != UInt8(ascii: "\"") { j += b[j] == UInt8(ascii: "\\") ? 2 : 1 }
                guard j < b.count else { throw .notJSON }
                let isKey = (last == UInt8(ascii: "{") || last == UInt8(ascii: ",")) && stack.last?.keys != nil
                if isKey {
                    guard let name = (try? JSONSerialization.jsonObject(with: Data(b[i...j]), options: .fragmentsAllowed)) as? String
                    else { throw .notJSON }
                    guard stack[stack.count - 1].keys!.insert(name).inserted else { throw .duplicateKey }
                    if stack.count == 1 { rootKey = name }
                }
                if stack.isEmpty { closed = true }
                i = j
            default:
                break
            }
            last = c
            i += 1
        }
    }
}
