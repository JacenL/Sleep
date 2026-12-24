import SwiftUI

/// The app's only colours. Each is an asset colour with light and dark variants (Assets.xcassets). Primary text uses the
/// system label colour. The ground is lichen by day and loden at night, sleep is wool dyed blue, and there is one bright
/// thread. The page is flat: only things made of wool or wood have light and shade on them (DESIGN.md, "Visual language").
enum Palette {
    static let background = Color("Background")
    static let surface = Color("Surface")
    /// A quiet fill inside a surface.
    static let inset = Color("Inset")
    /// Links and selected controls.
    static let accent = Color("AccentColor")
    /// Primary buttons.
    static let ink = Color("Ink")
    static let onInk = Color("OnInk")
    /// Reaches 4.5:1 on every surface. The system secondary label measures about 3.4:1 on white.
    static let secondaryText = Color("SecondaryText")

    /// Sleep that was recorded.
    static let sleep = Color("SleepHue")
    /// The day's prediction, and nothing else.
    static let thread = Color("Thread")
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
