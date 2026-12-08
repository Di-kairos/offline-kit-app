// «Золотая пластинка» (D-014, палитра D-015 — шампанское золото Rubis): графит и фарфор, золото, антиква в заголовках.
// Текст держит ≥ 4.5:1 (AA) в обеих темах — расчёт WCAG Codex 2026-12-08. Цвета только отсюда, не по месту.
import AppKit
import SwiftUI

enum Theme {
    static let paper = dynamic(light: 0xF8F8F5, dark: 0x131416)
    static let surface = dynamic(light: 0xFCFBF8, dark: 0x1D1E20)
    static let ink = dynamic(light: 0x222321, dark: 0xF4F1E9)
    static let inkSecondary = dynamic(light: 0x5E605C, dark: 0xB6B2A8)
    /// Шампанское золото Rubis: эмблема, дуги колец, полоса прогресса. Не для текста в светлой теме (2.1:1).
    static let gold = dynamic(light: 0xC9A76A, dark: 0xC9A76A)
    /// Золото для надписей, значков и меток выбора: 6.4:1 на светлой бумаге, 8.1:1 на графите.
    static let goldText = dynamic(light: 0x705819, dark: 0xC9A76A)
    /// Текст и значки на заливке `goldText`: белый на тёмном золоте 7.0:1, графит на светлом 8.1:1.
    static let onGold = dynamic(light: 0xFFFFFF, dark: 0x131416)
    /// Выбранное — «золотая дымка», непрозрачная: фон окна не меняет оттенок.
    static let selection = dynamic(light: 0xF2EADC, dark: 0x35312A)
    /// Графитовый диск под эмблемой: в светлой теме на нём золото читается золотом, в тёмной совпадает с бумагой.
    static let emblemDisc = dynamic(light: 0x222321, dark: 0x131416)
    /// Тонкая граница карточек и разделители.
    static let hairline = dynamic(light: 0xDEDFD9, dark: 0x363638)

    /// PT Serif есть в macOS (D-008); растёт вместе с текстовым стилем.
    static func serif(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("PT Serif", size: size, relativeTo: style)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Эмблема ковчега: концентрические круги пластинки и точка в центре.
struct ArkEmblem: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            Circle().fill(Theme.emblemDisc).frame(width: size * 1.18, height: size * 1.18)
            ForEach(0..<4) { i in
                Circle().stroke(Theme.gold, lineWidth: i == 0 ? 1.6 : 0.9)
                    .frame(width: size * (1 - CGFloat(i) * 0.22), height: size * (1 - CGFloat(i) * 0.22))
            }
            Circle().fill(Theme.gold).frame(width: size * 0.14, height: size * 0.14)
        }
        .frame(width: size * 1.18, height: size * 1.18)
        .accessibilityHidden(true)
    }
}

/// Кольцо «собрано N из M».
struct ProgressRing: View {
    let done: Int, total: Int
    var size: CGFloat = 30
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = total == 0 ? 0 : CGFloat(done) / CGFloat(total)
        ZStack {
            Circle().stroke(Theme.hairline, lineWidth: 3.5)
            Circle().trim(from: 0, to: p).stroke(Theme.gold, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: p)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
