import SwiftUI

/// A symbol in a soft tinted circle. The tint repeats the meaning of the label beside it and never replaces it.
struct IconBadge: View {
    let symbol: String
    var tint = Palette.sleep
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: .circle)
            .accessibilityHidden(true)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
    }
}

/// Section title inside a card.
struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

/// Links grouped in one card, each with a badge and a chevron.
struct RowLinks<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id { Divider().padding(.leading, 64) }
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
        HStack(spacing: Spacing.m) {
            configuration.icon
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.sleep)
                .frame(width: 34, height: 34).background(Palette.sleep.opacity(0.14), in: .circle)
            configuration.title.foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.s)
            Chevron()
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Cards and rows that open something give slightly under the finger.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
