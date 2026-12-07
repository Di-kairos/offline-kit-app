// «Золотая пластинка» (D-014): тёплая бумага, золото-бронза, антиква в заголовках. Контраст всех пар ≥ 4.5:1 (AA)
// в обеих темах — проверено расчётом WCAG 2026-12-07. Цвета только отсюда, не по месту.
import AppKit
import SwiftUI

enum Theme {
    static let paper = dynamic(light: 0xF7F4EE, dark: 0x171A1B)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x252A2B)
    static let ink = dynamic(light: 0x20282A, dark: 0xF2F0E9)
    static let inkSecondary = dynamic(light: 0x515E60, dark: 0xBBC8C5)
    /// Золото «Вояджера»: в светлой теме тёмное (текст на бумаге 4.9:1), в тёмной — светлое (9.3:1).
    static let gold = dynamic(light: 0x8A6420, dark: 0xE0B860)
    /// Тонкая граница карточек и разделители.
    static let hairline = dynamic(light: 0xE4DED2, dark: 0x3A4142)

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
            ForEach(0..<4) { i in
                Circle().stroke(Theme.gold, lineWidth: i == 0 ? 1.6 : 0.9)
                    .frame(width: size * (1 - CGFloat(i) * 0.22), height: size * (1 - CGFloat(i) * 0.22))
            }
            Circle().fill(Theme.gold).frame(width: size * 0.14, height: size * 0.14)
        }
        .frame(width: size, height: size)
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
