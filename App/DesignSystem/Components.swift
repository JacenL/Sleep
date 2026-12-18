import SwiftUI

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondaryText.opacity(0.7)).accessibilityHidden(true)
    }
}

/// Section title inside a card.
struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

/// Links grouped in one card, each with a plain symbol and a chevron.
struct RowLinks<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id { Divider().padding(.leading, 56) }
                    }
                }
            }
        }
        .labelStyle(RowLabelStyle())
        .buttonStyle(PressableStyle())
    }
}

private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.l) {
            configuration.icon.font(.body).foregroundStyle(Palette.secondaryText).frame(width: 24)
            configuration.title.foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.s)
            Chevron()
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Cards and rows that open something give slightly under the finger.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.35, bounce: 0.3), value: configuration.isPressed)
    }
}

/// The one filled button on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Palette.onInk)
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, Spacing.l)
            .background(Palette.ink, in: .capsule)
            .opacity(isEnabled ? configuration.isPressed ? 0.8 : 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isPressed)
            .contentShape(.capsule)
    }
}

/// Recorded sleep is solid. Estimated sleep is striped where both kinds appear together. When everything on a chart is
/// an estimate, the caption says so once and the bars stay plain (DESIGN.md, "Measured vs predicted").
struct SleepBar: View {
    var striped = false
    var body: some View {
        Capsule().fill(Palette.sleep).overlay {
            if striped {
                Canvas { context, size in
                    for x in stride(from: 0.0, to: size.width + 16, by: 6) {
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: 0))
                        line.addLine(to: CGPoint(x: x - size.height * 0.7, y: size.height))
                        context.stroke(line, with: .color(.white.opacity(0.45)), lineWidth: 1.5)
                    }
                }.clipShape(Capsule())
            }
        }
    }
}
