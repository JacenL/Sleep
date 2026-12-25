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
        /// Undyed wool for the shortest nights, then weld, then more dips in the indigo. Each step changes hue as well as
        /// depth, so neighbours can be told apart in a row a few points high (`PaletteTests`).
        static let shades: [UInt32] = [0xFBE2A4, 0xB0DDB2, 0x76CACA, 0x62A4E0, 0x3C76E0]
    }

    static let stitch: CGFloat = 4.4

    /// Safe off the main thread. A year is about 30,000 stitches, so it is drawn once and kept as a picture.
    /// `plainGround` leaves out the undyed stitches, so on a blanket of thin rows only sleep has texture.
    static func image(_ rows: [Row], width: CGFloat, rowHeight: CGFloat, scale: CGFloat, stitch: CGFloat = stitch, plainGround: Bool = false) -> UIImage {
        let size = CGSize(width: width, height: max(1, rowHeight * CGFloat(rows.count)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let columns = max(1, Int((width / stitch).rounded()))
        let w = width / CGFloat(columns)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let ground = Wool.Dye(Yarn.ground)
            context.setFillColor(ground.darker(0.45).cg)
            context.fill(CGRect(origin: .zero, size: size))
            for (index, row) in rows.enumerated() {
                let dyes = (0..<columns).map { column -> Wool.Dye? in
                    let middle = (Double(column) + 0.5) / Double(columns)
                    if let shade = row.shade, row.spans.contains(where: { $0.contains(middle) }) { return Wool.Dye(Yarn.shades[shade]) }
                    return row.isMissing ? Wool.Dye(Yarn.missing) : plainGround ? nil : ground
                }
                Wool.course(dyes, y: CGFloat(index) * rowHeight, height: rowHeight, stitch: w, seed: index, relief: plainGround ? 0.6 : 1, in: context)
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

/// A length of knitting in one colour, on the page's own ground. Recorded sleep is plain. Estimated sleep has flecks of a
/// paler yarn worked in, where both kinds appear together. When everything on a chart is an estimate, the caption says so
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
            let dye = Wool.Dye(color, in: context.environment), fleck = dye.toward(Wool.Dye(Palette.background, in: context.environment), 0.5)
            context.withCGContext { cg in
                cg.clip(to: CGRect(origin: .zero, size: size))
                cg.setFillColor(dye.darker(0.24).cg)
                cg.fill(CGRect(origin: .zero, size: size))
                for course in 0..<courses {
                    let dyes = (0..<columns).map { column -> Wool.Dye? in striped && (column + course * 2) % 4 == 0 ? fleck : dye }
                    Wool.course(dyes, y: CGFloat(course) * h, height: h, stitch: w, seed: course, relief: 0.5, in: cg)
                }
            }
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
    /// The first time this night is seen it is knitted slowly, and the stitches can be felt.
    var isNew = false
    private var seconds: Double { isNew ? 1.9 : 0.9 }
    @State private var width: CGFloat = 0
    @State private var knitted = 0.0
    @State private var finished = false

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
                        .overlay(alignment: .leading) {
                            if !reduceMotion { NeedlePair().offset(x: width * knitted - 34, y: 2).opacity(finished ? 0 : 1) }
                        }
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration: seconds)) { knitted = 1 }
                withAnimation(.easeOut(duration: 0.35).delay(seconds)) { finished = true }
            }
            .task {
                guard isNew, !reduceMotion else { return }
                let tap = UIImpactFeedbackGenerator(style: .soft)
                // No two quite the same, as with real needles.
                for _ in 0..<16 {
                    tap.impactOccurred(intensity: .random(in: 0.25...0.5))
                    try? await Task.sleep(for: .seconds(seconds / 17 * .random(in: 0.8...1.2)))
                    if Task.isCancelled { return }
                }
            }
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

/// Two needle tips crossing at the stitch being made.
private struct NeedlePair: View {
    var body: some View {
        ZStack {
            ForEach([-24.0, 28.0], id: \.self) { lean in
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0xE2BA82), Color(hex: 0xA97B48)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 5, height: 74)
                    .offset(y: -30)
                    .rotationEffect(.degrees(lean), anchor: UnitPoint(x: 0.5, y: 1))
            }
        }
        .frame(width: 68, height: 26, alignment: .bottom)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 2)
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
