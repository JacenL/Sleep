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

    /// Which row a height down the blanket falls in.
    func row(at y: CGFloat) -> Int { min(rows.count - 1, max(0, Int(y / rowHeight))) }

    /// Roomy while the blanket is young, finer as it grows, so a year still fits a few screens.
    var rowHeight: CGFloat {
        switch rows.count {
        case ..<10: 22
        case ..<22: 17
        case ..<61: 11
        case ..<181: 5
        default: 3
        }
    }

    /// Dates down the side: every night while they fit, then the first night of each week, then of each month. The newest
    /// night always has its own.
    func dates(calendar: Calendar) -> [(row: Int, text: String)] {
        let every = nights.count < 22 ? nil : nights.count < 61 ? Calendar.Component.weekOfYear : .month
        // Newest first, so a week or a month starts on the last of its rows.
        let marks = nights.indices.filter { row in
            guard let every else { return true }
            return row + 1 == nights.count ? false : !calendar.isDate(nights[row].id, equalTo: nights[row + 1].id, toGranularity: every)
        }
        let room = Int((14 / rowHeight).rounded(.up))
        return ((nights.isEmpty ? [] : [0]) + marks.filter { $0 > 0 && (every == nil || $0 >= room) }).map { row in
            let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            return (row, nights[row].id.formatted(every == .month && row > 0 ? style.month(.abbreviated) : style.month(.abbreviated).day()))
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
    /// A finger is running over the rows.
    @State private var isReading = false
    @State private var failed = false

    /// Room for "Dec 20" beside the rows.
    private static let margin: CGFloat = 50

    private struct Key: Equatable { let recent: [SleepDay]; let width: CGFloat }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let pattern, let picture {
                HStack(alignment: .center) {
                    Text("^[\(pattern.recorded) night](inflect: true) knitted").font(Typography.heading)
                    Spacer()
                    ShareLink(item: BlanketPicture(pattern: pattern), preview: SharePreview("Sleep blanket", image: Image(uiImage: picture))) {
                        Label("Share blanket", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                }.padding(.bottom, -Spacing.s)
                VStack(alignment: .leading, spacing: Spacing.m) {
                    hours(pattern.axis)
                    blanket(pattern, picture)
                }
                .padding(.leading, Self.margin)
                .overlay(alignment: .bottomLeading) { dates(pattern).frame(height: picture.size.height) }
                if let selected, pattern.nights.indices.contains(selected) { detail(pattern.nights[selected]) }
                YarnKey()
                Text("Each row is one night, newest at the top. Hold and slide a finger over them to read each one. The shape shows when you slept, and the colour how long."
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
        guard width > Self.margin else { return }
        let history = NightlyHistory(environment: environment)
        history.period = .year
        await history.load()
        guard !Task.isCancelled else { return }
        guard let report = history.report else { failed = true; return }
        let (width, scale) = (width - Self.margin, scale)
        let result = await Task.detached(priority: .userInitiated) {
            let pattern = BlanketPattern(nights: report.nights, calendar: report.calendar)
            return (pattern, Knit.image(pattern.rows, width: width, rowHeight: pattern.rowHeight, scale: scale, plainGround: true))
        }.value
        guard !Task.isCancelled else { return }
        (pattern, picture) = result
        guard knitted == 0 else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: min(1.8, 0.7 + Double(result.0.rows.count) * 0.02))) { knitted = 1 }
    }

    private func dates(_ pattern: BlanketPattern) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(pattern.dates(calendar: .current), id: \.row) { mark in
                Text(mark.text).fixedSize().frame(height: 14)
                    .offset(y: (CGFloat(mark.row) + 0.5) * pattern.rowHeight - 7)
            }
        }
        .frame(width: Self.margin)
        .font(.caption2.weight(.medium).monospacedDigit()).foregroundStyle(Palette.secondaryText)
        .dynamicTypeSize(...DynamicTypeSize.large).accessibilityHidden(true)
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
            .mask(alignment: .bottom) { Rectangle().frame(height: height * knitted) }
            .overlay(alignment: .top) {
                if let selected {
                    Rectangle().strokeBorder(Color(hex: 0xF2A63C), lineWidth: 2)
                        .frame(height: max(8, pattern.rowHeight + 4))
                        .offset(y: CGFloat(selected) * pattern.rowHeight - 2)
                }
            }
            .overlay(alignment: .top) { KnittingNeedle().padding(.leading, -4).padding(.trailing, -10).offset(y: height * (1 - knitted) - 12) }
            .contentShape(Rectangle())
            .onTapGesture { point in
                let row = pattern.row(at: point.y)
                withAnimation(.snappy) { selected = row == selected ? nil : row }
            }
            .gesture(HoldAndSlide { point in
                if let point { selected = pattern.row(at: point.y) }
                guard isReading != (point != nil) else { return }
                withAnimation(.spring(duration: 0.28, bounce: 0.25)) { isReading = point != nil }
            })
            .padding(.top, 10)
            .sensoryFeedback(.selection, trigger: selected)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("blanket")
            .accessibilityLabel("Sleep blanket, one row per night")
            .accessibilityValue(spoken(pattern.nights[min(selected ?? 0, pattern.nights.count - 1)]))
            .accessibilityAdjustableAction { direction in
                let current = selected ?? 0
                selected = direction == .increment ? max(0, current - 1) : min(pattern.nights.count - 1, current + 1)
            }
            // Outside the element above, whose frame should stay that of the blanket.
            .overlay(alignment: .top) {
                if isReading, let selected, pattern.nights.indices.contains(selected) {
                    LiftedRow(night: pattern.nights[selected], row: pattern.rows[selected])
                        // Above the finger, so the hand never covers it.
                        .offset(y: CGFloat(selected) * pattern.rowHeight - LiftedRow.height - 20)
                        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
    }

    private func spoken(_ night: NightSummary) -> String {
        [Formatting.day(night.id), night.status, night.duration.map(Formatting.duration)].compactMap(\.self).joined(separator: ", ")
    }

    private func detail(_ night: NightSummary) -> some View {
        DayLink(day: night.day) {
            HStack(spacing: Spacing.m) {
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
            .words(for: night)
            .padding(Spacing.m).frame(minHeight: 48).background(Palette.surface, in: .rect(cornerRadius: Spacing.patchCornerRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .transition(.opacity.combined(with: .offset(y: -6)))
    }
}

private extension View {
    /// Moves with whatever holds it, but sets new words where they belong at once. Sliding to a longer duration while the
    /// row is still lifting would otherwise leave it hanging over the edge until the movement ends.
    func words(for night: NightSummary) -> some View { id(night.id).transaction { $0.animation = nil }.geometryGroup() }
}

/// The row under the finger, lifted off the blanket and close enough to count its stitches.
private struct LiftedRow: View {
    @Environment(\.displayScale) private var scale
    @State private var width: CGFloat = 0
    let night: NightSummary
    let row: Knit.Row

    static let height: CGFloat = 74

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(Formatting.day(night.id)).font(Typography.rowNumeral)
                if let bed = night.firstBed, let wake = night.lastWake {
                    Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                }
                Spacer(minLength: Spacing.s)
                Text(night.duration.map(Formatting.duration) ?? night.status).font(Typography.rowNumeral).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, Spacing.m)
            .words(for: night)
            Color.clear.frame(height: 28)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .overlay {
                    if width > 0 { Image(uiImage: Knit.image([row, row], width: width, rowHeight: 14, scale: scale, stitch: 9)) }
                }
        }
        .padding(.top, Spacing.m)
        .frame(height: Self.height, alignment: .top)
        .background(Palette.surface)
        .clipShape(.rect(cornerRadius: Spacing.patchCornerRadius))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
        .padding(.horizontal, -Spacing.xs)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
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
                    Image(uiImage: Self.swatch(pair.0)).resizable(resizingMode: .tile).frame(height: 15).clipped()
                    Text(pair.1).font(.caption2.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Yarn by hours slept, from cream for under \(steps[0]) hours to deep blue for \(steps.last!) or more")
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
        let picture = Knit.image(pattern.rows, width: 340, rowHeight: max(pattern.rowHeight, 3), scale: 3, plainGround: true)
        let first = pattern.nights.last?.id, last = pattern.nights.first?.id
        let card = VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sleep blanket").font(Typography.statNumeral)
                if let first, let last {
                    Text(Formatting.longDay(first) + " – " + Formatting.longDay(last)).font(.footnote).opacity(0.75)
                }
            }
            Image(uiImage: picture)
                .overlay(alignment: .top) { KnittingNeedle().padding(.horizontal, -10).offset(y: -12) }
            YarnKey().environment(\.colorScheme, .dark)
            Text("One row per night, newest at the top").font(.caption).opacity(0.75)
        }
        .foregroundStyle(.white).frame(width: 340).padding(28).background(Color(hex: 0x141D18))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage?.pngData() ?? Data()
    }
}

#Preview("Blanket") {
    ScrollView { BlanketView(environment: .preview(.irregular), recent: []).padding() }
        .background(Palette.background).environment(Dashboard(environment: .preview(.irregular)))
}
