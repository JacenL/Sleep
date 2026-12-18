import SwiftUI
import Charts
import SleepScience

struct SleepView: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var month = false
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        ScreenScaffold(title: "Sleep") {
            if let data = dashboard.snapshot {
                if let latest = data.days.last(where: \.hasNightData) ?? data.days.last(where: \.hasData) {
                    SleepCover(day: latest, isToday: latest.day == data.days.last?.day)
                } else { EmptyHistory() }
                Card(padding: 16) { NightlyHistoryLink() }
                if !data.recorded.isEmpty { DebtCard(ledger: data.ledger) }
                if data.days.contains(where: \.hasData) {
                    Picker("History", selection: $month) {
                        Text("Timeline").tag(false)
                        Text("Month").tag(true)
                    }.pickerStyle(.segmented)
                    Card {
                        if month {
                            MonthView(model: MonthModel(environment: dashboard.environment), need: data.ledger.sleepNeedHours,
                                      revision: data.createdAt)
                        } else {
                            VStack(spacing: 6) {
                                TimelineHeader()
                                let usual = data.forecast?.schedule.isDefault == false ? data.forecast?.schedule : nil
                                ForEach(data.recent.reversed(), id: \.day) { day in
                                    DayLink(day: day) { TimelineRow(day: day, usual: usual) }
                                        .buttonStyle(PressableStyle())
                                }
                                Text((usual == nil ? "" : "The shaded band is your usual night. ") + "Striped bars are estimates, and days run noon to noon.")
                                    .font(.caption).foregroundStyle(Palette.secondaryText)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                            }
                        }
                    }
                }
            } else { EmptyHistory() }
        }
        .toolbar {
            DataLink()
            Button("Add", systemImage: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) {
            EntryEditorView(target: .new) { start, end in
                do {
                    try dashboard.environment.manual.add(start: start, end: end)
                    Task {
                        do { try await dashboard.environment.runDetection() }
                        catch { self.error = error.localizedDescription }
                        await dashboard.refresh()
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
        .alert("Couldn’t save", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

private struct SleepCover: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var type
    let day: SleepDay
    let isToday: Bool

    var body: some View {
        let night = NightSummary(day: day)
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(isToday ? "Last night" : "Latest · " + Formatting.day(day.day)).font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }
                    Spacer(minLength: 12)
                    if let duration = night.duration {
                        Text(Formatting.duration(duration))
                            .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                            .contentTransition(.numericText())
                    } else {
                        Text("No night recorded").font(.title2.bold())
                    }
                    if let bed = night.firstBed, let rise = night.lastWake {
                        Text(Formatting.time(bed) + " – " + Formatting.time(rise))
                            .font(.subheadline.weight(.medium).monospacedDigit())
                    }
                    Spacer(minLength: 12)
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
                .background {
                    MoonLake()
                        .overlay(Color(hex: 0x121732).opacity(type > .large ? 0.62 : 0))
                }
                HStack(spacing: 8) {
                    Image(systemName: day.noSleepDetected || day.mainSleep.contains { $0.origins.contains(.motionDetected) }
                          ? "iphone" : "moon.stars")
                    if day.mainSleep.isEmpty {
                        Text(day.noSleepMarked ? day.nightStatus : "Add a sleep entry")
                    } else {
                        Text(night.estimated ? "Estimated time in bed · " + night.source : night.source)
                    }
                    Spacer(minLength: 0)
                }
                .font(.footnote.weight(.medium)).foregroundStyle(Color(hex: 0xDFDFF9))
                .padding(.horizontal, 20).padding(.bottom, 16).padding(.top, 6)
                .background(Color(hex: 0x141A38))
            }
            .foregroundStyle(.white).multilineTextAlignment(.leading)
            .clipShape(.rect(cornerRadius: Spacing.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Review or edit this night")
    }
}

struct NightCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let day: SleepDay
    let need: Double

    var body: some View {
        let asleep = day.mainSleep.reduce(0) { $0 + $1.asleepDuration }
        Card {
            VStack(alignment: .leading, spacing: 14) {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    CardTitle("Last night")
                    Spacer()
                    DataLink(title: day.hasNightData ? "Manage" : "Add sleep", symbol: "pencil", minHeight: 44)
                        .font(.subheadline.weight(.semibold))
                }
                .frame(minHeight: 28).padding(.vertical, -8)
                if day.mainSleep.isEmpty {
                    HStack(spacing: Spacing.m) {
                        IconBadge(symbol: "moon.zzz.fill")
                        Text(day.nightStatus).foregroundStyle(Palette.secondaryText)
                    }
                } else {
                    Text(Formatting.duration(asleep)).font(Typography.largeNumeral)
                    VStack(spacing: Spacing.s) {
                        ProgressBar(fraction: asleep / (need * 3600), estimated: day.mainSleep.contains { $0.quality == .estimated })
                        HStack {
                            Text("\(Formatting.time(day.mainSleep.map(\.start).min()!)) – \(Formatting.time(day.mainSleep.map(\.end).max()!))")
                            Spacer()
                            Text("\(Formatting.duration(need * 3600)) target").foregroundStyle(Palette.secondaryText)
                        }.font(.subheadline.monospacedDigit())
                    }
                    Text(SleepDataViewModel.originText(day.mainSleep.reduce(into: Set()) { $0.formUnion($1.origins) }))
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}

/// Sleep against the target. Stripes mark estimated time in bed, as on the timeline.
private struct ProgressBar: View {
    let fraction: Double
    let estimated: Bool

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.sleep.opacity(0.14))
                .overlay(alignment: .leading) {
                    SleepBar(estimated: estimated).frame(width: max(12, geo.size.width * min(1, fraction)))
                }
        }
        .frame(height: 12).accessibilityHidden(true)
    }
}

/// Recorded sleep is solid, estimated sleep is striped (DESIGN.md, "Measured vs predicted").
private struct SleepBar: View {
    let estimated: Bool
    var body: some View {
        Capsule().fill(Palette.sleep).overlay {
            if estimated {
                Canvas { context, size in
                    for x in stride(from: 0.0, to: size.width + 16, by: 6) {
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: 0))
                        line.addLine(to: CGPoint(x: x - size.height * 0.7, y: size.height))
                        context.stroke(line, with: .color(.white.opacity(0.5)), lineWidth: 1.5)
                    }
                }.clipShape(Capsule())
            }
        }
    }
}

struct DebtCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let ledger: DebtLedger
    /// Insights adds the nightly changes under the running balance.
    var showsChanges = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle("Estimated sleep debt")
                    Spacer()
                    NavigationLink { Contributions(ledger: ledger) } label: {
                        Label("Nightly changes", systemImage: "info.circle").labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                }.padding(.vertical, -8)
                let compact = !showsChanges && size <= .large
                HStack(spacing: 14) {
                    Text(Formatting.duration(ledger.balanceHours * 3600)).font(Typography.largeNumeral)
                        .layoutPriority(1)
                    if compact {
                        Spacer(minLength: 0)
                        trend.frame(maxWidth: 116)
                    }
                }
                Text("over \(ledger.entries.count - ledger.daysWithoutData) of the last 14 nights · \(Formatting.duration(ledger.sleepNeedHours * 3600)) target")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                if !compact { trend.padding(.top, Spacing.s) }
                if showsChanges { NightlyChanges(ledger: ledger) }
                if ledger.entries.contains(where: \.noSleepDetected) {
                    Label("Includes automatic zero-sleep estimates", systemImage: "iphone").font(.footnote)
                }
                if ledger.daysWithoutData > 0 {
                    Text("Limited data · missing nights leave the balance unchanged.").font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    private var trend: some View {
        Chart {
            ForEach(ledger.entries, id: \.day) { entry in
                AreaMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [Palette.sleep.opacity(0.35), Palette.sleep.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.sleep).lineStyle(.init(lineWidth: 3, lineCap: .round))
            }
            if let last = ledger.entries.last {
                PointMark(x: .value("Day", last.day), y: .value("Debt in hours", last.balanceHours))
                    .symbol { Circle().fill(Palette.surface).strokeBorder(Palette.sleep, lineWidth: 3).frame(width: 13, height: 13) }
            }
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            if !size.isAccessibilitySize && (showsChanges || size > .large) {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .frame(height: showsChanges || size > .large ? 104 : 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep debt trend")
        .accessibilityValue(Formatting.duration(ledger.balanceHours * 3600))
        .accessibilityHint("Open Nightly changes for individual nights.")
        .accessibilityChartDescriptor(DebtAudioGraph(ledger: ledger))
    }
}

/// The change each night made to the balance, as listed in Nightly changes. Direction carries the meaning.
private struct NightlyChanges: View {
    let ledger: DebtLedger

    var body: some View {
        Text("Change each night").font(.subheadline.weight(.semibold)).padding(.top, Spacing.m)
        Chart {
            ForEach(ledger.entries.filter { $0.sleepHours != nil }, id: \.day) { entry in
                BarMark(x: .value("Day", entry.day, unit: .day), y: .value("Change in hours", entry.change), width: .ratio(0.6))
                    .cornerRadius(4)
                    .foregroundStyle(Palette.sleep.opacity(entry.change > 0 ? 1 : 0.55))
            }
            RuleMark(y: .value("No change", 0)).foregroundStyle(Palette.secondaryText.opacity(0.4)).lineStyle(.init(lineWidth: 1))
        }
        .chartYAxis(.hidden).chartXAxis(.hidden)
        .frame(height: 76)
        .accessibilityChartDescriptor(ChangeAudioGraph(ledger: ledger))
        Text("Above the line added to your debt. Below it paid some back.")
            .font(.footnote).foregroundStyle(Palette.secondaryText)
    }
}

private struct Contributions: View {
    let ledger: DebtLedger
    var body: some View {
        CozyList {
            Section("Change in estimated debt") {
                ForEach(ledger.entries.reversed(), id: \.day) { entry in
                    LabeledContent {
                        if entry.sleepHours == nil { Text("Unknown") }
                        else {
                            Text((entry.change > 0 ? "+" : entry.change < 0 ? "−" : "") + Formatting.duration(abs(entry.change) * 3600))
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(Formatting.day(entry.day))
                            if entry.noSleepDetected {
                                Text("Phone estimated no overnight sleep").font(.caption).foregroundStyle(Palette.secondaryText)
                            } else if entry.containsEstimatedSleep {
                                Text("Includes estimated time in bed").font(.caption).foregroundStyle(Palette.secondaryText)
                            }
                        }
                    }
                }
            }
            MethodLink()
        }
        .navigationTitle("Nightly changes").navigationBarTitleDisplayMode(.inline)
    }
}

struct DayLink<Label: View>: View {
    @Environment(Dashboard.self) private var dashboard
    let day: SleepDay
    @ViewBuilder let label: Label
    var body: some View {
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: { label }
        .accessibilityIdentifier("day-" + day.day.formatted(.iso8601.year().month().day()))
    }
}

/// A row wraps at local noon. Use elapsed time for both endpoints and the
/// midnight guide so the two occurrences of a repeated hour remain distinct.
struct SleepTimelineScale {
    private let window: DateInterval
    private let calendar: Calendar
    let midnightPosition: Double

    init(day: Date, calendar: Calendar) {
        let midnight = calendar.startOfDay(for: day)
        let end = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
        let start = calendar.date(byAdding: .day, value: -1, to: end)!
        window = DateInterval(start: start, end: end)
        self.calendar = calendar
        midnightPosition = midnight.timeIntervalSince(start) / window.duration
    }

    /// Where a local clock time falls on this row. Evening times belong to the date before.
    func position(of time: ClockTime) -> Double? {
        let day = time.hour >= 12 ? window.start : window.end
        guard let date = time.on(day: day, in: calendar), window.contains(date) else { return nil }
        return date.timeIntervalSince(window.start) / window.duration
    }

    func spans(for fragment: DateInterval) -> [Range<Double>] {
        guard fragment.duration > 0 else { return [] }
        if fragment.duration >= window.duration { return [0..<1] }
        let offset = fragment.start.timeIntervalSince(window.start).truncatingRemainder(dividingBy: window.duration)
        let start = offset < 0 ? offset + window.duration : offset
        let end = start + fragment.duration
        if end <= window.duration { return [(start / window.duration)..<(end / window.duration)] }
        return [(start / window.duration)..<1, 0..<((end - window.duration) / window.duration)]
    }
}

private enum TimelineMetrics {
    static let label: CGFloat = 40
    static let value: CGFloat = 76
}

private struct TimelineHeader: View {
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        if !size.isAccessibilitySize {
            HStack(spacing: Spacing.m) {
                Color.clear.frame(width: TimelineMetrics.label, height: 1)
                HStack {
                    Image(systemName: "sun.max")
                    Spacer()
                    Image(systemName: "moon.stars")
                    Spacer()
                    Image(systemName: "sun.max")
                }
                Color.clear.frame(width: TimelineMetrics.value, height: 1)
            }
            .font(.caption).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
        }
    }
}

private struct TimelineRow: View {
    let day: SleepDay
    let usual: HabitualSchedule?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.day, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(Palette.secondaryText)
                Text(day.day, format: .dateTime.day()).font(.subheadline.weight(.semibold))
            }.frame(width: size.isAccessibilitySize ? nil : TimelineMetrics.label, alignment: .leading)
            if day.episodes.isEmpty {
                Text(day.nightStatus).font(.footnote).foregroundStyle(Palette.secondaryText)
                Spacer(minLength: 0)
            } else {
                track.frame(height: 20)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatting.duration(day.totalSleep)).font(.footnote.weight(.semibold))
                    // A nap alone must not read as a short night.
                    if day.mainSleep.isEmpty {
                        Text(day.noSleepMarked ? "No night sleep" : "Nap only").font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                }.frame(width: size.isAccessibilitySize ? nil : TimelineMetrics.value, alignment: .trailing)
            }
        }
        .monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
    }

    private var track: some View {
        let scale = SleepTimelineScale(day: day.day, calendar: .current)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.secondaryText.opacity(0.09))
                if let usual, let onset = scale.position(of: usual.onset), let wake = scale.position(of: usual.wake), onset < wake {
                    Rectangle().fill(Palette.sleep.opacity(0.17))
                        .frame(width: geo.size.width * (wake - onset)).offset(x: geo.size.width * onset)
                }
                Rectangle().fill(Palette.secondaryText.opacity(0.35)).frame(width: 1).offset(x: geo.size.width * scale.midnightPosition)
                ForEach(day.episodes, id: \.start) { episode in
                    ForEach(episode.fragments, id: \.start) { fragment in
                        ForEach(scale.spans(for: fragment), id: \.self) { span in
                            SleepBar(estimated: episode.quality == .estimated)
                                .frame(width: max(4, geo.size.width * (span.upperBound - span.lowerBound)), height: 14)
                                .offset(x: geo.size.width * span.lowerBound)
                        }
                    }
                }
            }.clipShape(.capsule)
        }
    }
}

#Preview { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview())) }
