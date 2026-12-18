import SwiftUI

/// The sky follows the local time of day. Decorative only. It carries no data, and
/// it stays dark enough in both appearances for white text.
enum SkyMoment: CaseIterable {
    case dawn, day, dusk, night

    init(_ date: Date, calendar: Calendar = .current) {
        switch calendar.component(.hour, from: date) {
        case 5..<9: self = .dawn
        case 9..<17: self = .day
        case 17..<21: self = .dusk
        default: self = .night
        }
    }

    var top: Color {
        switch self {
        case .dawn: Color(hex: 0x3B2E63)
        case .day: Color(hex: 0x2B4478)
        case .dusk: Color(hex: 0x33265C)
        case .night: Color(hex: 0x1C1840)
        }
    }

    /// Behind the curve. Text also sits here, so it keeps 4.5:1 against white.
    var horizon: Color {
        switch self {
        case .dawn: Color(hex: 0x8C4C74)
        case .day: Color(hex: 0x4A6CA3)
        case .dusk: Color(hex: 0x86446F)
        case .night: Color(hex: 0x4A3F87)
        }
    }

    /// Light around the sun or moon.
    var glow: Color {
        switch self {
        case .dawn: Color(hex: 0xFFB08A)
        case .day: Color(hex: 0xFFD9A0)
        case .dusk: Color(hex: 0xFF9C7A)
        case .night: Color(hex: 0x9D8FF0)
        }
    }

    /// The hill under the curve, and the footer that continues it.
    var hill: Color {
        switch self {
        case .dawn: Color(hex: 0x2A1F4A)
        case .day: Color(hex: 0x1D2F57)
        case .dusk: Color(hex: 0x251A45)
        case .night: Color(hex: 0x110E24)
        }
    }

    var hasStars: Bool { self != .day }

    static func greeting(_ date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 0..<5: "Good night"
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

struct SkyBackground: View {
    let moment: SkyMoment
    /// Keeps stars off the leading side, where text usually sits.
    var keepsTextClear = true

    var body: some View {
        LinearGradient(colors: [moment.top, moment.horizon], startPoint: .top, endPoint: .bottom)
            .overlay { if moment.hasStars { Stars(count: moment == .night ? 46 : 22, start: keepsTextClear ? 0.66 : 0) } }
            .accessibilityHidden(true)
    }
}

/// Fixed positions, so the sky doesn't reshuffle when the screen refreshes.
private struct Stars: View {
    let count: Int
    let start: Double

    var body: some View {
        Canvas { context, size in
            var state: UInt64 = 0x5EED
            func next() -> Double {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return Double(state >> 33) / Double(1 << 31)
            }
            for _ in 0..<count {
                let x = (start + next() * (1 - start)) * size.width
                let height = next()
                let radius = 0.5 + next() * 0.9
                let dot = CGRect(x: x, y: height * size.height * 0.62, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.65 * (1 - height))))
            }
        }
    }
}

/// Marks a moment on the curve: the sun by day, the moon at night.
struct SkyMarker: View {
    let moment: SkyMoment

    var body: some View {
        ZStack {
            Circle().fill(moment.glow.opacity(0.28)).frame(width: 46, height: 46).blur(radius: 7)
            if moment == .night {
                Image(systemName: "moon.fill").font(.system(size: 20)).foregroundStyle(Color(hex: 0xFFF3D6))
                    .rotationEffect(.degrees(-20))
            } else {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xFFF3D6), moment.glow], startPoint: .top, endPoint: .bottom))
                    .frame(width: 20, height: 20)
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

#Preview {
    VStack { ForEach(SkyMoment.allCases, id: \.self) { moment in SkyBackground(moment: moment).overlay { SkyMarker(moment: moment) } } }
}
