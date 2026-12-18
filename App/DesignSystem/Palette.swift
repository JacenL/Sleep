import SwiftUI

/// The app's only colours. Each is an asset colour with light and dark variants (Assets.xcassets). Primary text
/// uses the system label colour. Night navy, undyed wool, indigo dye and lamplight.
enum Palette {
    static let background = Color("Background")
    static let surface = Color("Surface")
    /// A quiet fill inside a card.
    static let inset = Color("Inset")
    /// Links and selected controls.
    static let accent = Color("AccentColor")
    /// Primary buttons: ink on paper by day, wool on navy at night.
    static let ink = Color("Ink")
    static let onInk = Color("OnInk")
    /// Reaches 4.5:1 on every surface. The system secondary label measures about 3.4:1 on white.
    static let secondaryText = Color("SecondaryText")

    /// Sleep data hue.
    static let sleep = Color("SleepHue")

    static let energyHigh = Color("EnergyHigh")
    static let energyLow = Color("EnergyLow")
}
