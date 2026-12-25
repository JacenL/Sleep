// Draws the app icon: a few rows of knitted sleep, with one stitch of the day's yarn worked in.
// Run from the repository root: swift Tools/make_icon.swift
import AppKit

enum Variant: String, CaseIterable { case light = "AppIcon", dark = "AppIcon-dark", tinted = "AppIcon-tinted" }

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ variant: Variant) -> Data {
    let side = 1024
    // App Store icons may not carry an alpha channel.
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(color(variant == .light ? 0x18283A : variant == .dark ? 0x0C1310 : 0x000000))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))

    // The blanket's own yarns, longest night at the bottom.
    let rows: [UInt32] = switch variant {
    case .light: [0x4B7FBC, 0x6F9DC4, 0x4B7FBC, 0x9DBBCB, 0x6F9DC4, 0x4B7FBC, 0x6F9DC4, 0x4B7FBC]
    case .dark: [0x2F5688, 0x47719A, 0x2F5688, 0x6D8C9E, 0x47719A, 0x2F5688, 0x47719A, 0x2F5688]
    case .tinted: [0x6A6A6A, 0x868686, 0x6A6A6A, 0x9C9C9C, 0x868686, 0x6A6A6A, 0x868686, 0x6A6A6A]
    }
    let marigold: UInt32 = variant == .tinted ? 0xFFFFFF : 0xF2A63C
    let (width, height) = (CGFloat(side) / 4, CGFloat(150))
    // From the top down, so each stitch comes out of the one below it.
    for row in (0..<rows.count).reversed() {
        for column in 0..<4 {
            let yarn = color(row == 4 && column == 2 ? marigold : rows[row])
            let foot = CGPoint(x: (CGFloat(column) + 0.5) * width, y: CGFloat(row) * height - 52)
            for lean in [-1.0, 1.0] as [CGFloat] {
                // One arm of the V: a fat strand, lying at the slant of stocking stitch.
                let start = CGPoint(x: foot.x + lean * 36, y: foot.y)
                let end = CGPoint(x: foot.x + lean * 88, y: foot.y + 178)
                let arm = CGMutablePath()
                arm.move(to: start)
                arm.addQuadCurve(to: end, control: CGPoint(x: start.x + lean * 40, y: foot.y + 74))
                let strand = arm.copy(strokingWithWidth: 74, lineCap: .round, lineJoin: .round, miterLimit: 1)
                // The dark edge is what separates one strand from the next.
                context.setFillColor(yarn.darker(0.5))
                context.addPath(arm.copy(strokingWithWidth: 86, lineCap: .round, lineJoin: .round, miterLimit: 1))
                context.fillPath()
                context.setFillColor(yarn)
                context.addPath(strand)
                context.fillPath()
                // The twist runs along the strand, not across it.
                context.saveGState()
                context.addPath(strand)
                context.clip()
                context.setStrokeColor(yarn.darker(0.8))
                context.setLineWidth(8)
                context.setLineCap(.round)
                for step in -1..<5 {
                    let y = foot.y + CGFloat(step) * 56
                    context.move(to: CGPoint(x: foot.x + lean * (CGFloat(step) * 16 + 2), y: y - 40))
                    context.addLine(to: CGPoint(x: foot.x + lean * (CGFloat(step) * 16 + 92), y: y + 56))
                }
                context.strokePath()
                context.restoreGState()
            }
        }
    }
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

extension CGColor {
    func darker(_ by: CGFloat) -> CGColor {
        let c = components!
        return CGColor(srgbRed: c[0] * by, green: c[1] * by, blue: c[2] * by, alpha: 1)
    }
}

let folder = "App/Resources/Assets.xcassets/KnitIcon.appiconset/"
for variant in Variant.allCases {
    try draw(variant).write(to: URL(fileURLWithPath: folder + variant.rawValue + ".png"))
}
