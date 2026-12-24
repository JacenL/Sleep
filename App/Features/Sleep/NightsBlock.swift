import SleepScience
import SwiftUI

/// The same nights three ways: each one in detail, the month at a glance, or the whole year as a blanket.
struct NightsBlock: View {
    enum Mode: String, CaseIterable { case timeline = "Timeline", month = "Month", blanket = "Blanket" }
    @Environment(Dashboard.self) private var dashboard
    /// Remembered, so the view you like is the one you find.
    @AppStorage("nightsView") private var mode = Mode.timeline
    let data: Dashboard.Snapshot

    var body: some View {
        Block {
            VStack(spacing: Spacing.l) {
                WordPicker(title: "View", options: Mode.allCases, selection: $mode)
                Group {
                    switch mode {
                    case .timeline: Timeline(data: data)
                    case .month:
                        MonthView(model: MonthModel(environment: dashboard.environment), need: data.ledger.sleepNeedHours, revision: data.createdAt)
                    case .blanket: BlanketView(environment: dashboard.environment, recent: data.days)
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

private struct Timeline: View {
    private enum Metrics {
        static let label: CGFloat = 36
        static let value: CGFloat = 82
    }

    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false
    let data: Dashboard.Snapshot

    var body: some View {
        let calendar = Calendar.current
        let nights = data.recent.reversed() as [SleepDay]
        let axis = NightAxis(nights.flatMap { day in day.episodes.map { (day.day, $0.span) } }, calendar: calendar)
        let episodes = nights.flatMap(\.episodes)
        let mixed = episodes.contains { $0.quality == .estimated } && episodes.contains { $0.quality != .estimated }
        let usual = data.forecast?.schedule.isDefault == false ? data.forecast?.schedule : nil
        VStack(spacing: 0) {
            if !size.isAccessibilitySize {
                HStack(spacing: Spacing.m) {
                    Color.clear.frame(width: Metrics.label, height: 1)
                    GeometryReader { geo in
                        ForEach(axis.ticks, id: \.self) { tick in
                            Text(NightAxis.label(tick)).fixedSize().position(x: geo.size.width * axis.position(hours: Double(tick)), y: 8)
                        }
                    }.frame(height: 18)
                    Color.clear.frame(width: Metrics.value, height: 1)
                }
                .font(.caption2.weight(.medium)).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
            }
            ForEach(Array(nights.enumerated()), id: \.element.day) { index, day in
                DayLink(day: day) {
                    row(day, axis, usual, mixed, calendar, delay: Double(index) * 0.025)
                }
                .buttonStyle(PressableStyle())
            }
            Text(caption(usual: usual != nil, mixed: mixed, allEstimated: !episodes.isEmpty && episodes.allSatisfy { $0.quality == .estimated }))
                .font(.caption).foregroundStyle(Palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, Spacing.m)
        }
        .onAppear { grown = true }
    }

    private func caption(usual: Bool, mixed: Bool, allEstimated: Bool) -> String {
        [usual ? "The shaded band is your usual night." : nil,
         mixed ? "Flecked rows are estimates." : allEstimated ? "All of these are estimates of time in bed." : nil]
            .compactMap(\.self).joined(separator: " ")
    }

    private func row(_ day: SleepDay, _ axis: NightAxis, _ usual: HabitualSchedule?, _ mixed: Bool, _ calendar: Calendar, delay: Double) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            // Rockwell's figures fill their line, so without a gap they reach into the weekday above.
            VStack(alignment: .leading, spacing: 3) {
                Text(day.day, format: .dateTime.weekday(.abbreviated)).font(.caption2).foregroundStyle(Palette.secondaryText)
                Text(day.day, format: .dateTime.day()).font(Typography.rowNumeral)
            }.frame(width: size.isAccessibilitySize ? nil : Metrics.label, alignment: .leading)
            if day.episodes.isEmpty {
                Text(day.nightStatus)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        ForEach(axis.ticks, id: \.self) { tick in
                            Path { path in
                                let x = geo.size.width * axis.position(hours: Double(tick))
                                path.move(to: CGPoint(x: x, y: 2))
                                path.addLine(to: CGPoint(x: x, y: 42))
                            }
                            .stroke(Palette.secondaryText.opacity(0.14), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
                        }
                        if let band = usual.flatMap({ axis.span(from: $0.onset, to: $0.wake, on: day.day, calendar: calendar) }) {
                            Rectangle()
                                .fill(Palette.inset)
                                .frame(width: geo.size.width * (band.upperBound - band.lowerBound), height: 44)
                                .offset(x: geo.size.width * band.lowerBound)
                        }
                        ForEach(day.episodes, id: \.start) { episode in
                            ForEach(episode.fragments, id: \.start) { fragment in
                                let span = axis.span(fragment, on: day.day, calendar: calendar)
                                SleepBar(striped: mixed && episode.quality == .estimated)
                                    .frame(width: max(8, geo.size.width * (span.upperBound - span.lowerBound)), height: 23)
                                    // Knitted from bedtime on, never stretched.
                                    .mask(alignment: .leading) { Rectangle().scaleEffect(x: grown || reduceMotion ? 1 : 0, anchor: .leading) }
                                    .offset(x: geo.size.width * span.lowerBound)
                                    .animation(.easeInOut(duration: 0.5).delay(delay), value: grown)
                            }
                        }
                    }.frame(height: geo.size.height)
                }.frame(height: 44)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Formatting.duration(day.totalSleep))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    // A nap alone must not read as a short night.
                    if day.mainSleep.isEmpty {
                        Text("Nap only").font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                }.frame(width: size.isAccessibilitySize ? nil : Metrics.value, alignment: .trailing)
            }
        }
        .monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
    }
}
