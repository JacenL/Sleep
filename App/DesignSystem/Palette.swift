import SwiftUI

/// The app's only colours. Each is an asset colour with light and dark
/// variants (Assets.xcassets). Primary text uses the system label colour.
enum Palette {
    static let background = Color("Background")
    static let surface = Color("Surface")
    static let accent = Color("AccentColor")
    /// The system secondary label measures about 3.4:1 on a light surface. This keeps its hue and reaches
    /// 4.5:1 in light mode. Dark mode matches the system.
    static let secondaryText = Color("SecondaryText")

    /// Sleep data hue (indigo/violet family).
    static let sleep = Color("SleepHue")

    /// Decorative wash behind the Energy title: peach by day, plum at night. Never used for data.
    static let dawn = Color("Dawn")

    static let energyHigh = Color("EnergyHigh")
    static let energyLow = Color("EnergyLow")

    /// The one energy mapping, reused for curve fill, ring and calendar tint,
    /// so it is learned once. Low alertness at the start, high at the end.
    static let energyGradient = Gradient(colors: [energyLow, energyHigh])
}
