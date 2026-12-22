// «Цифровой ковчег» на бумаге (D-008): обложка с содержанием, по разделу на список, страница «Наши дополнения».
// A4, книжный стиль под ч/б печать: PT Serif (есть в macOS, полная кириллица), чистый чёрный, без заливок и картинок.
// Ревью стиля — Codex + Antigravity (2026-12-04): кегль ≥ 8.5 pt, векторные квадратики под ручку, нумерация,
// асимметричные поля под дырокол, колонтитул с разделом, легенда и «паспорт хранения» от руки.
// Рисует SwiftUI через ImageRenderer в PDF-контекст — без сторонних библиотек.
import SwiftUI
import KitCore

enum ArkPDF {
    static let page = CGSize(width: 595, height: 842)   // A4 в пунктах
    static let margins = EdgeInsets(top: 48, leading: 62, bottom: 54, trailing: 46)
    static let headerHeight: CGFloat = 70
    static let continuedHeight: CGFloat = 36
    static let footerHeight: CGFloat = 18
    static var contentHeight: CGFloat { page.height - margins.top - margins.bottom - footerHeight }

    /// Высота строки: название слева, автор · год справа, как в оглавлении; ~8 pt воздуха между строками.
    /// Вместе не влезают в 487 pt — название переносится на вторую строку.
    /// ponytail: длина в символах вместо измерения текста; порог подобран под PT Serif 10/9 pt.
    static func rowHeight(_ item: MediaItem) -> CGFloat {
        22 + (item.title.current.count + (subtitle(item)?.count ?? 0) > 76 ? 13 : 0)
    }

    static func subtitle(_ item: MediaItem) -> String? {
        let parts = [item.creator?.current, item.year.map(String.init)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Жанр в разделе (D-018): подзаголовок и счётчик, как на экране; `genre == nil` — «добавлено вами».
    struct Shelf: Equatable { var genre: ArkGenre?; var have: Int; var total: Int }
    enum Row { case header(Shelf), item(MediaItem, number: Int) }
    static let groupHeight: CGFloat = 30
    static let contentsLineHeight: CGFloat = 16

    static func height(_ row: Row) -> CGFloat {
        switch row { case .header: groupHeight; case .item(let item, _): rowHeight(item) }
    }

    /// Строки раздела: у встроенного — жанры по порядку, номера от 1 в каждом; своя глава — один список.
    static func rows(_ section: ArkSection, _ items: [MediaItem], have: Set<String>) -> [Row] {
        guard case .list(let list) = section else { return items.enumerated().map { .item($1, number: $0 + 1) } }
        return GenreGroup.grouped(items, genres: list.genres()).flatMap { g in
            [.header(Shelf(genre: g.genre, have: g.items.filter { have.contains($0.id) }.count, total: g.items.count))]
                + g.items.enumerated().map { .item($1, number: $0 + 1) }
        }
    }

    /// Страница раздела: строки и жанр, который продолжается с прошлой страницы.
    struct Chunk { var rows: [Row], continued: Shelf? }

    /// Одна колонка сверху вниз, жанры подряд (ревью Codex + Antigravity 2026-12-21: с новой страницы — +28 листов).
    /// Подзаголовок не остаётся внизу один: берёт с собой до трёх строк, иначе уходит на следующую страницу.
    static func chunks(_ rows: [Row]) -> [Chunk] {
        var out: [Chunk] = [], i = 0, current: Shelf?
        repeat {
            let cap = contentHeight - (out.isEmpty ? headerHeight : continuedHeight)
            var continued: Shelf?
            if i < rows.count, case .item = rows[i] { continued = current }
            var used: CGFloat = 0, j = i
            while j < rows.count {
                var need = height(rows[j])
                if case .header = rows[j] {
                    var k = j + 1
                    while k < rows.count, k <= j + 3, case .item = rows[k] { need += height(rows[k]); k += 1 }
                }
                if used + need > cap, j > i { break }
                if case .header(let g) = rows[j] { current = g }
                used += height(rows[j]); j += 1
                if used > cap { break }   // одна строка выше страницы — не бывает, но цикл обязан двигаться
            }
            out.append(Chunk(rows: Array(rows[i..<j]), continued: continued))
            i = j
        } while i < rows.count
        return out
    }

    /// Страницы содержания: какие строки на какой (`genre[i]` — строка жанра, иначе заголовок раздела).
    /// Заголовок раздела не остаётся последней строкой страницы — уходит на следующую вместе со своими жанрами.
    static func contentsRanges(_ genre: [Bool]) -> [Range<Int>] {
        var out: [Range<Int>] = [], start = 0
        while start < genre.count {
            var end = min(start + contentsPerPage, genre.count)
            if end < genre.count, end - start > 1, !genre[end - 1], genre[end] { end -= 1 }
            out.append(start..<end); start = end
        }
        return out
    }
    static var contentsPerPage: Int { Int((contentHeight - headerHeight) / contentsLineHeight) }

    @MainActor
    static func render(_ sections: [(ArkSection, [MediaItem])], have: Set<String>, date: Date) -> Data {
        // Сначала раскладка — чтобы в содержании были номера страниц разделов и жанров.
        let layout = sections.map { ($0.0, $0.1, chunks(rows($0.0, $0.1, have: have))) }
        // Строки содержания: раздел + его жанры; последняя — «Наши дополнения».
        let tocPages = contentsRanges(layout.flatMap { l in
            [false] + l.2.flatMap { $0.rows.compactMap { if case .header = $0 { true } else { nil } } }
        } + [false])
        let front = 1 + tocPages.count   // обложка + содержание по жанрам
        var plan: [(ArkSection, [MediaItem], Chunk, Bool)] = []
        var contents: [Contents] = []
        for (list, items, cs) in layout {
            var genres: [(Shelf, Int)] = []
            for (n, c) in cs.enumerated() {
                for case .header(let g) in c.rows { genres.append((g, front + plan.count + n + 1)) }
            }
            contents.append(Contents(list: list, have: items.filter { have.contains($0.id) }.count,
                                     total: items.count, page: front + plan.count + 1, genres: genres))
            plan += cs.enumerated().map { (list, items, $1, $0 == 0) }
        }
        let totalPages = front + plan.count + 1   // + «Наши дополнения»
        var pages: [AnyView] = [AnyView(Cover(date: date, contents: contents, additionsPage: totalPages))]
        var toc: [ContentsLine] = contents.flatMap { c in
            [ContentsLine(title: c.list.title, have: c.have, total: c.total, page: c.page, genre: false)]
                + c.genres.map { ContentsLine(title: groupTitle($0.0), have: $0.0.have, total: $0.0.total, page: $0.1, genre: true) }
        }
        toc.append(ContentsLine(title: Text("Our Additions"), have: nil, total: nil, page: totalPages, genre: false))
        for (n, range) in tocPages.enumerated() {
            pages.append(AnyView(ContentsPage(lines: Array(toc[range]), number: n + 2, of: totalPages)))
        }
        for (n, p) in plan.enumerated() {
            pages.append(AnyView(SectionPage(list: p.0, count: p.1.filter { have.contains($0.id) }.count,
                                             total: p.1.count, chunk: p.2, first: p.3, have: have,
                                             number: front + n + 1, of: totalPages)))
        }
        pages.append(AnyView(AdditionsPage(number: totalPages, of: totalPages)))

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for p in pages {
            let r = ImageRenderer(content: p.padding(margins).frame(width: page.width, height: page.height)
                .background(.white).foregroundStyle(.black).environment(\.colorScheme, .light))
            r.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return data as Data
    }

    struct Contents { var list: ArkSection, have: Int, total: Int, page: Int, genres: [(Shelf, Int)] }
    struct ContentsLine { var title: Text, have: Int?, total: Int?, page: Int, genre: Bool }

    static func groupTitle(_ g: Shelf) -> Text {
        g.genre.map { Text(verbatim: $0.title.current) } ?? Text("Added by you")
    }
    /// Название жанра строкой — для тестов (в бандле у каждой позиции жанр есть).
    static func groupTitleString(_ g: Shelf) -> String { g.genre?.title.current ?? "" }
}

private let secondary = Color(white: 0.25)

private func serif(_ size: CGFloat) -> Font { .custom("PT Serif", size: size) }

/// Квадратик под ручку; галочка — векторная, чтобы не слиться в точку при печати.
private struct Box: View {
    var checked: Bool
    var body: some View {
        ZStack {
            Rectangle().stroke(.black, lineWidth: 0.75)
            if checked {
                Path { p in
                    p.move(to: CGPoint(x: 2.3, y: 5.4))
                    p.addLine(to: CGPoint(x: 4.4, y: 7.8))
                    p.addLine(to: CGPoint(x: 8.4, y: 2.6))
                }
                .stroke(.black, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 10.5, height: 10.5)
    }
}

private struct Rule: View {
    var width: CGFloat? = nil
    var body: some View { Rectangle().fill(.black).frame(width: width, height: 0.75) }
}

private struct Footer: View {
    let section: Text?, number: Int, of: Int
    var body: some View {
        HStack {
            if let section { Text("Your Collection") + Text(" · ") + section } else { Text("Your Collection") }
            Spacer()
            Text(verbatim: "\(number) / \(of)").monospacedDigit()
        }
        .font(serif(8.5)).foregroundStyle(secondary)
        .frame(height: ArkPDF.footerHeight, alignment: .bottom)
    }
}

/// Строка для записи от руки: подпись и линия до края.
private struct WriteIn: View {
    let label: LocalizedStringKey
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(label).font(serif(10))
            VStack { Spacer(); Rectangle().fill(.black).frame(height: 0.5) }
        }
        .frame(height: 24)
    }
}

private struct Cover: View {
    let date: Date, contents: [ArkPDF.Contents], additionsPage: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer().frame(height: 120)   // титул — в верхней трети (Чичольд)
            VStack(alignment: .center, spacing: 12) {
                Text("Your Collection").font(serif(40))
                Rule(width: 60)
                Text("A hundred works in each section").font(serif(14)).italic()
            }
            .frame(maxWidth: .infinity)
            Spacer().frame(height: 70)
            Text("Contents").font(serif(12)).padding(.bottom, 8)
            ForEach(contents, id: \.list) { c in
                HStack {
                    c.list.title
                    Spacer()
                    Text("\(c.have) of \(c.total)").monospacedDigit()
                    Text(verbatim: "\(c.page)").monospacedDigit().frame(width: 30, alignment: .trailing)
                }
                .font(serif(10.5)).frame(height: 18)
            }
            HStack {
                Text("Our Additions"); Spacer()
                Text(verbatim: "\(additionsPage)").monospacedDigit().frame(width: 30, alignment: .trailing)
            }
            .font(serif(10.5)).frame(height: 18)
            Spacer().frame(height: 26)
            HStack(spacing: 6) {
                Box(checked: true); Text("in the collection on the print date").font(serif(9.5))
                Box(checked: false).padding(.leading, 12); Text("not yet — tick it by hand later").font(serif(9.5))
            }
            Text("Each genre runs from the oldest work to the newest.").font(serif(9.5)).padding(.top, 6)
            Spacer()
            WriteIn(label: "Kept at:")
            WriteIn(label: "Device and power to play it:")
            WriteIn(label: "Collected by:")
            Text("State on \(Text(date, format: .dateTime.day().month(.wide).year()))")
                .font(serif(9)).foregroundStyle(secondary).padding(.top, 14)
        }
    }
}

private struct SectionPage: View {
    let list: ArkSection, count: Int, total: Int, chunk: ArkPDF.Chunk, first: Bool, have: Set<String>
    let number: Int, of: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    list.title.font(serif(first ? 24 : 14))
                    Spacer()
                    if first { Text("\(count) of \(total)").font(serif(11)).monospacedDigit() }
                    else if let g = chunk.continued { ArkPDF.groupTitle(g).font(serif(11)).italic().lineLimit(1) }
                }
                if first, let blurb = list.blurb { blurb.font(serif(10.5)) }
                Rule().padding(.top, 4)
            }
            .frame(height: (first ? ArkPDF.headerHeight : ArkPDF.continuedHeight) - 10, alignment: .top)
            .padding(.bottom, 10)
            column(chunk.rows)
            Spacer(minLength: 0)
            Footer(section: list.title, number: number, of: of)
        }
    }

    private func column(_ rows: [ArkPDF.Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                switch row {
                case .header(let g):
                    VStack(spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            ArkPDF.groupTitle(g).font(serif(12)).bold().lineLimit(1)
                            Spacer(minLength: 14)
                            Text("\(g.have) of \(g.total)").font(serif(9)).monospacedDigit().foregroundStyle(secondary)
                        }
                        Rectangle().fill(.black).frame(height: 0.5)
                    }
                    .frame(height: ArkPDF.groupHeight - 6, alignment: .bottom).padding(.bottom, 6)
                case .item(let item, let number):
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        // 18 pt — под «100» (книги и фильмы, D-019)
                        Text(verbatim: "\(number)").font(serif(7.5)).monospacedDigit().foregroundStyle(secondary)
                            .frame(width: 18, alignment: .trailing).padding(.trailing, 4)
                        Box(checked: have.contains(item.id)).alignmentGuide(.firstTextBaseline) { $0.height - 1.5 }
                            .padding(.trailing, 7)
                        Text(item.title.current).font(serif(10)).lineLimit(2).layoutPriority(1)
                        Spacer(minLength: 14)
                        if let sub = ArkPDF.subtitle(item) {
                            Text(sub).font(serif(9)).foregroundStyle(secondary).lineLimit(1)
                        }
                    }
                    .frame(height: ArkPDF.rowHeight(item), alignment: .top)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Содержание по жанрам: в папке на полторы сотни страниц жанр иначе не найти.
private struct ContentsPage: View {
    let lines: [ArkPDF.ContentsLine], number: Int, of: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Contents").font(serif(24))
                Rule().padding(.top, 4)
            }
            .frame(height: ArkPDF.headerHeight - 10, alignment: .top)
            .padding(.bottom, 10)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                HStack {
                    (l.genre ? l.title : l.title.bold()).lineLimit(1).padding(.leading, l.genre ? 14 : 0)
                    Spacer()
                    if let have = l.have, let total = l.total { Text("\(have) of \(total)").monospacedDigit() }
                    Text(verbatim: "\(l.page)").monospacedDigit().frame(width: 30, alignment: .trailing)
                }
                .font(serif(l.genre ? 9.5 : 10.5)).frame(height: ArkPDF.contentsLineHeight)
            }
            Spacer(minLength: 0)
            Footer(section: nil, number: number, of: of)
        }
    }
}

/// Пустые строки — дописать своё ручкой, уже без компьютера и принтера.
private struct AdditionsPage: View {
    let number: Int, of: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Our Additions").font(serif(24))
                Text("Write in what your family keeps beyond these lists: title, author, where it is kept.")
                    .font(serif(10.5))
                Rule().padding(.top, 4)
            }
            .frame(height: ArkPDF.headerHeight - 10, alignment: .top)
            .padding(.bottom, 10)
            ForEach(1...22, id: \.self) { n in
                HStack(alignment: .bottom, spacing: 0) {
                    Text(verbatim: "\(n)").font(serif(7.5)).monospacedDigit().foregroundStyle(secondary)
                        .frame(width: 14, alignment: .trailing).padding(.trailing, 4)
                    Box(checked: false).padding(.bottom, 2)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                .background(alignment: .bottomLeading) {   // линия для записи — от квадратика до правого поля
                    Rule().padding(.leading, 36)
                }
            }
            Spacer(minLength: 0)
            Footer(section: nil, number: number, of: of)
        }
    }
}
