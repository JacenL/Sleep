// Draws the app icon: the day's predicted curve as a hill, with the moon on its peak.
// Run from the repository root: swift Tools/make_icon.swift
import AppKit

enum Variant: String, CaseIterable { case light = "AppIcon", dark = "AppIcon-dark", tinted = "AppIcon-tinted" }

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ variant: Variant) -> Data {
    let side = 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // App Store icons may not carry an alpha channel.
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func gradient(_ colors: [UInt32], _ stops: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors.map(color) as CFArray, locations: stops)!
    }

    let sky: [UInt32] = switch variant {
    case .light: [0x1B2348, 0x3A4C93]
    case .dark: [0x0B0E1C, 0x1D274F]
    case .tinted: [0x000000, 0x1C1C1C]
    }
    context.drawLinearGradient(gradient(sky, [0, 1]), start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 0, y: 250), options: [.drawsAfterEndLocation])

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
    let ground: [UInt32] = variant == .tinted ? [0x2E2E2E, 0x0C0C0C] : variant == .dark ? [0x141B38, 0x0A0D1B] : [0x1F2A58, 0x141A38]
    context.drawLinearGradient(gradient(ground, [0, 1]), start: CGPoint(x: 0, y: 566), end: .zero, options: [])
    context.restoreGState()

    // The moon stands just off the peak, a crescent lit from the right.
    let moon = CGPoint(x: 640, y: 566)
    let radius: CGFloat = 158
    if variant != .tinted {
        let glow = CGGradient(colorsSpace: space, colors: [color(0xFFE3B0).copy(alpha: 0.42)!, color(0xFFE3B0).copy(alpha: 0)!] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(glow, startCenter: moon, startRadius: radius * 0.8, endCenter: moon, endRadius: radius * 2.3, options: [])
    }

    // The line of the day, warm at the top and cool toward bedtime.
    context.saveGState()
    context.addPath(ridge.copy(strokingWithWidth: 30, lineCap: .round, lineJoin: .round, miterLimit: 1))
    context.clip()
    let line: [UInt32] = variant == .tinted ? [0xE0E0E0, 0x707070] : [0xFFD596, 0xE9B68E, 0x9FB4EE]
    context.drawLinearGradient(gradient(line, variant == .tinted ? [0, 1] : [0, 0.5, 1]), start: CGPoint(x: 0, y: 580), end: CGPoint(x: 0, y: 260),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    let disc = CGRect(x: moon.x - radius, y: moon.y - radius, width: radius * 2, height: radius * 2)
    context.setFillColor(color(variant == .tinted ? 0x3C3C3C : 0x445088))
    context.fillEllipse(in: disc)
    // The lit limb: half the disc, less an ellipse for the curve of the shadow.
    context.saveGState()
    context.translateBy(x: moon.x, y: moon.y)
    context.rotate(by: .pi / 9)
    let lit = CGMutablePath()
    lit.addArc(center: .zero, radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    for step in 0...60 {
        let angle = CGFloat.pi / 2 - .pi * CGFloat(step) / 60
        lit.addLine(to: CGPoint(x: radius * 0.42 * cos(angle), y: radius * sin(angle)))
    }
    lit.closeSubpath()
    context.setFillColor(color(variant == .tinted ? 0xFFFFFF : 0xFFE9C4))
    context.addPath(lit)
    context.fillPath()
    context.restoreGState()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let folder = "App/Resources/Assets.xcassets/AppIcon.appiconset/"
for variant in Variant.allCases {
    try draw(variant).write(to: URL(fileURLWithPath: folder + variant.rawValue + ".png"))
}
