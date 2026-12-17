// Draws the app icon: a night (violet bar) and the day that follows it (amber curve).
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

    let background: [UInt32] = switch variant {
    case .light: [0x3B2F8F, 0x171233]
    case .dark: [0x1B1834, 0x0E0C1F]
    case .tinted: [0x1C1C1C, 0x000000]
    }
    context.drawLinearGradient(gradient(background, [0, 1]), start: CGPoint(x: 0, y: 1024), end: .zero, options: [])

    // The night.
    context.setFillColor(color(variant == .tinted ? 0x9A9A9A : 0x9A8CFA))
    context.addPath(CGPath(roundedRect: CGRect(x: 130, y: 252, width: 380, height: 92), cornerWidth: 46, cornerHeight: 46, transform: nil))
    context.fillPath()

    // The day: rises after waking, peaks late, then falls.
    let curve = CGMutablePath()
    curve.move(to: CGPoint(x: 176, y: 498))
    curve.addCurve(to: CGPoint(x: 648, y: 742), control1: CGPoint(x: 350, y: 520), control2: CGPoint(x: 470, y: 742))
    curve.addCurve(to: CGPoint(x: 848, y: 452), control1: CGPoint(x: 752, y: 742), control2: CGPoint(x: 800, y: 600))
    context.addPath(curve.copy(strokingWithWidth: 92, lineCap: .round, lineJoin: .round, miterLimit: 1))
    context.clip()
    let day: [UInt32] = variant == .tinted ? [0x8C8C8C, 0xFFFFFF] : [0x7D93B2, 0xF2AE4B]
    context.drawLinearGradient(gradient(day, [0, 1]), start: CGPoint(x: 0, y: 430), end: CGPoint(x: 0, y: 720),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let folder = "App/Resources/Assets.xcassets/AppIcon.appiconset/"
for variant in Variant.allCases {
    try draw(variant).write(to: URL(fileURLWithPath: folder + variant.rawValue + ".png"))
}
