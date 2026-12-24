import SwiftUI
import UIKit

/// Draws rows of stocking stitch. Each stitch is two leaning strands, and each row tucks under the one above it.
/// Knitting always means sleep that was recorded. What is only predicted is loose thread (`YarnDay`).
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
        static let ground: UInt32 = 0x26332B
        static let missing: UInt32 = 0x3D4B42
        /// Undyed wool for the shortest nights, then more dips in the indigo.
        static let shades: [UInt32] = [0xEADFC9, 0xC8D3D3, 0x9DBBCB, 0x6F9DC4, 0x4B7FBC]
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
    static func image(_ rows: [Row], width: CGFloat, rowHeight: CGFloat, scale: CGFloat, stitch: CGFloat = stitch) -> UIImage {
        let size = CGSize(width: width, height: max(1, rowHeight * CGFloat(rows.count)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let columns = max(1, Int((width / stitch).rounded()))
        let w = width / CGFloat(columns)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(color(Yarn.ground, by: 0.45))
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

    static func strand(_ path: CGMutablePath, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ side: CGFloat) {
        let outer = x + side * w * 0.49
        path.move(to: CGPoint(x: outer, y: y - h * 0.26))
        path.addCurve(to: CGPoint(x: x + side * w * 0.03, y: y + h * 1.02),
                      control1: CGPoint(x: outer + side * w * 0.02, y: y + h * 0.34), control2: CGPoint(x: x + side * w * 0.32, y: y + h * 0.76))
        path.addCurve(to: CGPoint(x: x + side * w * 0.15, y: y - h * 0.14),
                      control1: CGPoint(x: x + side * w * 0.01, y: y + h * 0.5), control2: CGPoint(x: x + side * w * 0.05, y: y + h * 0.12))
        path.closeSubpath()
    }
}

/// A length of knitting in one colour, on the page's own ground. Recorded sleep is plain. Estimated sleep has flecks of the
/// ground worked in, where both kinds appear together. When everything on a chart is an estimate, the caption says so
/// once and the knitting stays plain (DESIGN.md, "Measured vs predicted").
struct SleepBar: View {
    var striped = false
    var stitch: CGFloat = 8
    var color = Palette.sleep

    var body: some View {
        Canvas { context, size in
            let courses = max(1, Int((size.height / (stitch * 0.95)).rounded()))
            let columns = max(1, Int((size.width / stitch).rounded()))
            let (w, h) = (size.width / CGFloat(columns), size.height / CGFloat(courses))
            let left = CGMutablePath(), right = CGMutablePath(), flecks = CGMutablePath()
            for course in 0..<courses {
                for column in 0..<columns {
                    let x = (CGFloat(column) + 0.5) * w, y = CGFloat(course) * h
                    if striped, (column + course * 2) % 4 == 0 {
                        Knit.strand(flecks, x, y, w, h, -1)
                        Knit.strand(flecks, x, y, w, h, 1)
                    } else {
                        Knit.strand(left, x, y, w, h, -1)
                        Knit.strand(right, x, y, w, h, 1)
                    }
                }
            }
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.mix(with: .black, by: 0.42)))
            context.fill(Path(left), with: .color(color.mix(with: .white, by: 0.08)))
            context.fill(Path(right), with: .color(color.mix(with: .black, by: 0.08)))
            context.fill(Path(flecks), with: .color(Palette.background))
        }
    }
}

/// One night across the full width of the screen in stitches large enough to count.
struct NightBand: View {
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What was recorded. Nil knits the band in plain grey.
    let span: [Range<Double>]
    let shade: Int?
    var courses = 2
    @State private var width: CGFloat = 0
    @State private var knitted = 0.0

    static let stitch: CGFloat = 12
    static let course: CGFloat = 13

    var body: some View {
        Color.clear
            .frame(height: CGFloat(courses) * Self.course)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .leading) {
                if width > 0 {
                    let row = Knit.Row(spans: span, shade: shade, isMissing: shade == nil)
                    Image(uiImage: Knit.image(Array(repeating: row, count: courses), width: width, rowHeight: Self.course, scale: scale, stitch: Self.stitch))
                        .mask(alignment: .leading) { Rectangle().frame(width: width * (reduceMotion ? 1 : knitted)) }
                }
            }
            .onAppear { withAnimation(.easeInOut(duration: 0.8)) { knitted = 1 } }
            .accessibilityHidden(true)
    }
}

/// A night that is only planned: the empty stitches of a pattern chart, waiting for yarn.
struct PlannedBand: View {
    let span: Range<Double>
    var courses = 2

    var body: some View {
        Canvas { context, size in
            let columns = max(1, Int((size.width / NightBand.stitch).rounded()))
            let w = size.width / CGFloat(columns)
            var planned = Path(), rest = Path()
            for course in 0..<courses {
                for column in 0..<columns {
                    let x = (CGFloat(column) + 0.5) * w, y = CGFloat(course) * NightBand.course
                    var stitch = Path()
                    stitch.move(to: CGPoint(x: x - w * 0.32, y: y + 2))
                    stitch.addLine(to: CGPoint(x: x, y: y + NightBand.course - 2.5))
                    stitch.addLine(to: CGPoint(x: x + w * 0.32, y: y + 2))
                    if span.contains((Double(column) + 0.5) / Double(columns)) { planned.addPath(stitch) } else { rest.addPath(stitch) }
                }
            }
            let line = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            context.stroke(rest, with: .color(Palette.secondaryText.opacity(0.28)), style: line)
            context.stroke(planned, with: .color(Palette.sleep), style: line)
        }
        .frame(height: CGFloat(courses) * NightBand.course)
        .accessibilityHidden(true)
    }
}

/// A wooden needle holding the newest row: the blanket is never finished.
struct KnittingNeedle: View {
    var body: some View {
        HStack(spacing: -2) {
            Capsule().fill(Color(hex: 0xC99B62)).frame(height: 5)
            Circle().fill(Color(hex: 0xA97B48)).frame(width: 13, height: 13)
        }
        .accessibilityHidden(true)
    }
}
