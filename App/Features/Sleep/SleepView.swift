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
                if !data.recorded.isEmpty {
                    DebtCard(ledger: data.ledger)
                } else { EmptyHistory() }
                if let day = data.days.last, day.hasData { NightCard(day: day) }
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
                            VStack(spacing: 12) {
                                Text("Noon  ·  Midnight  ·  Noon").font(.caption).foregroundStyle(Palette.secondaryText)
                                let usual = data.forecast?.schedule.isDefault == false ? data.forecast?.schedule : nil
                                ForEach(data.recent.reversed(), id: \.day) { day in
                                    DayLink(day: day) { TimelineRow(day: day, usual: usual) }
                                        .buttonStyle(.plain)
                                }
                                Text("Striped bars show estimates. Times wrap at noon." + (usual == nil ? "" : " Dashed lines mark your usual bedtime and wake time.")).font(.caption).foregroundStyle(Palette.secondaryText)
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

struct NightCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let day: SleepDay
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Text("Last night").font(.headline)
                    Spacer()
                    DataLink(title: day.hasNightData ? "Manage" : "Add sleep", symbol: "pencil", minHeight: 44).font(.subheadline)
                }
                if day.mainSleep.isEmpty {
                    Text(day.nightStatus).foregroundStyle(Palette.secondaryText)
                } else {
                    if day.mainSleep.contains(where: { $0.quality == .estimated }) {
                        Text("Includes estimated time in bed").font(.caption).foregroundStyle(Palette.secondaryText)
                    }
                    Text(Formatting.duration(day.mainSleep.reduce(0) { $0 + $1.asleepDuration }))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                    ForEach(day.mainSleep, id: \.start) { episode in
                        Text("\(Formatting.time(episode.start)) – \(Formatting.time(episode.end))")
                        Text(SleepDataViewModel.originText(episode.origins)).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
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
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Estimated sleep debt").font(.headline)
                    Spacer()
                    NavigationLink { Contributions(ledger: ledger) } label: {
                        Label("Nightly changes", systemImage: "info.circle").labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                }
                Text(Formatting.duration(ledger.balanceHours * 3600))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("\(ledger.entries.count - ledger.daysWithoutData) of 14 nights · \(Formatting.duration(ledger.sleepNeedHours * 3600)) target")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                Chart(ledger.entries, id: \.day) { entry in
                    LineMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                        .foregroundStyle(Palette.sleep).lineStyle(.init(lineWidth: 2.5))
                    if entry.sleepHours != nil {
                        PointMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                            .foregroundStyle(Palette.sleep).symbolSize(24)
                    }
                }.chartYAxis(.hidden).chartXAxis { if !size.isAccessibilitySize { AxisMarks(values: .automatic(desiredCount: 3)) } }
                    .frame(height: 86)
                    .accessibilityChartDescriptor(DebtAudioGraph(ledger: ledger))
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
}

/// The change each night made to the balance, as listed in Nightly changes. Direction carries the meaning.
private struct NightlyChanges: View {
    @Environment(\.dynamicTypeSize) private var size
    let ledger: DebtLedger

    var body: some View {
        Text("Change each night").font(.subheadline.bold()).padding(.top, 4)
        Chart {
            ForEach(ledger.entries.filter { $0.sleepHours != nil }, id: \.day) { entry in
                BarMark(x: .value("Day", entry.day, unit: .day), y: .value("Change in hours", entry.change))
                    .foregroundStyle(Palette.sleep.opacity(entry.change > 0 ? 1 : 0.55))
            }
            RuleMark(y: .value("No change", 0)).foregroundStyle(Color.secondary.opacity(0.5)).lineStyle(.init(lineWidth: 1))
        }
        .chartYAxis(.hidden)
        .chartXAxis { if !size.isAccessibilitySize { AxisMarks(values: .automatic(desiredCount: 3)) } }
        .frame(height: 70)
        .accessibilityChartDescriptor(ChangeAudioGraph(ledger: ledger))
        Text("Bars above the line added to your estimated debt. Bars below reduced it.")
            .font(.footnote).foregroundStyle(Palette.secondaryText)
    }
}

private struct Contributions: View {
    let ledger: DebtLedger
    var body: some View {
        List {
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
        }.navigationTitle("Nightly changes")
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

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.midX, y: rect.minY)); $0.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
    }
}

private struct TimelineRow: View {
    let day: SleepDay
    let usual: HabitualSchedule?
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text(day.day, format: .dateTime.weekday(.abbreviated).day()).frame(width: size.isAccessibilitySize ? nil : 64, alignment: .leading)
            if day.episodes.isEmpty {
                Spacer()
                Text(day.nightStatus).foregroundStyle(Palette.secondaryText)
            } else {
                let scale = SleepTimelineScale(day: day.day, calendar: .current)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.secondary.opacity(0.12))
                        Rectangle().fill(.secondary.opacity(0.4)).frame(width: 1)
                            .offset(x: geo.size.width * scale.midnightPosition)
                        ForEach(day.episodes, id: \.start) { episode in
                            ForEach(episode.fragments, id: \.start) { fragment in
                                ForEach(scale.spans(for: fragment), id: \.self) { span in
                                    Capsule().fill(Palette.sleep)
                                        .overlay {
                                            if episode.quality == .estimated {
                                                Canvas { context, size in
                                                    for x in stride(from: 0.0, to: size.width + 16, by: 5) {
                                                        var line = Path()
                                                        line.move(to: CGPoint(x: x, y: 0))
                                                        line.addLine(to: CGPoint(x: x - 10, y: size.height))
                                                        context.stroke(line, with: .color(.white.opacity(0.6)), lineWidth: 1)
                                                    }
                                                }.clipShape(Capsule())
                                            }
                                        }
                                        .frame(width: geo.size.width * (span.upperBound - span.lowerBound))
                                        .offset(x: geo.size.width * span.lowerBound)
                                }
                            }
                        }
                        if let usual {
                            ForEach([usual.onset, usual.wake], id: \.self) { time in
                                if let position = scale.position(of: time) {
                                    Line().stroke(Color.primary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                                        .frame(width: 1).offset(x: geo.size.width * position)
                                }
                            }
                        }
                    }.clipped()
                }.frame(height: 14)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatting.duration(day.totalSleep))
                    // A nap alone must not read as a short night.
                    if day.mainSleep.isEmpty {
                        Text(day.noSleepMarked ? "No night sleep" : "Nap only").font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                }.frame(minWidth: 74, alignment: .trailing)
            }
            Image(systemName: "chevron.right").foregroundStyle(Palette.secondaryText)
        }.font(.caption.monospacedDigit()).frame(minHeight: 44).contentShape(Rectangle())
    }
}

#Preview { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview())) }
