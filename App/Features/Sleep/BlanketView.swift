import SleepScience
import SwiftUI

/// What the blanket is knitted from: one row per night, newest first, from the first recorded night.
struct BlanketPattern: Sendable {
    let nights: [NightSummary]
    let axis: NightAxis
    let rows: [Knit.Row]
    let recorded: Int
    let estimated: Int

    init(nights all: [NightSummary], calendar: Calendar) {
        // Tonight isn't a missing night yet, and neither are the nights before the first record.
        let first = all.firstIndex { $0.duration != nil } ?? all.endIndex
        let last = all.lastIndex { $0.duration != nil }.map { $0 + 1 } ?? first
        let nights = Array(all[first..<max(first, last)].reversed())
        let axis = NightAxis(nights.flatMap { night in night.day.mainSleep.map { (night.id, $0.span) } }, calendar: calendar)
        self.nights = nights
        self.axis = axis
        rows = nights.map { night in
            guard let duration = night.duration else { return Knit.Row(isMissing: true) }
            return Knit.Row(spans: night.day.mainSleep.flatMap(\.fragments).map { axis.span($0, on: night.id, calendar: calendar) },
                            shade: DisplayConventions.blanketShade(hours: duration / 3600))
        }
        recorded = nights.count { $0.duration != nil }
        estimated = nights.count(where: \.estimated)
    }

    /// Roomy while the blanket is young, finer as it grows, so a year still fits a few screens.
    var rowHeight: CGFloat {
        switch rows.count {
        case ..<10: 18
        case ..<22: 12
        case ..<61: 7
        case ..<181: 4.5
        default: 3
        }
    }
}

struct BlanketView: View {
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let environment: AppEnvironment
    /// The recent nights. The app refreshes every minute, so the blanket is knitted again only when these differ.
    /// Edits to older nights happen on another screen, and coming back starts the task afresh.
    let recent: [SleepDay]

    @State private var pattern: BlanketPattern?
    @State private var picture: UIImage?
    @State private var width: CGFloat = 0
    @State private var knitted = 0.0
    @State private var selected: Int?
    @State private var failed = false

    private struct Key: Equatable { let recent: [SleepDay]; let width: CGFloat }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let pattern, let picture {
                HStack(alignment: .center) {
                    Text("^[\(pattern.recorded) night](inflect: true) knitted").font(.headline)
                    Spacer()
                    ShareLink(item: BlanketPicture(pattern: pattern), preview: SharePreview("Sleep blanket", image: Image(uiImage: picture))) {
                        Label("Share blanket", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 34, height: 34)
                            .background(Palette.inset, in: Circle())
                            .overlay {
                                Circle().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
                            }
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                }.padding(.bottom, -Spacing.s)
                hours(pattern.axis)
                blanket(pattern, picture)
                if let selected, pattern.nights.indices.contains(selected) { detail(pattern.nights[selected]) }
                YarnKey()
                Text("Each row is one night, newest at the top. The shape shows when you slept, and deeper blue means longer."
                     + (pattern.estimated == pattern.recorded ? " All of these are estimates of time in bed." : pattern.estimated > 0 ? " \(pattern.estimated) are estimates." : ""))
                    .font(.caption).foregroundStyle(Palette.secondaryText)
            } else if failed {
                Text("Couldn’t read your nights. Pull down on Sleep history to try again.").font(.footnote).foregroundStyle(Palette.secondaryText)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: Key(recent: recent, width: width)) { await knit() }
    }

    private func knit() async {
        guard width > 0 else { return }
        let history = NightlyHistory(environment: environment)
        history.period = .year
        await history.load()
        guard !Task.isCancelled else { return }
        guard let report = history.report else { failed = true; return }
        let (width, scale) = (width, scale)
        let result = await Task.detached(priority: .userInitiated) {
            let pattern = BlanketPattern(nights: report.nights, calendar: report.calendar)
            return (pattern, Knit.image(pattern.rows, width: width, rowHeight: pattern.rowHeight, scale: scale))
        }.value
        guard !Task.isCancelled else { return }
        (pattern, picture) = result
        guard knitted == 0 else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: min(1.8, 0.7 + Double(result.0.rows.count) * 0.02))) { knitted = 1 }
    }

    private func hours(_ axis: NightAxis) -> some View {
        GeometryReader { geo in
            ForEach(axis.ticks, id: \.self) { tick in
                Text(NightAxis.label(tick)).fixedSize().position(x: geo.size.width * axis.position(hours: Double(tick)), y: 8)
            }
        }
        .frame(height: 18).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
    }

    private func blanket(_ pattern: BlanketPattern, _ picture: UIImage) -> some View {
        let height = picture.size.height
        return Image(uiImage: picture)
            .resizable()
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 0.75)
            }
            .mask(alignment: .bottom) { Rectangle().frame(height: height * knitted) }
            .overlay(alignment: .top) {
                if let selected {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.white.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(hex: 0xFFE9C4).opacity(0.95), lineWidth: 1.5))
                        .frame(height: max(8, pattern.rowHeight + 4))
                        .offset(y: CGFloat(selected) * pattern.rowHeight - 2)
                }
            }
            .overlay(alignment: .top) { KnittingNeedle().padding(.horizontal, -9).offset(y: height * (1 - knitted) - 6) }
            .contentShape(Rectangle())
            .onTapGesture { point in
                let row = min(pattern.rows.count - 1, max(0, Int(point.y / pattern.rowHeight)))
                withAnimation(.snappy) { selected = row == selected ? nil : row }
            }
            .padding(.top, 6)
            .sensoryFeedback(.selection, trigger: selected)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("blanket")
            .accessibilityLabel("Sleep blanket, one row per night")
            .accessibilityValue(spoken(pattern.nights[min(selected ?? 0, pattern.nights.count - 1)]))
            .accessibilityAdjustableAction { direction in
                let current = selected ?? 0
                selected = direction == .increment ? max(0, current - 1) : min(pattern.nights.count - 1, current + 1)
            }
    }

    private func spoken(_ night: NightSummary) -> String {
        [Formatting.day(night.id), night.status, night.duration.map(Formatting.duration)].compactMap(\.self).joined(separator: ", ")
    }

    private func detail(_ night: NightSummary) -> some View {
        DayLink(day: night.day) {
            HStack(spacing: Spacing.m) {
                IconBadge(systemName: "moon.zzz.fill", tint: Palette.sleep, size: 32, symbolSize: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatting.day(night.id)).font(.subheadline.weight(.semibold))
                    if let bed = night.firstBed, let wake = night.lastWake {
                        Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.caption).foregroundStyle(Palette.secondaryText)
                    } else {
                        Text(night.status).font(.caption).foregroundStyle(Palette.secondaryText)
                    }
                }
                Spacer(minLength: 0)
                Text(night.duration.map(Formatting.duration) ?? "—").font(Typography.rowNumeral)
                Chevron()
            }
            .padding(Spacing.m).frame(minHeight: 48).background(Palette.inset, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(scheme == .dark ? Color.white.opacity(0.07) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .transition(.opacity.combined(with: .offset(y: -6)))
    }
}

/// Which yarn is which. The steps are fixed hours and not a judgement against the target.
private struct YarnKey: View {
    var body: some View {
        let steps = DisplayConventions.blanketHourSteps.map { Int($0) }
        let labels = ["<\(steps[0]) h"] + zip(steps, steps.dropFirst()).map { "\($0)–\($1)" } + ["\(steps.last!) h+"]
        HStack(spacing: Spacing.xs) {
            ForEach(Array(zip(Knit.Yarn.shades, labels).enumerated()), id: \.offset) { _, pair in
                VStack(spacing: Spacing.xs) {
                    Image(uiImage: Self.swatch(pair.0)).resizable(resizingMode: .tile).frame(height: 15)
                        .clipShape(.rect(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                    Text(pair.1).font(.caption2.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Yarn by hours slept, from pale for under \(steps[0]) hours to deep blue for \(steps.last!) or more")
    }

    private static func swatch(_ yarn: UInt32) -> UIImage {
        let shade = Knit.Yarn.shades.firstIndex(of: yarn) ?? 0
        return Knit.image(Array(repeating: Knit.Row(spans: [0..<1.01], shade: shade), count: 2), width: Knit.stitch * 4, rowHeight: 7, scale: 3)
    }
}

/// The blanket as a picture to keep or send. Drawn only when the share sheet asks for it.
struct BlanketPicture: Transferable, Sendable {
    let pattern: BlanketPattern

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { await $0.png() }.suggestedFileName("sleep-blanket.png")
    }

    @MainActor func png() -> Data {
        let picture = Knit.image(pattern.rows, width: 340, rowHeight: max(pattern.rowHeight, 3), scale: 3)
        let first = pattern.nights.last?.id, last = pattern.nights.first?.id
        let card = VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sleep blanket").font(.title2.weight(.semibold))
                if let first, let last {
                    Text(Formatting.longDay(first) + " – " + Formatting.longDay(last)).font(.footnote).opacity(0.75)
                }
            }
            Image(uiImage: picture)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .top) { KnittingNeedle().padding(.horizontal, -9).offset(y: -6) }
            YarnKey().environment(\.colorScheme, .dark)
            Text("One row per night, newest at the top").font(.caption).opacity(0.75)
        }
        .foregroundStyle(.white).frame(width: 340).padding(28).background(Sky(.night).top)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage?.pngData() ?? Data()
    }
}

#Preview("Blanket") {
    ScrollView { Card { BlanketView(environment: .preview(.irregular), recent: []) }.padding() }
        .background(Palette.background).environment(Dashboard(environment: .preview(.irregular)))
}
