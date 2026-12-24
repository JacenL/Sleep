import SwiftUI

/// One subject on a page: a running stitch, then the content on the page's own ground. Nothing floats in a box, so the
/// order and the size of the type say what matters.
struct Block<Content: View>: View {
    var stitched = true
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stitched { RunningStitch().padding(.bottom, Spacing.block) }
            content.labeledContentStyle(BlockValueStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, Spacing.block)
    }
}

/// A piece sewn on: the only filled shape on a page, kept for something you can act on.
struct Patch<Content: View>: View {
    var padding: CGFloat = Spacing.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Palette.surface, in: .rect(cornerRadius: Spacing.patchCornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Spacing.patchCornerRadius)
                    .inset(by: 4)
                    .stroke(Palette.secondaryText.opacity(0.45), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 4]))
                    .accessibilityHidden(true)
            }
    }
}

/// The seam between two subjects.
struct RunningStitch: View {
    var color = Palette.secondaryText.opacity(0.5)

    var body: some View {
        SeamLine()
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [7, 6]))
            .frame(height: 1.5)
            .accessibilityHidden(true)
    }

    private struct SeamLine: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 1, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

/// The system style draws values in the faint secondary label colour and truncates at the largest text sizes.
private struct BlockValueStyle: LabeledContentStyle {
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
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .contentMargins(.top, Spacing.s, for: .scrollContent)
        .background(Palette.background)
    }
}

/// The words above and below a group of rows. The system draws them too faintly to read on this ground.
struct ListCaption<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { Group { content }.foregroundStyle(Palette.secondaryText) }
}

extension Section where Parent == ListCaption<Text>, Content: View, Footer == EmptyView {
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { ListCaption { Text(title) } })
    }
}

/// Shared chrome for the three tabs.
struct TabScreen<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(Dashboard.self) private var dashboard
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // At the largest sizes the row above the tabs has no room for its words, so it joins the page.
                if size.isAccessibilitySize { QuickRow(stacked: true).padding(.bottom, Spacing.xl) }
                content
            }
            // Before the first data arrives there is no content, and the page would shrink to its margins.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xl)
        }
        .background(Palette.background.ignoresSafeArea())
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .onAppear { dashboard.journal.tab(title, isShowing: true) }
        .onDisappear { dashboard.journal.tab(title, isShowing: false) }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
    }
}
