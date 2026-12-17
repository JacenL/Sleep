import SwiftUI

/// Surface card: one step lighter than the background, 20 pt corners,
/// no border, no shadow.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .labeledContentStyle(CardValueStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
            .background(Palette.surface, in: .rect(cornerRadius: Spacing.cardCornerRadius))
    }
}

/// The system style draws values in the faint secondary label colour and truncates at the largest text sizes.
private struct CardValueStyle: LabeledContentStyle {
    @Environment(\.dynamicTypeSize) private var size
    func makeBody(configuration: Configuration) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            configuration.label
            if !size.isAccessibilitySize { Spacer(minLength: Spacing.m) }
            configuration.content.foregroundStyle(Palette.secondaryText)
        }
    }
}

/// Keeps the native row layout and only darkens the value, which is usually the number that matters.
struct ReadableValueStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent { configuration.content.foregroundStyle(Palette.secondaryText) } label: { configuration.label }
            .labeledContentStyle(.automatic)
    }
}

/// Shared screen chrome: background colour and margins.
struct ScreenScaffold<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.cardGap) {
                content
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.m)
        }
        .background(Palette.background)
        .navigationTitle(title)
    }
}
