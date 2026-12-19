import SleepScience
import SwiftUI

/// Named skies. `Sky` blends between them through the day.
enum SkyMoment: CaseIterable {
    case dawn, day, dusk, night

    static func greeting(_ date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 0..<5: "Good night"
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

/// The colours of the sky at one moment. Decorative only: it follows the local clock, carries no data, and stays
/// dark enough in both appearances for white text (`PaletteTests`).
struct Sky: Equatable {
    var top: Color
    /// Behind the curve. Text also sits here.
    var horizon: Color
    /// Light around the sun or moon.
    var glow: Color
    /// The ground under the curve.
    var hill: Color
    /// How visible the stars are.
    var starlight: Double

    init(top: Color, horizon: Color, glow: Color, hill: Color, starlight: Double) {
        self.top = top
        self.horizon = horizon
        self.glow = glow
        self.hill = hill
        self.starlight = starlight
    }

    init(_ moment: SkyMoment) {
        switch moment {
        case .dawn: self.init(top: Color(hex: 0x212B58), horizon: Color(hex: 0x824B60), glow: Color(hex: 0xFFC094), hill: Color(hex: 0x181D3C), starlight: 0.28)
        case .day: self.init(top: Color(hex: 0x1C3F6D), horizon: Color(hex: 0x3D6695), glow: Color(hex: 0xFFE3AD), hill: Color(hex: 0x132444), starlight: 0)
        case .dusk: self.init(top: Color(hex: 0x1D2550), horizon: Color(hex: 0x7F4B60), glow: Color(hex: 0xFFAF84), hill: Color(hex: 0x151836), starlight: 0.36)
        case .night: self.init(top: Color(hex: 0x070B1D), horizon: Color(hex: 0x22305B), glow: Color(hex: 0xAFC4FF), hill: Color(hex: 0x0A0F22), starlight: 1)
        }
    }

    /// Local clock hours where each named sky is at its fullest. Our choice, since the app doesn't know where you are.
    private static let stops: [(hour: Double, moment: SkyMoment)] = [
        (0, .night), (4.5, .night), (6.75, .dawn), (9, .day), (16, .day), (18.5, .dusk), (20.75, .night), (24, .night),
    ]

    init(at date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        let next = Self.stops.firstIndex { $0.hour > hour } ?? Self.stops.count - 1
        let (from, to) = (Self.stops[next - 1], Self.stops[next])
        let (a, b) = (Sky(from.moment), Sky(to.moment))
        let t = (hour - from.hour) / (to.hour - from.hour)
        self.init(top: a.top.mix(with: b.top, by: t), horizon: a.horizon.mix(with: b.horizon, by: t),
                  glow: a.glow.mix(with: b.glow, by: t), hill: a.hill.mix(with: b.hill, by: t),
                  starlight: a.starlight + (b.starlight - a.starlight) * t)
    }

    /// The moon stands in for the sun while the stars are out.
    var isNight: Bool { starlight > 0.6 }
}

struct SkyBackground: View {
    let sky: Sky
    /// Stars fill this share of the height, from the top.
    var starDepth = 0.65
    /// Optional horizontal focal position (0...1) for subtle solar/lunar horizon radiance.
    var focusX: Double? = nil

    var body: some View {
        let mid = sky.top.mix(with: sky.horizon, by: 0.56)
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: sky.top, location: 0),
                    .init(color: mid, location: 0.58),
                    .init(color: sky.horizon, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            // Soft atmospheric horizon radiance under the energy curve near the sun/moon azimuth.
            if let focusX {
                RadialGradient(
                    colors: [sky.glow.opacity(sky.isNight ? 0.08 : 0.14), sky.glow.opacity(0.02), .clear],
                    center: UnitPoint(x: focusX, y: 0.72),
                    startRadius: 12,
                    endRadius: 240
                )
            }
            if sky.starlight < 0.72 {
                AtmosphericVeil(opacity: (1 - sky.starlight) * 0.05)
            }
            if sky.starlight > 0.02 {
                Stars(depth: starDepth).opacity(sky.starlight)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Delicate high-altitude atmospheric bands during twilight and daylight, giving sky depth without texture noise.
private struct AtmosphericVeil: View {
    let opacity: Double

    var body: some View {
        Canvas { context, size in
            let bandOne = Path { path in
                path.move(to: CGPoint(x: -size.width * 0.1, y: size.height * 0.52))
                path.addCurve(
                    to: CGPoint(x: size.width * 1.1, y: size.height * 0.44),
                    control1: CGPoint(x: size.width * 0.3, y: size.height * 0.43),
                    control2: CGPoint(x: size.width * 0.72, y: size.height * 0.55)
                )
                path.addLine(to: CGPoint(x: size.width * 1.1, y: size.height * 0.64))
                path.addCurve(
                    to: CGPoint(x: -size.width * 0.1, y: size.height * 0.66),
                    control1: CGPoint(x: size.width * 0.7, y: size.height * 0.69),
                    control2: CGPoint(x: size.width * 0.32, y: size.height * 0.58)
                )
                path.closeSubpath()
            }
            context.fill(bandOne, with: .linearGradient(
                Gradient(colors: [.white.opacity(opacity), .clear]),
                startPoint: CGPoint(x: 0, y: size.height * 0.42),
                endPoint: CGPoint(x: 0, y: size.height * 0.70)
            ))
        }
        .allowsHitTesting(false)
    }
}

/// Fixed positions, so the sky doesn't reshuffle when the screen refreshes. A few stars breathe slowly.
private struct Stars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    let depth: Double

    private struct Star {
        let x, y, radius, light, speed, offset: Double
        let tint: Color
        let sparkle: Bool
    }

    private static let stars: [Star] = {
        var state: UInt64 = 0x5EED
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
        let tints: [Color] = [.white, Color(hex: 0xFFF4DE), Color(hex: 0xDCE7FF)]
        return (0..<58).map { index in
            let y = next()
            let x = next()
            let weight = pow(next(), 3)
            let radius = 0.45 + weight * 0.95
            return Star(
                x: x,
                y: y,
                radius: radius,
                light: 0.72 * (1 - y * 0.86),
                speed: 0.35 + next() * 0.7,
                offset: next() * 2 * .pi,
                tint: tints[index % tints.count],
                sparkle: y < 0.18 && weight > 0.72
            )
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion || phase != .active)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for star in Self.stars {
                    let breath = reduceMotion ? 1 : 0.72 + 0.28 * sin(seconds * star.speed + star.offset)
                    let cx = star.x * size.width
                    let cy = star.y * size.height * depth
                    let alpha = star.light * breath
                    let dot = CGRect(x: cx, y: cy, width: star.radius * 2, height: star.radius * 2)
                    context.fill(Path(ellipseIn: dot), with: .color(star.tint.opacity(alpha)))
                    if star.sparkle {
                        let mx = cx + star.radius
                        let my = cy + star.radius
                        let arm = star.radius * 2.8
                        var cross = Path()
                        cross.move(to: CGPoint(x: mx - arm, y: my))
                        cross.addLine(to: CGPoint(x: mx + arm, y: my))
                        cross.move(to: CGPoint(x: mx, y: my - arm))
                        cross.addLine(to: CGPoint(x: mx, y: my + arm))
                        context.stroke(cross, with: .color(star.tint.opacity(alpha * 0.4)), lineWidth: 0.5)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The moon as it really is on that date (mean phase, as seen from the northern hemisphere).
struct Moon: View {
    let date: Date
    var size: CGFloat = 44

    var body: some View {
        let cycle = MoonPhase.cycle(at: date)
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(hex: 0xF7E8C6).opacity(0.28), Color(hex: 0xBFD0FF).opacity(0.08), .clear],
                    center: .center,
                    startRadius: size * 0.36,
                    endRadius: size * 1.08
                ))
                .frame(width: size * 2.15, height: size * 2.15)
            // Unlit disc with soft Earthshine gradient so the sphere reads naturally against deep sky.
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0x3C4875).opacity(0.55), Color(hex: 0x242D4E).opacity(0.65)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(.white.opacity(0.08), lineWidth: max(0.5, size * 0.015)))
                .frame(width: size, height: size)
            ZStack {
                RadialGradient(
                    colors: [Color(hex: 0xFFF9EA), Color(hex: 0xF0DFB8), Color(hex: 0xD8C194)],
                    center: UnitPoint(x: cycle < 0.5 ? 0.62 : 0.38, y: 0.42),
                    startRadius: size * 0.05,
                    endRadius: size * 0.65
                )
                Canvas { context, box in
                    // Large dark lunar maria and subtle bright rim detail.
                    for (x, y, w, h, opacity) in [
                        (0.30, 0.30, 0.24, 0.20, 0.24),
                        (0.52, 0.26, 0.17, 0.14, 0.20),
                        (0.62, 0.40, 0.20, 0.17, 0.25),
                        (0.26, 0.50, 0.22, 0.26, 0.22),
                        (0.74, 0.34, 0.10, 0.08, 0.18),
                        (0.46, 0.66, 0.16, 0.12, 0.20),
                    ] {
                        context.fill(
                            Path(ellipseIn: CGRect(x: box.width * x, y: box.height * y, width: box.width * w, height: box.height * h)),
                            with: .color(Color(hex: 0x9C8964).opacity(opacity))
                        )
                    }
                }
                .blur(radius: size * 0.016)
            }
            .frame(width: size, height: size)
            .clipShape(LitLimb(cycle: cycle))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The sunlit part of the disc: one lit half edge, closed by the ellipse of the day-night line.
struct LitLimb: Shape {
    let cycle: Double

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let (cx, cy) = (rect.midX, rect.midY)
        // Waxing is lit on the right, waning on the left.
        let side: CGFloat = cycle < 0.5 ? 1 : -1
        let line = side * r * cos(2 * .pi * cycle)
        let k = 0.5523 * r
        return Path { path in
            path.move(to: CGPoint(x: cx, y: cy - r))
            path.addCurve(to: CGPoint(x: cx + side * r, y: cy), control1: CGPoint(x: cx + side * k, y: cy - r), control2: CGPoint(x: cx + side * r, y: cy - k))
            path.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx + side * r, y: cy + k), control2: CGPoint(x: cx + side * k, y: cy + r))
            path.addCurve(to: CGPoint(x: cx + line, y: cy), control1: CGPoint(x: cx + line * 0.5523, y: cy + r), control2: CGPoint(x: cx + line, y: cy + k))
            path.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx + line, y: cy - k), control2: CGPoint(x: cx + line * 0.5523, y: cy - r))
            path.closeSubpath()
        }
    }
}

/// Marks a moment on the curve: the sun by day, the moon at night.
struct SkyMarker: View {
    let sky: Sky
    let date: Date
    var isEmphasized = false

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [sky.glow.opacity(isEmphasized ? 0.65 : 0.45), sky.glow.opacity(0.12), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: isEmphasized ? 32 : 25
                ))
                .frame(width: 64, height: 64)
            if sky.isNight {
                Moon(date: date, size: isEmphasized ? 23 : 20)
            } else {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0xFFFDF5), sky.glow],
                        center: UnitPoint(x: 0.42, y: 0.38),
                        startRadius: 2,
                        endRadius: 12
                    ))
                    .overlay(Circle().strokeBorder(.white.opacity(0.65), lineWidth: 1))
                    .frame(width: isEmphasized ? 22 : 19, height: isEmphasized ? 22 : 19)
            }
        }
        .accessibilityHidden(true)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

#Preview("Skies") {
    let midnight = Calendar.current.startOfDay(for: .now)
    ScrollView {
        ForEach(0..<24, id: \.self) { hour in
            let date = midnight.addingTimeInterval(Double(hour) * 3600)
            SkyBackground(sky: Sky(at: date)).frame(height: 80).overlay { SkyMarker(sky: Sky(at: date), date: date) }
        }
    }
}

#Preview("A month of moons") {
    LazyVGrid(columns: Array(repeating: GridItem(), count: 6), spacing: 28) {
        ForEach(0..<30, id: \.self) { Moon(date: .now.addingTimeInterval(Double($0) * 86400), size: 32) }
    }.padding().background(Sky(.night).top)
}
