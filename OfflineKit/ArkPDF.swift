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

    /// Страница раздела: строки и номер первой из них.
    struct Chunk { var items: [MediaItem], start: Int }

    /// Одна колонка сверху вниз: 50 строк в удобном кегле — две страницы (ревью: не ужимать ради одного листа).
    /// Сколько страниц нужно, решает жадная раскладка; строки делятся между ними поровну, если так помещается.
    static func chunks(_ items: [MediaItem]) -> [Chunk] {
        let greedy = fill(items)
        let per = (items.count + greedy.count - 1) / max(greedy.count, 1)
        let even = stride(from: 0, to: items.count, by: max(per, 1)).map {
            Chunk(items: Array(items[$0..<min($0 + per, items.count)]), start: $0 + 1)
        }
        let fits = even.enumerated().allSatisfy { i, c in
            c.items.map(rowHeight).reduce(0, +) <= contentHeight - (i == 0 ? headerHeight : continuedHeight)
        }
        return fits && even.count == greedy.count ? even : greedy
    }

    private static func fill(_ items: [MediaItem]) -> [Chunk] {
        var out: [Chunk] = [], i = 0
        repeat {
            let cap = contentHeight - (out.isEmpty ? headerHeight : continuedHeight)
            var used: CGFloat = 0, j = i
            while j < items.count, used + rowHeight(items[j]) <= cap { used += rowHeight(items[j]); j += 1 }
            out.append(Chunk(items: Array(items[i..<max(j, i + 1)]), start: i + 1))
            i = max(j, i + 1)
        } while i < items.count
        return out
    }

    @MainActor
    static func render(_ sections: [(MediaList, [MediaItem])], have: Set<String>, date: Date) -> Data {
        // Сначала раскладка — чтобы на обложке были номера страниц разделов.
        var plan: [(MediaList, [MediaItem], Chunk, Bool)] = []
        var contents: [Contents] = []
        for (list, items) in sections {
            let cs = chunks(items)
            contents.append(Contents(list: list, have: items.filter { have.contains($0.id) }.count,
                                     total: items.count, page: plan.count + 2))
            plan += cs.enumerated().map { (list, items, $1, $0 == 0) }
        }
        let totalPages = plan.count + 2   // обложка + разделы + «Наши дополнения»
        var pages: [AnyView] = [AnyView(Cover(date: date, contents: contents, additionsPage: totalPages))]
        for (n, p) in plan.enumerated() {
            pages.append(AnyView(SectionPage(list: p.0, count: p.1.filter { have.contains($0.id) }.count,
                                             total: p.1.count, chunk: p.2, first: p.3, have: have,
                                             number: n + 2, of: totalPages)))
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

    struct Contents { var list: MediaList, have: Int, total: Int, page: Int }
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
    let section: LocalizedStringKey?, number: Int, of: Int
    var body: some View {
        HStack {
            if let section { Text("Digital Ark") + Text(" · ") + Text(section) } else { Text("Digital Ark") }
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
                Text("Digital Ark").font(serif(40))
                Rule(width: 60)
                Text("What humanity managed to create").font(serif(14)).italic()
            }
            .frame(maxWidth: .infinity)
            Spacer().frame(height: 70)
            Text("Contents").font(serif(12)).padding(.bottom, 8)
            ForEach(contents, id: \.list) { c in
                HStack {
                    Text(c.list.title)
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
            Text("Each list runs from the oldest work to the newest.").font(serif(9.5)).padding(.top, 6)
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
    let list: MediaList, count: Int, total: Int, chunk: ArkPDF.Chunk, first: Bool, have: Set<String>
    let number: Int, of: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(list.title).font(serif(first ? 24 : 14))
                    Spacer()
                    if first { Text("\(count) of \(total)").font(serif(11)).monospacedDigit() }
                }
                if first { Text(list.blurb).font(serif(10.5)) }
                Rule().padding(.top, 4)
            }
            .frame(height: (first ? ArkPDF.headerHeight : ArkPDF.continuedHeight) - 10, alignment: .top)
            .padding(.bottom, 10)
            column(chunk.items, start: chunk.start)
            Spacer(minLength: 0)
            Footer(section: list.title, number: number, of: of)
        }
    }

    private func column(_ rows: [MediaItem], start: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "\(start + i)").font(serif(7.5)).monospacedDigit().foregroundStyle(secondary)
                        .frame(width: 14, alignment: .trailing).padding(.trailing, 4)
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
