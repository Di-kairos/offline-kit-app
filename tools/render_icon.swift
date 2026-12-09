// Иконка «Ковчег» (выбор Di-kairos 2026-12-09): рисует AppIcon.appiconset в CoreGraphics.
// Запуск: swift tools/render_icon.swift OfflineKit/Assets.xcassets/AppIcon.appiconset
// Геометрия — в координатах 1024 (шаблон macOS: плитка 824 со сдвигом 100), y вниз.
import AppKit

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func grad(_ cols: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cols as CFArray, locations: locs)!
}
func fill(_ ctx: CGContext, _ path: CGPath, _ g: CGGradient, _ from: CGPoint, _ to: CGPoint) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip(); ctx.drawLinearGradient(g, start: from, end: to, options: []); ctx.restoreGState()
}

func render(_ px: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: s, y: -s)   // y вниз, единицы 1024

    // Плитка Porcelain с тенью по шаблону macOS
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 20 * s, color: c(0x000000, 0.3))
    ctx.addPath(tile); ctx.setFillColor(c(0xFAF8F5)); ctx.fillPath()
    ctx.restoreGState()
    fill(ctx, tile, grad([c(0xFFFFFF), c(0xF1EDE6)], [0, 1]), CGPoint(x: 0, y: 100), CGPoint(x: 0, y: 924))
    ctx.addPath(tile); ctx.setStrokeColor(c(0x000000, 0.06)); ctx.setLineWidth(2); ctx.strokePath()

    // Корпус: прямая палуба, нос и корма вверх, плоское днище
    let hull = CGMutablePath()
    hull.move(to: CGPoint(x: 196, y: 470))
    hull.addCurve(to: CGPoint(x: 330, y: 556), control1: CGPoint(x: 240, y: 520), control2: CGPoint(x: 280, y: 548))
    hull.addLine(to: CGPoint(x: 694, y: 556))
    hull.addCurve(to: CGPoint(x: 828, y: 470), control1: CGPoint(x: 744, y: 548), control2: CGPoint(x: 784, y: 520))
    hull.addCurve(to: CGPoint(x: 720, y: 690), control1: CGPoint(x: 816, y: 560), control2: CGPoint(x: 784, y: 640))
    hull.addLine(to: CGPoint(x: 304, y: 690))
    hull.addCurve(to: CGPoint(x: 196, y: 470), control1: CGPoint(x: 240, y: 640), control2: CGPoint(x: 208, y: 560))
    hull.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -16 * s), blur: 20 * s, color: c(0x000000, 0.26))
    ctx.addPath(hull); ctx.setFillColor(c(0x100D10)); ctx.fillPath()
    ctx.restoreGState()
    fill(ctx, hull, grad([c(0x332B31), c(0x100D10)], [0, 1]), CGPoint(x: 0, y: 470), CGPoint(x: 0, y: 690))

    // Золотая нить по борту — только от 64 px: на 16/32 она тоньше пикселя
    if px >= 64 {
        ctx.setStrokeColor(c(0x8A6C2E, 0.9)); ctx.setLineWidth(7)
        ctx.move(to: CGPoint(x: 300, y: 596)); ctx.addLine(to: CGPoint(x: 724, y: 596)); ctx.strokePath()
    }

    // Надстройка-ковчег: стены, двускатная крыша, дверь. На 16 px — один крупный золотой силуэт (крыша иначе сливается)
    if px <= 16 {
        ctx.translateBy(x: 512, y: 556); ctx.scaleBy(x: 1.3, y: 1.3); ctx.translateBy(x: -512, y: -556)
    }
    let gold = grad([c(0xE9D4A0), c(0xC9A76A), c(0x8A6C2E)], [0, 0.55, 1])
    fill(ctx, CGPath(rect: CGRect(x: 400, y: 436, width: 224, height: 120), transform: nil), gold,
         CGPoint(x: 400, y: 436), CGPoint(x: 624, y: 556))
    func poly(_ p: [CGPoint], _ col: CGColor) {
        ctx.move(to: p[0]); p.dropFirst().forEach { ctx.addLine(to: $0) }; ctx.closePath(); ctx.setFillColor(col); ctx.fillPath()
    }
    poly([CGPoint(x: 376, y: 440), CGPoint(x: 512, y: 352), CGPoint(x: 648, y: 440)], c(0xE9D4A0))
    if px <= 16 { return png(ctx) }
    poly([CGPoint(x: 512, y: 352), CGPoint(x: 648, y: 440), CGPoint(x: 512, y: 440)], c(0xC9A76A))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 494, y: 476, width: 36, height: 80), cornerWidth: 4, cornerHeight: 4, transform: nil))
    ctx.setFillColor(c(0x8A6C2E)); ctx.fillPath()
    return png(ctx)
}

func png(_ ctx: CGContext) -> Data {
    NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
    print("usage: swift tools/render_icon.swift OfflineKit/Assets.xcassets/AppIcon.appiconset"); exit(1)
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var images: [String] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try render(pt * scale).write(to: dir.appendingPathComponent(name))
        images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(pt)x\#(pt)" }"#)
    }
}
let json = "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try json.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("rendered \(images.count) images")
