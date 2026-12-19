// Draws the app icon: the day's predicted curve as a hill, with the moon on its peak.
// Run from the repository root: swift Tools/make_icon.swift
import AppKit

enum Variant: String, CaseIterable { case light = "AppIcon", dark = "AppIcon-dark", tinted = "AppIcon-tinted" }

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(_ variant: Variant) -> Data {
    let side = 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // App Store icons may not carry an alpha channel.
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
    }

    let skyColors: [CGColor] = switch variant {
    case .light: [color(0x131B3C), color(0x26376B), color(0x3F5696)]
    case .dark: [color(0x060914), color(0x0F1732), color(0x1E2D5C)]
    case .tinted: [color(0x000000), color(0x101010), color(0x202020)]
    }
    context.drawLinearGradient(
        gradient(skyColors, [0, 0.55, 1]),
        start: CGPoint(x: 0, y: 1024),
        end: CGPoint(x: 0, y: 220),
        options: [.drawsAfterEndLocation]
    )

    // Subtle atmospheric horizon glow behind the peak.
    let moon = CGPoint(x: 640, y: 566)
    let radius: CGFloat = 154
    if variant != .tinted {
        let horizonGlow = gradient([color(0xFFDDA8, alpha: 0.16), color(0x9BB2F0, alpha: 0.05), color(0x000000, alpha: 0)], [0, 0.5, 1])
        context.drawRadialGradient(horizonGlow, startCenter: CGPoint(x: 620, y: 520), startRadius: 40, endCenter: CGPoint(x: 620, y: 520), endRadius: 560, options: [])
    }

    // Fine deterministic stars across the upper sky.
    var seed: UInt64 = 0x5EED
    func rand() -> CGFloat {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(seed >> 33) / CGFloat(1 << 31)
    }
    for _ in 0..<42 {
        let sx = rand() * 1024
        let sy = 440 + rand() * 540
        let sr = 1.6 + pow(rand(), 3) * 3.8
        let alpha = (0.22 + rand() * 0.58) * (variant == .tinted ? 0.5 : 1)
        context.setFillColor(color(0xFFFFFF, alpha: alpha))
        context.fillEllipse(in: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2))
    }

    // Distant atmospheric mountain ridge behind the curve.
    let backRidge = CGMutablePath()
    backRidge.move(to: CGPoint(x: -60, y: 455))
    backRidge.addCurve(to: CGPoint(x: 420, y: 525), control1: CGPoint(x: 110, y: 470), control2: CGPoint(x: 260, y: 530))
    backRidge.addCurve(to: CGPoint(x: 1084, y: 315), control1: CGPoint(x: 640, y: 520), control2: CGPoint(x: 860, y: 420))
    backRidge.addLine(to: CGPoint(x: 1084, y: -60))
    backRidge.addLine(to: CGPoint(x: -60, y: -60))
    backRidge.closeSubpath()
    context.saveGState()
    context.addPath(backRidge)
    context.clip()
    let backColor = variant == .tinted ? color(0x161616, alpha: 0.7) : variant == .dark ? color(0x151E3E, alpha: 0.55) : color(0x25356B, alpha: 0.55)
    context.setFillColor(backColor)
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 620))
    context.restoreGState()

    // The day as a hill: a slow climb, a late peak, then down to bed.
    let ridge = CGMutablePath()
    ridge.move(to: CGPoint(x: -60, y: 392))
    ridge.addCurve(to: CGPoint(x: 640, y: 566), control1: CGPoint(x: 200, y: 420), control2: CGPoint(x: 400, y: 566))
    ridge.addCurve(to: CGPoint(x: 1084, y: 200), control1: CGPoint(x: 850, y: 566), control2: CGPoint(x: 960, y: 380))
    let hill = ridge.mutableCopy()!
    hill.addLine(to: CGPoint(x: 1084, y: -60))
    hill.addLine(to: CGPoint(x: -60, y: -60))
    hill.closeSubpath()
    context.saveGState()
    context.addPath(hill)
    context.clip()
    let ground: [CGColor] = variant == .tinted
        ? [color(0x262626), color(0x0B0B0B)]
        : variant == .dark ? [color(0x121936), color(0x070A16)] : [color(0x1D2854), color(0x0E142D)]
    context.drawLinearGradient(gradient(ground, [0, 1]), start: CGPoint(x: 0, y: 566), end: .zero, options: [])
    if variant != .tinted {
        // Soft sunlit/moonlit veil clinging just under the ridge line.
        let ridgeGlow = ridge.copy(strokingWithWidth: 90, lineCap: .round, lineJoin: .round, miterLimit: 1)
        context.saveGState()
        context.addPath(ridgeGlow)
        context.clip()
        context.drawLinearGradient(
            gradient([color(0xFFD99D, alpha: 0.16), color(0x000000, alpha: 0)], [0, 1]),
            start: CGPoint(x: 0, y: 580), end: CGPoint(x: 0, y: 340), options: []
        )
        context.restoreGState()
    }
    context.restoreGState()

    // Subtle atmospheric moon aura.
    if variant != .tinted {
        let glow = gradient(
            [color(0xFFE7BA, alpha: 0.34), color(0xBFD0FF, alpha: 0.08), color(0x000000, alpha: 0)],
            [0, 0.55, 1]
        )
        context.drawRadialGradient(glow, startCenter: moon, startRadius: radius * 0.65, endCenter: moon, endRadius: radius * 2.15, options: [])
    }

    // The line of the day, warm at the top and cool toward bedtime.
    context.saveGState()
    context.addPath(ridge.copy(strokingWithWidth: 28, lineCap: .round, lineJoin: .round, miterLimit: 1))
    context.clip()
    let line: [CGColor] = variant == .tinted
        ? [color(0xE8E8E8), color(0x787878)]
        : [color(0xFFD99D), color(0xEBB78B), color(0x9BB2F0)]
    context.drawLinearGradient(gradient(line, variant == .tinted ? [0, 1] : [0, 0.5, 1]), start: CGPoint(x: 0, y: 580), end: CGPoint(x: 0, y: 240),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    // Moon unlit disc with Earthshine shading.
    let disc = CGRect(x: moon.x - radius, y: moon.y - radius, width: radius * 2, height: radius * 2)
    context.saveGState()
    context.addEllipse(in: disc)
    context.clip()
    let earthshine: [CGColor] = variant == .tinted
        ? [color(0x464646), color(0x282828)]
        : [color(0x435089), color(0x27315A)]
    context.drawLinearGradient(
        gradient(earthshine, [0, 1]),
        start: CGPoint(x: moon.x - radius, y: moon.y + radius),
        end: CGPoint(x: moon.x + radius, y: moon.y - radius),
        options: []
    )
    context.restoreGState()

    // Subtle dark-limb hairline rim.
    context.setStrokeColor(color(0xFFFFFF, alpha: variant == .tinted ? 0.16 : 0.12))
    context.setLineWidth(2.5)
    context.strokeEllipse(in: disc.insetBy(dx: 1.25, dy: 1.25))

    // The lit limb: half the disc, less an ellipse for the curve of the shadow, with subtle maria.
    context.saveGState()
    context.translateBy(x: moon.x, y: moon.y)
    context.rotate(by: .pi / 9)
    let lit = CGMutablePath()
    lit.addArc(center: .zero, radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    for step in 0...80 {
        let angle = CGFloat.pi / 2 - .pi * CGFloat(step) / 80
        lit.addLine(to: CGPoint(x: radius * 0.40 * cos(angle), y: radius * sin(angle)))
    }
    lit.closeSubpath()
    context.addPath(lit)
    context.clip()
    let litColors: [CGColor] = variant == .tinted
        ? [color(0xFFFFFF), color(0xDCDCDC)]
        : [color(0xFFFDF4), color(0xF6E5BD), color(0xDEC392)]
    context.drawRadialGradient(
        gradient(litColors, variant == .tinted ? [0, 1] : [0, 0.55, 1]),
        startCenter: CGPoint(x: radius * 0.52, y: radius * 0.25),
        startRadius: 0,
        endCenter: CGPoint(x: radius * 0.2, y: 0),
        endRadius: radius * 1.15,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    if variant != .tinted {
        context.setFillColor(color(0xAA9269, alpha: 0.16))
        for (mx, my, mw, mh) in [
            (0.45, 0.24, 0.34, 0.28),
            (0.56, -0.22, 0.28, 0.24),
            (0.32, -0.45, 0.22, 0.18),
        ] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            context.fillEllipse(in: CGRect(x: radius * mx, y: radius * my, width: radius * mw, height: radius * mh))
        }
    }
    context.restoreGState()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let folder = "App/Resources/Assets.xcassets/AppIcon.appiconset/"
for variant in Variant.allCases {
    try draw(variant).write(to: URL(fileURLWithPath: folder + variant.rawValue + ".png"))
}
