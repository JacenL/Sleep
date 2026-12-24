import SwiftUI

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
    }
}

/// The name of a section.
struct BlockTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Typography.heading).accessibilityAddTraits(.isHeader) }
}

/// A plain symbol beside a row, in a column of its own so that text lines up. Used only where the symbol tells rows apart.
struct RowSymbol: View {
    let name: String
    var tint: Color = Palette.secondaryText
    init(_ name: String, tint: Color = Palette.secondaryText) { self.name = name; self.tint = tint }

    var body: some View {
        Image(systemName: name).font(.body.weight(.medium)).foregroundStyle(tint)
            .frame(width: 28).accessibilityHidden(true)
    }
}

/// Hold, then slide: reads along something inside a scrolling page without taking over the page's own scrolling.
/// Reports nil when the finger lifts.
struct HoldAndSlide: UIGestureRecognizerRepresentable {
    var isOn = true
    let moved: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.18
        press.isEnabled = isOn
        return press
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) { recognizer.isEnabled = isOn }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: moved(context.converter.localLocation)
        default: moved(nil)
        }
    }
}

/// Words to choose between, with a line that slides under the chosen one.
struct WordPicker<Option: Hashable & RawRepresentable>: View where Option.RawValue == String {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    /// Spoken by VoiceOver for the group. Not shown.
    let title: String
    let options: [Option]
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = selection == option
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.22)) { selection = option }
                } label: {
                    Text(option.rawValue)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Color.primary : Palette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Capsule().fill(Color.primary).frame(height: 3)
                                    .matchedGeometryEffect(id: "chosen", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(alignment: .bottom) { Rectangle().fill(Palette.secondaryText.opacity(0.3)).frame(height: 1).padding(.bottom, 1) }
        // The options share one row, so past this size words would break. Apple's segmented control doesn't grow either.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Ways onward at the foot of a page.
struct RowLinks<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            RunningStitch()
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id { Rectangle().fill(Palette.secondaryText.opacity(0.25)).frame(height: 0.5) }
                }
            }
        }
        .labelStyle(RowLabelStyle())
        .buttonStyle(PressableStyle())
    }
}

private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.m) {
            configuration.title.foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.s)
            Chevron()
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Anything that opens something gives slightly under the finger.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : .spring(duration: 0.35, bounce: 0.3), value: configuration.isPressed)
    }
}

/// The one filled button on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Palette.onInk)
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, Spacing.l)
            .background(Palette.ink, in: .rect(cornerRadius: Spacing.patchCornerRadius))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isPressed)
            .contentShape(.rect)
    }
}
