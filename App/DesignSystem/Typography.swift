import SwiftUI
import UIKit

/// Statements and figures are Rockwell, a slab face that ships with iOS and reads like the label sewn into a blanket.
/// Everything else is SF Pro. Rockwell's figures share one width, so a value doesn't jitter as it updates.
enum Typography {
    private static let bold = "Rockwell-Bold"

    /// The one statement at the top of a screen.
    static let statement = Font.custom(bold, size: 38, relativeTo: .largeTitle)
    static let largeNumeral = Font.custom(bold, size: 34, relativeTo: .largeTitle)
    static let statNumeral = Font.custom(bold, size: 24, relativeTo: .title2)
    static let rowNumeral = Font.custom(bold, size: 17, relativeTo: .body)
    /// Section titles.
    static let heading = Font.custom(bold, size: 21, relativeTo: .title3)

    /// Navigation titles speak in the same voice. Set once at launch. The bars keep the system's own glass.
    @MainActor static func dressBars() {
        guard let small = UIFont(name: bold, size: 17), let large = UIFont(name: bold, size: 32) else { return }
        UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small, maximumPointSize: 24)]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large, maximumPointSize: 46)]
    }
}

/// "8 h 30 min" with the figures large and the units small. Reads as one phrase in VoiceOver.
struct DurationText: View {
    let seconds: TimeInterval
    @ScaledMetric private var size: CGFloat

    init(_ seconds: TimeInterval, size: CGFloat = 34) {
        self.seconds = seconds
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    var body: some View {
        let words = Formatting.duration(seconds).split(separator: " ")
        words.enumerated().reduce(Text(verbatim: "")) { text, word in
            let isUnit = word.element.first?.isLetter == true
            let part = Text(verbatim: String(word.element)).font(.custom("Rockwell-Bold", fixedSize: isUnit ? size * 0.5 : size))
            return word.offset == 0 ? part : Text("\(text)\(Text(verbatim: isUnit ? "\u{2009}" : " ").font(.custom("Rockwell-Bold", fixedSize: size * 0.5)))\(part)")
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .contentTransition(.numericText())
        // Rockwell sits high in its line, which would crowd the words above and leave a hole below.
        .padding(.top, size * 0.12).padding(.bottom, -size * 0.14)
        .accessibilityLabel(Formatting.duration(seconds))
    }
}
