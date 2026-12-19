import SwiftUI

/// Surface card. Elevated softly in light mode and rim-lit along its top edge in dark mode.
struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = Spacing.card
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Spacing.cardCornerRadius, style: .continuous)
        content
            .labeledContentStyle(CardValueStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                ZStack {
                    shape.fill(Palette.surface)
                        .shadow(
                            color: scheme == .dark ? .clear : Color(hex: 0x171E34).opacity(0.045),
                            radius: 12,
                            y: 5
                        )
                    if let tint {
                        shape.fill(
                            LinearGradient(
                                colors: [tint.opacity(scheme == .dark ? 0.14 : 0.06), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                if scheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.11), .white.opacity(0.045), .white.opacity(0.015)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                } else {
                    shape.strokeBorder(Color(hex: 0x171E34).opacity(0.055), lineWidth: 0.5)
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
        .contentMargins(.top, Spacing.s, for: .scrollContent)
        .contentMargins(.bottom, Spacing.tabBarClearance, for: .scrollContent)
        .background(Palette.background)
    }
}

/// Where a hero is relative to the bar above it.
private enum HeroPosition {
    /// Below the bar, sliding up behind it, or gone.
    case resting, sliding, past

    nonisolated init(_ frame: CGRect) {
        // Roughly the middle of the inline title, from the top of the screen.
        let titleLine: CGFloat = 96
        self = frame.maxY < titleLine ? .past : frame.minY < titleLine ? .sliding : .resting
    }
}

/// Shared chrome for the three tabs. A hero, if there is one, runs edge to edge and up behind the bar.
struct TabScreen<Hero: View, Content: View>: View {
    let title: String
    /// The colour behind the bar. It also shows when the page is pulled down.
    var ceiling: Color?
    @ViewBuilder let hero: Hero
    @ViewBuilder let content: Content
    @State private var position = HeroPosition.resting

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .background(alignment: .top) {
                        if let ceiling { ceiling.frame(height: 900).offset(y: -899) }
                    }
                    // The bar turns back to the page's own colours once the sky has slid out from behind its title.
                    .onGeometryChange(for: HeroPosition.self) { HeroPosition($0.frame(in: .global)) } action: { now in
                        withAnimation(.easeOut(duration: 0.2)) { position = now }
                    }
                VStack(spacing: Spacing.cardGap) { content }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, ceiling == nil ? Spacing.s : Spacing.l)
                    .padding(.bottom, Spacing.xl + Spacing.tabBarClearance)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(title)
        .toolbarTitleDisplayMode(ceiling == nil ? .inlineLarge : .inline)
        .toolbarColorScheme(ceiling != nil && position != .past ? .dark : nil, for: .navigationBar)
        .toolbar {
            if ceiling != nil {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.headline).foregroundStyle(position == .past ? Color.primary : .white)
                        // Out of the way while large figures pass behind it.
                        .opacity(position == .sliding ? 0 : 1)
                }
            }
        }
    }
}

extension TabScreen where Hero == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, ceiling: nil, hero: { EmptyView() }, content: content)
    }
}
