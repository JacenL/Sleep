import SwiftUI

/// A small landscape drawn in layers. Art stays on the trailing side so it
/// never competes with a sleep duration or the VoiceOver reading order.
struct MoonLake: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let scale = min(w / 360, h / 210)
            let lake = h * 0.68
            let moon = CGPoint(x: w * 0.765, y: h * 0.31)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func fill(_ rect: CGRect, _ color: Color) { context.fill(Path(rect), with: .color(color)) }
            func polygon(_ points: [CGPoint], _ color: Color) {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            func pine(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat, _ color: Color) {
                fill(CGRect(x: x - height * 0.018, y: y - height * 0.7, width: height * 0.036, height: height * 0.73), color)
                for i in 0...4 {
                    let r = height * (0.07 + 0.023 * CGFloat(i))
                    let tip = y - height * (1 - CGFloat(i) * 0.143)
                    let bottom = tip + height * (0.31 + CGFloat(i) * 0.009)
                    polygon([CGPoint(x: x, y: tip), CGPoint(x: x - r, y: bottom),
                             CGPoint(x: x, y: bottom - r * 0.2), CGPoint(x: x + r, y: bottom + r * 0.08)], color)
                }
            }
            let whole = Path(CGRect(origin: .zero, size: size))
            context.fill(whole, with: .linearGradient(Gradient(colors: [Color(hex: 0x1E2049), Color(hex: 0x555599),
                Color(hex: 0xD99497)]), startPoint: .zero, endPoint: point(0.13, 0.7)))
            let honey = Color(hex: 0xFFEDC0)
            context.fill(whole, with: .radialGradient(Gradient(colors: [honey.opacity(0.32), honey.opacity(0)]),
                center: moon, startRadius: 2, endRadius: 82 * scale))
            for i in 1...64 {
                let x = CGFloat((i * 71) % 139) / 139
                let y = CGFloat((i * i * 23) % 113) / 240
                let radius = CGFloat(3 + (i % 5)) * 0.135 * scale
                let star = CGRect(x: w*x, y: h*y, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: star), with: .color(honey.opacity(i % 4 == 0 ? 0.9 : 0.45)))
            }
            let r = 23 * scale
            var lune = Path()
            lune.addArc(center: moon, radius: r, startAngle: .degrees(-73), endAngle: .degrees(26), clockwise: true)
            lune.addQuadCurve(to: CGPoint(x: moon.x + r * 0.292, y: moon.y - r * 0.956),
                              control: CGPoint(x: moon.x - r * 0.7, y: moon.y + r * 0.56))
            context.fill(lune, with: .color(honey))
            polygon([point(0, 0.55), point(0.44, 0.4), point(0.55, 0.53), point(0.61, 0.5),
                     point(0.70, 0.58), point(0.74, 0.56), point(0.82, 0.62), point(0.97, 0.43),
                     point(1, 0.47), point(1, 0.7), point(0, 0.7)], Color(hex: 0x60609A))
            polygon([point(0, 0.49), point(0.48, 0.61), point(0.58, 0.55), point(0.72, 0.65),
                     point(0.84, 0.6), point(1, 0.51), point(1, 0.7), point(0, 0.7)], Color(hex: 0x414575))
            context.fill(Path(CGRect(x: 0, y: lake, width: w, height: h - lake)),
                         with: .linearGradient(Gradient(colors: [Color(hex: 0x9784AD), Color(hex: 0x252946)]),
                                               startPoint: point(0, 0.68), endPoint: point(0, 1)))
            for i in 0..<20 {
                let x = moon.x + CGFloat((i * 19) % 23 - 12) * scale
                fill(CGRect(x: x, y: lake + CGFloat(i) * 2.1 * scale, width: CGFloat(4 + i % 9) * scale, height: scale),
                     honey.opacity(0.5 - Double(i) * 0.022))
            }
            let fir = Color(hex: 0x26294D)
            polygon([point(0.8, 0.709), point(1, 0.585), point(1, 0.755)], fir)
            for i in 0..<19 {
                let x = CGFloat(i) / 19
                pine(w * (0.83 + 0.18*x), h * (0.7 - 0.095*x), (10 + CGFloat(i*7 % 11) + 23*x) * scale, fir)
            }
            let ink = Color(hex: 0x131B38)
            polygon([point(0, 0.55), point(0.48, 0.66), point(0.66, 0.717), point(0.72, 0.739),
                     point(0.57, 0.767), point(0.28, 0.88), point(0, 0.9)], ink)
            for i in 0...9 {
                pine(w * (0.38 + 0.019 * CGFloat(i)), h * 0.69, CGFloat(12 + (i * 37) % 39) * scale, ink)
            }
            // A single lamp in the cabin and its reflection.
            let x = w * 0.618, y = h * 0.72
            fill(CGRect(x: x - 12*scale, y: y - 13*scale, width: 24*scale, height: 14*scale), ink)
            polygon([CGPoint(x: x - 16*scale,y: y - 12*scale), CGPoint(x: x - 6*scale,y: y - 21*scale),
                     CGPoint(x: x + 7*scale,y: y - 21*scale), CGPoint(x: x + 15*scale,y: y - 12*scale)], ink)
            for dx in [-7.0, -2.0, 6.0] {
                fill(CGRect(x: x + dx*scale, y: y - 9*scale, width: 3*scale, height: 5*scale), Color(hex: 0xFFCA81))
            }
            for i in 0...4 {
                fill(CGRect(x: x - CGFloat(i)*scale, y: h*0.77 + CGFloat(i*3)*scale, width: 5*scale, height: scale),
                     honey.opacity(0.55 - Double(i)*0.1))
            }
            polygon([point(0, 0.75), point(0.5, 0.93), point(0.71, 0.97), point(1, 0.8), point(1, 1), point(0, 1)], ink)
            for (x, height) in [(0.9, 39.0), (0.935, 61.0), (0.99, 90.0), (0.87, 29.0), (0.96, 40.0)] {
                pine(w * x, h * 0.9, height * scale, ink)
            }
        }
        .overlay {
            LinearGradient(stops: [.init(color: Color(hex: 0x161B3B).opacity(0.96), location: 0),
                                   .init(color: Color(hex: 0x191D42).opacity(0.80), location: 0.36),
                                   .init(color: .clear, location: 0.69)], startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityHidden(true)
    }
}
