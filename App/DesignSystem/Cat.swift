import SwiftUI

/// How the cat holds itself. Every value slides, so it can sink from sitting up to asleep under a moving finger.
struct CatPose: Equatable, Sendable {
    /// 0 sits up straight, about 0.55 is a loaf, 1 is asleep with its chin on its paws.
    var rest = 0.0
    /// 0 shut, 1 wide open.
    var eyes = 1.0
    /// Where it is looking, from -1 to 1 across and down.
    var look = CGPoint.zero
    /// Eyes shut and cheeks up, from being stroked.
    var bliss = 0.0
}

enum CatCoat: String, CaseIterable, Identifiable, Sendable {
    case grey, ginger, black, cream
    var id: String { rawValue }
    var title: String {
        switch self {
        case .grey: "Grey tabby"
        case .ginger: "Ginger"
        case .black: "Black"
        case .cream: "Cream"
        }
    }

    struct Colors { let base, dark, light, eye, line: Color }
    var colors: Colors {
        switch self {
        case .grey: Colors(base: Color(hex: 0x8D9491), dark: Color(hex: 0x5E6664), light: Color(hex: 0xE3E0D6), eye: Color(hex: 0xC9D27A), line: Color(hex: 0x2B302E))
        case .ginger: Colors(base: Color(hex: 0xC98552), dark: Color(hex: 0x9C5A2E), light: Color(hex: 0xF2E0C8), eye: Color(hex: 0xB9CE86), line: Color(hex: 0x3B2415))
        case .black: Colors(base: Color(hex: 0x444A4A), dark: Color(hex: 0x2B3030), light: Color(hex: 0x646B69), eye: Color(hex: 0xE3C458), line: Color(hex: 0x0F1212))
        case .cream: Colors(base: Color(hex: 0xE2D2B6), dark: Color(hex: 0xB99C77), light: Color(hex: 0xF7EFE0), eye: Color(hex: 0x8DB4C9), line: Color(hex: 0x4A3A2A))
        }
    }
}

/// A felted cat, drawn from a handful of soft shapes on a 132 by 112 pt field that stands on its lower edge.
/// Its tail hangs below that edge while it is awake, and wraps round it when it sleeps.
///
/// Felt is slow to draw, so the body, tail, head and face are separate pictures. A blink redraws the face alone, a swish
/// the tail alone, and a glance or a breath only moves pictures that are already drawn.
struct CatFigure: View, Animatable {
    var pose: CatPose
    var coat: CatCoat
    var width: CGFloat = 132
    /// From -1 breathed out to 1 breathed in.
    var breath = 0.0
    /// Where the hanging tail has swung to, in points.
    var swing = 0.0

    static let size = CGSize(width: 132, height: 112)
    /// Room under the feet for the tail.
    static let hang: CGFloat = 34
    /// Where the feet are, from the left.
    fileprivate static let middle: CGFloat = 62

    typealias Pair = AnimatablePair
    nonisolated var animatableData: Pair<Pair<Double, Double>, Pair<CGPoint.AnimatableData, Double>> {
        get { Pair(Pair(pose.rest, pose.eyes), Pair(pose.look.animatableData, pose.bliss)) }
        set {
            pose.rest = newValue.first.first
            pose.eyes = newValue.first.second
            pose.look.animatableData = newValue.second.first
            pose.bliss = newValue.second.second
        }
    }

    var body: some View {
        let shape = CatShape(rest: pose.rest), s = width / Self.size.width, whole = CGSize(width: Self.size.width, height: Self.size.height + Self.hang)
        let look = CGPoint(x: max(-1, min(1, pose.look.x)), y: max(-1, min(1, pose.look.y))), awake = shape.awake
        let neck = UnitPoint(x: (Self.middle + shape.head.x) / whole.width, y: (Self.size.height + shape.head.y) / whole.height)
        ZStack {
            // Behind it while it hangs, in front once it has curled round.
            CatTail(shape: shape, coat: coat, swing: swing * (1 - shape.rest)).equatable().zIndex(shape.rest < 0.3 ? 0 : 2)
            CatBody(shape: shape, coat: coat).equatable()
                .scaleEffect(y: 1 + breath * shape.mix(0.011, 0.02, 0.045), anchor: UnitPoint(x: 0.5, y: Self.size.height / whole.height))
                .zIndex(1)
            ZStack {
                CatHead(shape: shape, coat: coat, bliss: pose.bliss).equatable()
                CatFace(shape: shape, coat: coat, eyes: pose.eyes, look: look, bliss: pose.bliss).equatable()
            }
            .rotationEffect(.degrees(look.x * 5 * awake), anchor: neck)
            .offset(x: look.x * 2.4 * awake * s, y: (look.y * 1.6 * awake - breath * shape.mix(0.5, 0.7, 1.05)) * s)
            .zIndex(3)
        }
        .frame(width: width, height: whole.height * s)
    }
}

/// The measurements that follow from how far it has settled.
private struct CatShape: Equatable {
    let rest: Double
    init(rest: Double) { self.rest = min(1, max(0, rest)) }

    /// Sitting, loafing and sleeping, joined smoothly.
    func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CGFloat {
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        return rest < 0.55 ? a + (b - a) * ease(rest / 0.55) : b + (c - b) * ease((rest - 0.55) / 0.45)
    }
    var half: CGFloat { mix(29, 41, 47) }
    var tall: CGFloat { mix(64, 42, 33) }
    var shoulder: CGFloat { mix(15, 27, 30) }
    var head: CGPoint { CGPoint(x: mix(0, 0, -15), y: -mix(79, 51, 21)) }
    var awake: CGFloat { 1 - mix(0, 0.3, 1) }
    /// Its head leans over as it falls asleep, in degrees.
    var tilt: CGFloat { mix(0, 0, -7) }
}

/// One picture of the cat. The origin is between its feet, with y still pointing down.
private struct CatLayer: View {
    let draw: (GraphicsContext) -> Void
    var body: some View {
        Canvas { context, size in
            var context = context
            context.scaleBy(x: size.width / CatFigure.size.width, y: size.width / CatFigure.size.width)
            context.translateBy(x: CatFigure.middle, y: CatFigure.size.height)
            draw(context)
        }
    }
}

private struct CatBody: View, Equatable {
    let shape: CatShape
    let coat: CatCoat

    var body: some View {
        CatLayer { context in
            let c = coat.colors, (half, tall, shoulder) = (shape.half, shape.tall, shape.shoulder)
            // Where it sits.
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 3))
                layer.fill(Path(ellipseIn: CGRect(x: -half - 3, y: -5, width: half * 2 + 8, height: 9)), with: .color(.black.opacity(0.28)))
            }
            // A pear that settles into a loaf.
            let out = shape.mix(11, 13, 16), down = shape.mix(16, 8, 4)
            var body = Path()
            body.move(to: CGPoint(x: -half + 8, y: 0))
            body.addCurve(to: CGPoint(x: -shoulder, y: -tall), control1: CGPoint(x: -half - 11, y: -2), control2: CGPoint(x: -shoulder - out, y: -tall + down))
            body.addCurve(to: CGPoint(x: shoulder, y: -tall), control1: CGPoint(x: -shoulder * 0.5, y: -tall - 7), control2: CGPoint(x: shoulder * 0.5, y: -tall - 7))
            body.addCurve(to: CGPoint(x: half - 8, y: 0), control1: CGPoint(x: shoulder + out, y: -tall + down), control2: CGPoint(x: half + 11, y: -2))
            body.closeSubpath()
            felt(body, c.base, c, context) { inner in
                // Tabby bars down each flank.
                for side in [-1.0, 1.0] {
                    for (i, at) in [0.30, 0.50, 0.70].enumerated() {
                        var bar = Path()
                        let y = -tall * at
                        let reach = half * (0.98 - 0.13 * CGFloat(i))
                        bar.move(to: CGPoint(x: side * (reach + 8), y: y - 3))
                        bar.addQuadCurve(to: CGPoint(x: side * (reach - 15 + CGFloat(i) * 2), y: y + 3), control: CGPoint(x: side * (reach - 3), y: y - 4))
                        inner.stroke(bar, with: .color(c.dark.opacity(0.75)), style: StrokeStyle(lineWidth: 4.2 - CGFloat(i) * 0.5, lineCap: .round))
                    }
                }
                // A pale bib, which disappears under the chin as it lies down.
                let bib = shape.mix(1, 0.75, 0.2)
                inner.fill(Path(ellipseIn: CGRect(x: -11 * bib, y: -tall - 2, width: 22 * bib, height: 36 * bib)), with: .color(c.light.opacity(0.95)))
            }
            paws(context, c)
        }
    }

    private func paws(_ context: GraphicsContext, _ c: CatCoat.Colors) {
        let tall = shape.tall
        // Legs show only while it sits up.
        let up = 1 - min(1, shape.rest / 0.4)
        if up > 0 {
            var legs = Path()
            for side in [-1.0, 1.0] {
                legs.move(to: CGPoint(x: side * 13.5, y: -2))
                legs.addQuadCurve(to: CGPoint(x: side * 10, y: -tall * 0.5), control: CGPoint(x: side * 14.5, y: -tall * 0.3))
            }
            legs.move(to: CGPoint(x: 0, y: -1))
            legs.addLine(to: CGPoint(x: 0, y: -tall * 0.36))
            context.stroke(legs, with: .color(c.line.opacity(0.32 * up)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
        for side in [-1.0, 1.0] {
            // Tucked under in a loaf, then reaching out in front to be a pillow.
            let x = side * shape.mix(7.5, 9, 9) + shape.mix(0, 0, -15)
            let paw = Path(ellipseIn: CGRect(x: x - shape.mix(7.2, 8, 9), y: -shape.mix(8.5, 6.5, 8), width: shape.mix(14.4, 16, 18), height: shape.mix(9.5, 7.5, 9)))
            felt(paw, c.light, c, context)
            var toes = Path()
            for toe in [-2.4, 2.4] {
                toes.move(to: CGPoint(x: x + toe, y: -0.6))
                toes.addLine(to: CGPoint(x: x + toe, y: -3.4))
            }
            context.stroke(toes, with: .color(c.line.opacity(0.4)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        }
    }
}

private struct CatTail: View, Equatable {
    let shape: CatShape
    let coat: CatCoat
    let swing: CGFloat

    var body: some View { CatLayer { draw($0) } }

    private func draw(_ context: GraphicsContext) {
        let c = coat.colors, half = shape.half
        let start = CGPoint(x: half - 9, y: -9)
        func along(_ up: CGPoint, _ loaf: CGPoint, _ asleep: CGPoint) -> CGPoint {
            CGPoint(x: shape.mix(up.x, loaf.x, asleep.x), y: shape.mix(up.y, loaf.y, asleep.y))
        }
        let one = along(CGPoint(x: half + 19, y: -13), CGPoint(x: half + 20, y: -14), CGPoint(x: half + 17, y: -12))
        let two = along(CGPoint(x: half + 10 + swing * 0.4, y: 10), CGPoint(x: half + 16, y: 0), CGPoint(x: half - 2, y: 2))
        let end = along(CGPoint(x: half + 14 + swing, y: 27), CGPoint(x: half - 10 + swing * 0.3, y: -4), CGPoint(x: 7, y: -4))
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end, control1: one, control2: two)
        let body = path.strokedPath(StrokeStyle(lineWidth: 10, lineCap: .round))
        felt(body, c.base, c, context) { inner in
            for at in [0.42, 0.6, 0.78] {
                inner.stroke(path.trimmedPath(from: at, to: at + 0.055), with: .color(c.dark.opacity(0.8)), style: StrokeStyle(lineWidth: 12))
            }
            inner.stroke(path.trimmedPath(from: 0.92, to: 1), with: .color(c.dark), style: StrokeStyle(lineWidth: 12, lineCap: .round))
        }
    }
}

private struct CatHead: View, Equatable {
    let shape: CatShape
    let coat: CatCoat
    let bliss: Double

    var body: some View { CatLayer { draw($0) } }

    private func draw(_ context: GraphicsContext) {
        let c = coat.colors
        var context = context
        context.translateBy(x: shape.head.x, y: shape.head.y)
        context.rotate(by: .degrees(shape.tilt))

        // Ears first, so the head covers where they join. They loosen outwards as it relaxes.
        let droop = shape.mix(0, 3, 6) + CGFloat(bliss) * 4
        for side in [-1.0, 1.0] {
            var ear = Path()
            let tip = CGPoint(x: side * (19.5 + droop), y: -30 + droop * 0.9)
            ear.move(to: CGPoint(x: side * 25, y: -5))
            ear.addQuadCurve(to: CGPoint(x: tip.x + side * 1.2, y: tip.y + 1.5), control: CGPoint(x: side * (26.5 + droop * 0.5), y: -19))
            ear.addQuadCurve(to: CGPoint(x: tip.x - side * 2.2, y: tip.y + 0.8), control: CGPoint(x: tip.x - side * 0.2, y: tip.y - 1.6))
            ear.addQuadCurve(to: CGPoint(x: side * 4, y: -17), control: CGPoint(x: side * 11, y: -23))
            ear.closeSubpath()
            felt(ear, c.base, c, context) { inner in
                var pink = Path()
                pink.move(to: CGPoint(x: side * 21.5, y: -8))
                pink.addQuadCurve(to: CGPoint(x: tip.x - side * 0.8, y: tip.y + 6), control: CGPoint(x: side * (23.5 + droop * 0.5), y: -19))
                pink.addQuadCurve(to: CGPoint(x: side * 9.5, y: -15), control: CGPoint(x: side * 13.5, y: -20))
                pink.closeSubpath()
                inner.fill(pink, with: .color(Color(hex: 0xD49A8E).opacity(0.75)))
            }
        }

        var skull = Path()
        skull.move(to: CGPoint(x: 0, y: -20.5))
        skull.addCurve(to: CGPoint(x: 28, y: 2), control1: CGPoint(x: 17, y: -21), control2: CGPoint(x: 27, y: -12))
        skull.addCurve(to: CGPoint(x: 0, y: 18.5), control1: CGPoint(x: 28.5, y: 14), control2: CGPoint(x: 14, y: 18.5))
        skull.addCurve(to: CGPoint(x: -28, y: 2), control1: CGPoint(x: -14, y: 18.5), control2: CGPoint(x: -28.5, y: 14))
        skull.addCurve(to: CGPoint(x: 0, y: -20.5), control1: CGPoint(x: -27, y: -12), control2: CGPoint(x: -17, y: -21))
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 2.2))
            layer.fill(skull.offsetBy(dx: 0, dy: 3), with: .color(.black.opacity(0.22)))
        }
        felt(skull, c.base, c, context) { inner in
            // The tabby's M, and two bars on each cheek.
            for x in [-7.5, 0, 7.5] {
                var bar = Path()
                bar.move(to: CGPoint(x: x, y: -23))
                bar.addLine(to: CGPoint(x: x * 0.72, y: x == 0 ? -10.5 : -12))
                inner.stroke(bar, with: .color(c.dark.opacity(0.85)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            }
            for side in [-1.0, 1.0] {
                for y in [3.0, 8.5] {
                    var bar = Path()
                    bar.move(to: CGPoint(x: side * 30, y: y - 1))
                    bar.addLine(to: CGPoint(x: side * 21.5, y: y))
                    inner.stroke(bar, with: .color(c.dark.opacity(0.7)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                }
            }
            // Muzzle.
            for side in [-1.0, 1.0] {
                inner.fill(Path(ellipseIn: CGRect(x: side * 5.2 - 7.8, y: 3.5, width: 15.6, height: 13)), with: .color(c.light))
            }
        }
    }
}

private struct CatFace: View, Equatable {
    let shape: CatShape
    let coat: CatCoat
    let eyes: Double
    let look: CGPoint
    let bliss: Double

    var body: some View { CatLayer { draw($0) } }

    private func draw(_ context: GraphicsContext) {
        let c = coat.colors
        var context = context
        context.translateBy(x: shape.head.x, y: shape.head.y)
        context.rotate(by: .degrees(shape.tilt))
        let shift = CGPoint(x: look.x * 1.8 * shape.awake, y: look.y * 1.2 * shape.awake)
        context.translateBy(x: shift.x, y: shift.y)
        drawEyes(context, c)

        var nose = Path()
        nose.move(to: CGPoint(x: -2.7, y: 4.4))
        nose.addQuadCurve(to: CGPoint(x: 2.7, y: 4.4), control: CGPoint(x: 0, y: 3.4))
        nose.addQuadCurve(to: CGPoint(x: 0, y: 7.4), control: CGPoint(x: 2.2, y: 7))
        nose.addQuadCurve(to: CGPoint(x: -2.7, y: 4.4), control: CGPoint(x: -2.2, y: 7))
        context.fill(nose, with: .color(Color(hex: 0xB9766B)))
        var mouth = Path()
        let smile = 1.6 + 1.2 * CGFloat(bliss)
        mouth.move(to: CGPoint(x: -4.8, y: 9.4))
        mouth.addQuadCurve(to: CGPoint(x: 0, y: 8.6), control: CGPoint(x: -2.2, y: 9.8 + smile))
        mouth.addQuadCurve(to: CGPoint(x: 4.8, y: 9.4), control: CGPoint(x: 2.2, y: 9.8 + smile))
        context.stroke(mouth, with: .color(c.line.opacity(0.8)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))

        var whiskers = Path()
        for side in [-1.0, 1.0] {
            for (i, dy) in [-1.5, 1.6, 4.4].enumerated() {
                whiskers.move(to: CGPoint(x: side * 11.5, y: 8 + CGFloat(i)))
                whiskers.addQuadCurve(to: CGPoint(x: side * 32, y: 8 + dy * 2), control: CGPoint(x: side * 22, y: 6 + dy * 1.4))
            }
        }
        context.stroke(whiskers, with: .color(c.light.opacity(0.75)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
    }

    private func drawEyes(_ context: GraphicsContext, _ c: CatCoat.Colors) {
        let open = max(0, min(1, eyes)) * (1 - bliss)
        for side in [-1.0, 1.0] {
            let at = CGPoint(x: side * 11.2, y: -2.2)
            guard open > 0.12 else {
                // Shut: a soft curve, turned up when it is being stroked.
                let bend = CGFloat(2.8 - 6 * bliss)
                var lid = Path()
                lid.move(to: CGPoint(x: at.x - 5, y: at.y + (bliss > 0.5 ? 1.6 : 0)))
                lid.addQuadCurve(to: CGPoint(x: at.x + 5, y: at.y + (bliss > 0.5 ? 1.6 : 0)), control: CGPoint(x: at.x, y: at.y + bend * 1.6))
                context.stroke(lid, with: .color(c.line), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                continue
            }
            let eye = Path(ellipseIn: CGRect(x: at.x - 5.2, y: at.y - 5.4, width: 10.4, height: 10.8))
            // The lid comes down over a round eye. Squashing the eye instead looks cross.
            let edge = at.y - 5.4 + 6.4 * (1 - open)
            // The outer corner sinks first, which reads as sleepy.
            let sink = side * 1.2 * min(1, (1 - open) * 2)
            var seen = Path()
            seen.move(to: CGPoint(x: at.x - 8, y: edge + 3 - sink))
            seen.addQuadCurve(to: CGPoint(x: at.x + 8, y: edge + 3 + sink), control: CGPoint(x: at.x, y: edge - 5))
            // The lower lid rises to meet it, as a contented cat's does. A falling lid alone looks bored or cross.
            let low = at.y + 9 - 8.4 * min(1, (1 - open) * 1.5)
            seen.addLine(to: CGPoint(x: at.x + 8, y: low + 3))
            seen.addQuadCurve(to: CGPoint(x: at.x - 8, y: low + 3), control: CGPoint(x: at.x, y: low - 3.4))
            seen.closeSubpath()
            var inner = context
            inner.clip(to: seen)
            inner.stroke(eye, with: .color(c.line), lineWidth: 1.7)
            inner.clip(to: eye)
            inner.fill(eye, with: .color(c.eye))
            let pupil = CGPoint(x: at.x + look.x * 1.7, y: at.y + look.y * 1.5)
            inner.fill(Path(ellipseIn: CGRect(x: pupil.x - 3.2, y: pupil.y - 4.5, width: 6.4, height: 9)), with: .color(c.line))
            inner.fill(Path(ellipseIn: CGRect(x: pupil.x + 0.1, y: pupil.y - 3.3, width: 2.4, height: 2.6)), with: .color(.white.opacity(0.95)))
            if open < 0.97 {
                var lid = Path()
                lid.move(to: CGPoint(x: at.x - 5.8, y: edge + 1.7 - sink * 0.75))
                lid.addQuadCurve(to: CGPoint(x: at.x + 5.8, y: edge + 1.7 + sink * 0.75), control: CGPoint(x: at.x, y: edge - 3.4))
                context.stroke(lid, with: .color(c.line), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                var under = Path()
                under.move(to: CGPoint(x: at.x - 4.8, y: low + 1.4))
                under.addQuadCurve(to: CGPoint(x: at.x + 4.8, y: low + 1.4), control: CGPoint(x: at.x, y: low - 1.8))
                context.stroke(under, with: .color(c.line.opacity(0.75 * max(0, min(1, (1 - open - 0.3) * 4)))), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            }
        }
    }
}

/// Fills a shape as felted wool: a fuzzy edge of short hairs, light from above and shade towards the lap.
private func felt(_ shape: Path, _ color: Color, _ c: CatCoat.Colors, _ context: GraphicsContext, inside: (GraphicsContext) -> Void = { _ in }) {
    // A thin dash on a wide line is a row of hairs standing across the edge.
    for (length, dash, phase, opacity) in [(2.0, [0.4, 0.5, 0.35, 0.8], 0.0, 0.5), (3.2, [0.35, 1.7, 0.3, 0.8, 0.4, 2.9], 0.6, 0.5), (4.8, [0.3, 5.3, 0.3, 2.2, 0.3, 8.1], 1.7, 0.5)] as [(CGFloat, [CGFloat], CGFloat, Double)] {
        context.stroke(shape, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: length, dash: dash, dashPhase: phase))
    }
    context.fill(shape, with: .color(color))
    var inner = context
    inner.clip(to: shape)
    inside(inner)
    let box = shape.boundingRect
    inner.fill(shape, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.16), location: 0), .init(color: .clear, location: 0.42),
                                                             .init(color: .black.opacity(0.2), location: 1)]),
                                            startPoint: CGPoint(x: box.midX - 4, y: box.minY), endPoint: CGPoint(x: box.midX + 4, y: box.maxY)))
    // Fibres lying every which way, always the same ones so they don't shimmer.
    var fibres = Path()
    var seed: UInt64 = 7
    func next() -> CGFloat {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(seed >> 40) / CGFloat(1 << 24)
    }
    for _ in 0..<Int(box.width * box.height / 26) {
        let p = CGPoint(x: box.minX + next() * box.width, y: box.minY + next() * box.height)
        let turn = next() * .pi, length = 1.6 + next() * 2.4
        fibres.move(to: p)
        fibres.addQuadCurve(to: CGPoint(x: p.x + cos(turn) * length, y: p.y + sin(turn) * length), control: CGPoint(x: p.x + 1, y: p.y - 1))
    }
    inner.stroke(fibres, with: .color(c.light.opacity(0.22)), lineWidth: 0.45)
}
