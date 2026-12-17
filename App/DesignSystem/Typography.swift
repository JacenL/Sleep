import SwiftUI

enum Typography {
    /// Large figures: rounded, with monospaced digits so values don't jitter
    /// as they update.
    static let largeNumeral = Font.system(.largeTitle, design: .rounded)
        .weight(.bold)
        .monospacedDigit()

    static let statNumeral = Font.system(.title2, design: .rounded)
        .weight(.semibold)
        .monospacedDigit()

    /// Navigation titles come from UIKit, so the root font design doesn't reach them.
    @MainActor static func applyToNavigationBars() {
        func rounded(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
            return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: rounded(34, .bold, .largeTitle)]
        UINavigationBar.appearance().titleTextAttributes = [.font: rounded(17, .semibold, .headline)]
    }
}
