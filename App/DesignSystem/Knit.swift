import SwiftUI
import UIKit

/// Draws rows of stocking stitch. Each stitch is two leaning strands, and each row tucks under the one above it.
enum Knit {
    struct Row: Sendable {
        /// Where the coloured yarn runs, as fractions of the width.
        var spans: [Range<Double>] = []
        /// Index into `Yarn.shades`. Nil leaves the row undyed.
        var shade: Int?
        /// A date with nothing recorded is knitted in plain grey.
        var isMissing = false
    }

    /// The blanket keeps its own colours in light and dark mode, like the object it is.
    enum Yarn {
        static let ground: UInt32 = 0x232B43
        static let missing: UInt32 = 0x343C55
        /// Undyed wool for the shortest nights, then more dips in the indigo.
        static let shades: [UInt32] = [0xEBDFC8, 0xC3CFDF, 0x98B1E0, 0x7090DD, 0x5271D2]
    }

    static let stitch: CGFloat = 4.4

    private static func color(_ hex: UInt32, toward other: UInt32 = 0, by amount: Double = 0) -> CGColor {
        func channel(_ shift: UInt32) -> CGFloat {
            let (a, b) = (Double(hex >> shift & 255) / 255, Double(other >> shift & 255) / 255)
            return a + (b - a) * amount
        }
        return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }

    /// Safe off the main thread. A year is about 30,000 stitches, so it is drawn once and kept as a picture.
    static func image(_ rows: [Row], width: CGFloat, rowHeight: CGFloat, scale: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: max(1, rowHeight * CGFloat(rows.count)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let columns = max(1, Int((width / stitch).rounded()))
        let w = width / CGFloat(columns)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(color(Yarn.ground, by: 0.4))
            context.fill(CGRect(origin: .zero, size: size))
            for (index, row) in rows.enumerated() {
                let y = CGFloat(index) * rowHeight
                // One path per strand and yarn keeps this to a few fills a row.
                var strands: [UInt32: (left: CGMutablePath, right: CGMutablePath)] = [:]
                for column in 0..<columns {
                    let middle = (Double(column) + 0.5) / Double(columns)
                    let dyed = row.spans.contains { $0.contains(middle) }
                    let yarn = if dyed, let shade = row.shade { Yarn.shades[shade] } else { row.isMissing ? Yarn.missing : Yarn.ground }
                    let paths = strands[yarn] ?? (CGMutablePath(), CGMutablePath())
                    let center = (CGFloat(column) + 0.5) * w
                    strand(paths.left, center, y, w, rowHeight, -1)
                    strand(paths.right, center, y, w, rowHeight, 1)
                    strands[yarn] = paths
                }
                for (yarn, paths) in strands {
                    context.addPath(paths.left)
                    context.setFillColor(color(yarn, toward: 0xFFFFFF, by: 0.08))
                    context.fillPath()
                    context.addPath(paths.right)
                    context.setFillColor(color(yarn, by: 0.08))
                    context.fillPath()
                }
            }
        }
    }

    private static func strand(_ path: CGMutablePath, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ side: CGFloat) {
        let outer = x + side * w * 0.49
        path.move(to: CGPoint(x: outer, y: y - h * 0.26))
        path.addCurve(to: CGPoint(x: x + side * w * 0.03, y: y + h * 1.02),
                      control1: CGPoint(x: outer + side * w * 0.02, y: y + h * 0.34), control2: CGPoint(x: x + side * w * 0.32, y: y + h * 0.76))
        path.addCurve(to: CGPoint(x: x + side * w * 0.15, y: y - h * 0.14),
                      control1: CGPoint(x: x + side * w * 0.01, y: y + h * 0.5), control2: CGPoint(x: x + side * w * 0.05, y: y + h * 0.12))
        path.closeSubpath()
    }
}

/// A wooden needle holding the newest row: the blanket is never finished.
struct KnittingNeedle: View {
    var body: some View {
        HStack(spacing: -2) {
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0xEBCFA0), Color(hex: 0xB98C57)], startPoint: .top, endPoint: .bottom))
                .frame(height: 4)
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0xEBCFA0), Color(hex: 0xA97B48)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 11, height: 11)
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1.5)
        .accessibilityHidden(true)
    }
}
