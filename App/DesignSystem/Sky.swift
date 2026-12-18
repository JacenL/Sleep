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
        case .dawn: self.init(top: Color(hex: 0x27305C), horizon: Color(hex: 0x8A5360), glow: Color(hex: 0xFFBE96), hill: Color(hex: 0x1D2140), starlight: 0.3)
        case .day: self.init(top: Color(hex: 0x25456F), horizon: Color(hex: 0x456C98), glow: Color(hex: 0xFFE0AE), hill: Color(hex: 0x17294A), starlight: 0)
        case .dusk: self.init(top: Color(hex: 0x232A54), horizon: Color(hex: 0x875060), glow: Color(hex: 0xFFAE85), hill: Color(hex: 0x1A1D3B), starlight: 0.35)
        case .night: self.init(top: Color(hex: 0x0B1023), horizon: Color(hex: 0x2A3763), glow: Color(hex: 0xA9BDFF), hill: Color(hex: 0x0D1226), starlight: 1)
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
    var starDepth = 0.6

    var body: some View {
        LinearGradient(colors: [sky.top, sky.horizon], startPoint: .top, endPoint: .bottom)
            .overlay { if sky.starlight > 0.02 { Stars(depth: starDepth).opacity(sky.starlight) } }
            .accessibilityHidden(true)
    }
}

/// Fixed positions, so the sky doesn't reshuffle when the screen refreshes. A few stars breathe slowly.
private struct Stars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    let depth: Double

    private struct Star { let x, y, radius, light, speed, offset: Double }

    private static let stars: [Star] = {
        var state: UInt64 = 0x5EED
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
        return (0..<58).map { _ in
            let y = next()
            return Star(x: next(), y: y, radius: 0.45 + pow(next(), 3) * 0.95, light: 0.75 * (1 - y * 0.85),
                        speed: 0.35 + next() * 0.7, offset: next() * 2 * .pi)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion || phase != .active)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for star in Self.stars {
                    let breath = reduceMotion ? 1 : 0.72 + 0.28 * sin(seconds * star.speed + star.offset)
                    let dot = CGRect(x: star.x * size.width, y: star.y * size.height * depth, width: star.radius * 2, height: star.radius * 2)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(star.light * breath)))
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
            Circle().fill(RadialGradient(colors: [Color(hex: 0xF4E7C8).opacity(0.34), .clear], center: .center, startRadius: size * 0.3, endRadius: size * 1.15))
                .frame(width: size * 2.3, height: size * 2.3)
            Circle().fill(Color(hex: 0x59658F).opacity(0.42)).frame(width: size, height: size)
            ZStack {
                LinearGradient(colors: [Color(hex: 0xFFF8E6), Color(hex: 0xEBD9B2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, box in
                    // The large dark plains, roughly where they sit.
                    for (x, y, w, h) in [(0.30, 0.30, 0.24, 0.20), (0.52, 0.26, 0.17, 0.14), (0.62, 0.40, 0.20, 0.17), (0.26, 0.50, 0.22, 0.26), (0.74, 0.34, 0.10, 0.08), (0.46, 0.66, 0.16, 0.12)] {
                        context.fill(Path(ellipseIn: CGRect(x: box.width * x, y: box.height * y, width: box.width * w, height: box.height * h)),
                                     with: .color(Color(hex: 0xBBA67C).opacity(0.26)))
                    }
                }.blur(radius: size * 0.018)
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

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [sky.glow.opacity(0.55), .clear], center: .center, startRadius: 4, endRadius: 27))
                .frame(width: 54, height: 54)
            if sky.isNight {
                Moon(date: date, size: 20)
            } else {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xFFF8E6), sky.glow], startPoint: .top, endPoint: .bottom))
                    .frame(width: 19, height: 19)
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
