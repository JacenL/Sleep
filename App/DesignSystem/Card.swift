import SwiftUI

/// Surface card: rounded and quiet, with a soft shadow in light mode and a faint top edge in dark mode.
struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = Spacing.card
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Spacing.cardCornerRadius, style: .continuous)
        content
            .labeledContentStyle(CardValueStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                // On the shape alone. A shadow on the whole card also blurs the text inside it.
                shape.fill(Palette.surface)
                    .shadow(color: scheme == .dark ? .clear : Color(hex: 0x5A3E2B).opacity(0.07), radius: 14, y: 6)
            }
            .overlay {
                if scheme == .dark {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                }
            }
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

/// Every list screen: the app's surface and background in place of the system greys.
struct CozyList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            content.listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }
}

/// Shared screen chrome: margins, and a soft wash of colour behind the title that fades into the background.
struct ScreenScaffold<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var wash = Palette.sleep
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.cardGap) {
                content
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xl)
        }
        .background {
            Palette.background.overlay(alignment: .top) {
                LinearGradient(colors: [wash.opacity(scheme == .dark ? 0.22 : 0.16), wash.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 360)
            }
            .ignoresSafeArea()
        }
        .navigationTitle(title)
    }
}
