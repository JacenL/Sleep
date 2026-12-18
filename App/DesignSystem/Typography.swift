import SwiftUI

/// Text is SF Pro. Figures are SF Pro Rounded, so a number reads as a reading and not as a sentence.
enum Typography {
    /// Large figures. Monospaced digits keep values from jittering as they update.
    static let largeNumeral = Font.system(.largeTitle, design: .rounded).weight(.semibold).monospacedDigit()
    static let statNumeral = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
    static let rowNumeral = Font.system(.body, design: .rounded).weight(.semibold).monospacedDigit()
}

/// "8 h 30 min" with the figures large and the units small. Reads as one phrase in VoiceOver.
struct DurationText: View {
    let seconds: TimeInterval
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight

    init(_ seconds: TimeInterval, size: CGFloat = 34, weight: Font.Weight = .semibold) {
        self.seconds = seconds
        self.weight = weight
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    var body: some View {
        let parts = Formatting.duration(seconds).split(separator: " ").map(String.init)
        Text(parts.enumerated().reduce(into: AttributedString()) { text, part in
            let isFigure = part.element.first?.isNumber == true
            var piece = AttributedString((part.offset == 0 ? "" : isFigure ? " " : "\u{2009}") + part.element)
            piece.font = .system(size: isFigure ? size : size * 0.5, weight: isFigure ? weight : .semibold, design: .rounded).monospacedDigit()
            text += piece
        })
        .lineLimit(1).minimumScaleFactor(0.6)
        .contentTransition(.numericText())
        .accessibilityLabel(Formatting.duration(seconds))
    }
}
