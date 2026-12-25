import CoreGraphics
import SwiftUI

/// What makes the drawings look like wool: strands that tuck under each other, loose fibres, and light from above.
/// Plain drawing, so it needs no shaders and looks the same in the shared picture as on screen.
enum Wool {
    /// A colour that can be mixed without going through the asset catalogue.
    struct Dye: Hashable, Sendable {
        var r: Double, g: Double, b: Double

        init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }
        init(_ hex: UInt32) { self.init(r: Double(hex >> 16 & 255) / 255, g: Double(hex >> 8 & 255) / 255, b: Double(hex & 255) / 255) }
        init(_ color: Color, in environment: EnvironmentValues) {
            let c = color.resolve(in: environment)
            self.init(r: Double(c.red), g: Double(c.green), b: Double(c.blue))
        }

        func lighter(_ t: Double) -> Dye { mixed(1, t) }
        func darker(_ t: Double) -> Dye { mixed(0, t) }
        func toward(_ other: Dye, _ t: Double) -> Dye { Dye(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t) }
        private func mixed(_ to: Double, _ t: Double) -> Dye { Dye(r: r + (to - r) * t, g: g + (to - g) * t, b: b + (to - b) * t) }
        var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    }

    /// The same fibres every time, so nothing shimmers when a view is drawn again.
    struct Chance {
        private var state: UInt64
        init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(state >> 40) / CGFloat(1 << 24)
        }
    }

    // MARK: Knitting

    /// One row of stocking stitch from the left edge. A nil dye leaves the ground showing through. `relief` is how deep the
    /// light and shade go: full on the big bands, less on bars, whose length has to be read before their texture.
    static func course(_ dyes: [Dye?], y: CGFloat, height h: CGFloat, stitch w: CGFloat, seed: Int = 0, relief: Double = 1, in context: CGContext) {
        var strands: [Dye: (left: CGMutablePath, right: CGMutablePath)] = [:]
        for (column, dye) in dyes.enumerated() {
            guard let dye else { continue }
            let paths = strands[dye] ?? (CGMutablePath(), CGMutablePath())
            let x = (CGFloat(column) + 0.5) * w
            Knit.strand(paths.left, x, y, w, h, -1)
            Knit.strand(paths.right, x, y, w, h, 1)
            strands[dye] = paths
        }
        let detailed = h >= 6 && w >= 3.5
        for (dye, paths) in strands {
            for (path, tone) in [(paths.left, dye.lighter(0.1)), (paths.right, dye.darker(0.06))] {
                context.addPath(path)
                context.setFillColor(tone.cg)
                context.fillPath()
            }
            guard detailed else { continue }
            let all = CGMutablePath()
            all.addPath(paths.left)
            all.addPath(paths.right)
            context.saveGState()
            context.addPath(all)
            context.clip()
            // Dark where a stitch comes up through the row above, light on its shoulder.
            let stops = [dye.darker(0.55).cg.copy(alpha: 0.75 * relief)!, dye.darker(0.5).cg.copy(alpha: 0)!, dye.lighter(0.55).cg.copy(alpha: 0.34 * relief)!, dye.lighter(0.5).cg.copy(alpha: 0)!, dye.darker(0.5).cg.copy(alpha: 0.35 * relief)!]
            let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops as CFArray, locations: [0, 0.26, 0.4, 0.66, 1])!
            context.drawLinearGradient(shade, start: CGPoint(x: 0, y: y - h * 0.22), end: CGPoint(x: 0, y: y + h * 1.02), options: [])
            context.restoreGState()
            if relief >= 1 { fibres(dyes, dye, y, h, w, seed, context) }
        }
    }

    /// Fine threads running along each strand, and a few that have come loose.
    private static func fibres(_ dyes: [Dye?], _ dye: Dye, _ y: CGFloat, _ h: CGFloat, _ w: CGFloat, _ seed: Int, _ context: CGContext) {
        let light = CGMutablePath(), dark = CGMutablePath(), loose = CGMutablePath()
        let count = w >= 9 ? 4 : w >= 6 ? 2 : 1
        for (column, own) in dyes.enumerated() where own == dye {
            var chance = Chance(column &* 7919 &+ seed &* 104_729 &+ Int(y * 3))
            let x = (CGFloat(column) + 0.5) * w
            for side in [CGFloat(-1), 1] {
                for n in 0..<count {
                    let t = 0.14 + 0.7 * chance.next()
                    let from = CGPoint(x: x + side * w * (0.42 - 0.12 * t), y: y - h * 0.12 + h * 0.4 * chance.next())
                    let to = CGPoint(x: x + side * w * (0.08 + 0.18 * t), y: y + h * (0.55 + 0.35 * chance.next()))
                    let path = n.isMultiple(of: 2) ? light : dark
                    path.move(to: from)
                    path.addQuadCurve(to: to, control: CGPoint(x: from.x + side * w * 0.02, y: (from.y + to.y) / 2))
                }
                if w >= 9, chance.next() > 0.45 {
                    let at = CGPoint(x: x + side * w * (0.15 + 0.4 * chance.next()), y: y + h * chance.next())
                    let turn = chance.next() * .pi * 2, reach = w * (0.2 + 0.25 * chance.next())
                    loose.move(to: at)
                    loose.addQuadCurve(to: CGPoint(x: at.x + cos(turn) * reach, y: at.y + sin(turn) * reach), control: CGPoint(x: at.x + cos(turn + 0.9) * reach * 0.6, y: at.y + sin(turn + 0.9) * reach * 0.6))
                }
            }
        }
        context.setLineCap(.round)
        for (path, color, width) in [(light, dye.lighter(0.5).cg.copy(alpha: 0.38)!, w * 0.045), (dark, dye.darker(0.6).cg.copy(alpha: 0.32)!, w * 0.045), (loose, dye.lighter(0.4).cg.copy(alpha: 0.45)!, 0.4)] {
            context.addPath(path)
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.strokePath()
        }
    }

    // MARK: Yarn

    /// Points along a curve, for yarn that isn't drawn from data.
    static func curve(from a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, to b: CGPoint, steps: Int = 28) -> [CGPoint] {
        (0...steps).map { step in
            let t = CGFloat(step) / CGFloat(steps), s = 1 - t
            return CGPoint(x: s*s*s*a.x + 3*s*s*t*c1.x + 3*s*t*t*c2.x + t*t*t*b.x, y: s*s*s*a.y + 3*s*s*t*c1.y + 3*s*t*t*c2.y + t*t*t*b.y)
        }
    }

    /// A length of two-ply yarn laid on the page.
    static func yarn(_ points: [CGPoint], dye: Dye, width: CGFloat = 6, in context: GraphicsContext) {
        guard points.count > 1 else { return }
        var path = Path()
        path.addLines(points)
        func stroke(_ path: Path, _ color: Color, _ width: CGFloat) {
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        // Its shadow, then its fuzz.
        for (spread, alpha) in [(5.0, 0.05), (2.5, 0.07), (0.5, 0.09)] {
            stroke(path.offsetBy(dx: 1.4, dy: 2.4), .black.opacity(alpha), width + spread)
        }
        fuzz(along: points, inside: width * 0.4, every: 1.5, reach: width * 0.62, dye: dye, in: context)
        stroke(path, dye.darker(0.36).color, width + 0.5)
        stroke(path, dye.color, width - 0.6)
        stroke(path.offsetBy(dx: -width * 0.16, dy: -width * 0.1), dye.lighter(0.3).color.opacity(0.5), width * 0.42)

        // The two strands turn round each other: a slanting furrow, with light on the far side of it.
        var furrow = Path(), ridge = Path()
        let step = width * 0.95, half = width * 0.46, lean = width * 0.42
        var carried: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let (dx, dy) = (b.x - a.x, b.y - a.y), length = hypot(dx, dy)
            guard length > 0 else { continue }
            let (ux, uy) = (dx / length, dy / length)
            var at = step - carried
            while at <= length {
                for (shift, isRidge) in [(CGFloat(0), false), (step * 0.42, true)] {
                    let c = CGPoint(x: a.x + ux * (at + shift), y: a.y + uy * (at + shift))
                    let from = CGPoint(x: c.x - uy * half - ux * lean, y: c.y + ux * half - uy * lean)
                    let to = CGPoint(x: c.x + uy * half + ux * lean, y: c.y - ux * half + uy * lean)
                    let bow = CGPoint(x: c.x + ux * width * 0.12, y: c.y + uy * width * 0.12)
                    if isRidge { ridge.move(to: from); ridge.addQuadCurve(to: to, control: bow) } else { furrow.move(to: from); furrow.addQuadCurve(to: to, control: bow) }
                }
                at += step
            }
            carried = (carried + length).truncatingRemainder(dividingBy: step)
        }
        stroke(ridge, dye.lighter(0.34).color.opacity(0.55), width * 0.16)
        stroke(furrow, dye.darker(0.52).color.opacity(0.85), width * 0.2)
    }

    /// Loose hairs, each bent its own way, on both sides of a line.
    private static func fuzz(along points: [CGPoint], inside: CGFloat, every gap: CGFloat, reach: CGFloat, dye: Dye, in context: GraphicsContext) {
        var near = Path(), far = Path()
        var chance = Chance(41)
        var wait = gap
        for (a, b) in zip(points, points.dropFirst()) {
            let (dx, dy) = (b.x - a.x, b.y - a.y), length = hypot(dx, dy)
            guard length > 0 else { continue }
            let (ux, uy) = (dx / length, dy / length)
            while wait <= length {
                let side: CGFloat = chance.next() > 0.5 ? 1 : -1
                let long = chance.next(), lean = (chance.next() - 0.5) * 2.6, curl = (chance.next() - 0.5) * 3
                let out = reach * (0.35 + 0.95 * long * long)
                let from = CGPoint(x: a.x + ux * wait - uy * side * inside, y: a.y + uy * wait + ux * side * inside)
                let to = CGPoint(x: from.x - uy * side * out + ux * lean * out * 0.6, y: from.y + ux * side * out + uy * lean * out * 0.6)
                let bend = CGPoint(x: from.x - uy * side * out * 0.6 + ux * curl, y: from.y + ux * side * out * 0.6 + uy * curl)
                if long > 0.7 { far.move(to: from); far.addQuadCurve(to: to, control: bend) } else { near.move(to: from); near.addQuadCurve(to: to, control: bend) }
                wait += gap * (0.4 + 1.2 * chance.next())
            }
            wait -= length
        }
        context.stroke(near, with: .color(dye.color.opacity(0.55)), style: StrokeStyle(lineWidth: 0.6, lineCap: .round))
        context.stroke(far, with: .color(dye.lighter(0.12).color.opacity(0.5)), style: StrokeStyle(lineWidth: 0.4, lineCap: .round))
    }

    /// A ball of the same yarn. The windings turn as it rolls and the light stays where it is.
    static func ball(at center: CGPoint, radius: CGFloat, turn: Angle, dye: Dye, lift: Double, in context: GraphicsContext) {
        var context = context
        context.translateBy(x: center.x, y: center.y)
        let disc = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 3 + 5 * lift))
            layer.fill(Path(ellipseIn: CGRect(x: -radius * 0.92 + 2, y: -radius * 0.8 + 5 + 5 * lift, width: radius * 1.9, height: radius * 1.86)), with: .color(.black.opacity(0.3)))
        }
        var edge = context
        edge.rotate(by: turn)
        let rim = (0...72).map { step in
            let angle = CGFloat(step) / 72 * 2 * .pi
            return CGPoint(x: cos(angle) * (radius - 1), y: sin(angle) * (radius - 1))
        }
        fuzz(along: rim, inside: 0, every: 1.3, reach: 3.4 + radius * 0.06, dye: dye, in: edge)
        context.fill(disc, with: .color(dye.darker(0.2).color))
        var inner = context
        inner.clip(to: disc)
        inner.rotate(by: turn)
        // Bands of windings, each laid over part of the last.
        let bands: [(angle: Double, middle: CGFloat, reach: CGFloat)] = [(8, 0, 1.1), (71, 0.42, 0.56), (-49, -0.36, 0.6), (127, 0.3, 0.42), (28, -0.05, 0.34), (-18, 0.62, 0.3)]
        for (index, band) in bands.enumerated() {
            var layer = inner
            layer.rotate(by: .degrees(band.angle))
            let strands = max(3, Int((band.reach * 9).rounded()))
            let thick = radius * band.reach * 2 / CGFloat(strands)
            var chance = Chance(index + 3)
            for n in 0..<strands {
                let offset = radius * band.middle - radius * band.reach + thick * (CGFloat(n) + 0.5)
                // Strands bow away from the middle, as they do on something round, and none lies quite straight.
                let slack = (chance.next() - 0.5) * thick * 0.7
                var strand = Path()
                strand.move(to: CGPoint(x: -radius * 1.15, y: offset * 0.62 + slack))
                strand.addQuadCurve(to: CGPoint(x: radius * 1.15, y: offset * 0.62 - slack), control: CGPoint(x: 0, y: offset * 1.5))
                layer.stroke(strand, with: .color(dye.darker(0.42).color), style: StrokeStyle(lineWidth: thick * 1.2))
                layer.stroke(strand, with: .color(dye.lighter(0.1 * chance.next()).color), style: StrokeStyle(lineWidth: thick * 0.92))
                layer.stroke(strand.offsetBy(dx: 0, dy: -thick * 0.18), with: .color(dye.lighter(0.36).color.opacity(0.5)), style: StrokeStyle(lineWidth: thick * 0.26))
                layer.stroke(strand, with: .color(dye.darker(0.5).color.opacity(0.26)),
                             style: StrokeStyle(lineWidth: thick * 0.7, dash: [0.5, thick * 0.7, 0.4, thick * 1.1], dashPhase: chance.next() * 6))
            }
        }
        // Light from the upper left.
        context.fill(disc, with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.28), location: 0), .init(color: .clear, location: 0.42), .init(color: .black.opacity(0.36), location: 1)]),
                                                 center: CGPoint(x: -radius * 0.36, y: -radius * 0.42), startRadius: 0, endRadius: radius * 1.7))
    }

    /// Yarn that hasn't been used yet: a running stitch, each one dipping into the page at both ends.
    static func running(_ path: Path, dye: Dye, in context: GraphicsContext) {
        let dash: [CGFloat] = [9, 7.5]
        context.stroke(path.offsetBy(dx: 0.8, dy: 1.6), with: .color(.black.opacity(0.13)), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: dash))
        context.stroke(path, with: .color(dye.darker(0.22).color), style: StrokeStyle(lineWidth: 3.8, lineCap: .round, dash: dash))
        context.stroke(path, with: .color(dye.color), style: StrokeStyle(lineWidth: 2.9, lineCap: .round, dash: dash))
        context.stroke(path.offsetBy(dx: -0.5, dy: -0.4), with: .color(dye.lighter(0.42).color.opacity(0.7)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [6.5, 10], dashPhase: -1.2))
    }
}
