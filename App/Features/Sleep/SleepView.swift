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
                            MonthView(days: data.days, need: data.ledger.sleepNeedHours)
                        } else {
                            VStack(spacing: 12) {
                                Text("Noon  ·  Midnight  ·  Noon").font(.caption).foregroundStyle(.secondary)
                                ForEach(data.recent.reversed(), id: \.day) { day in
                                    NavigationLink { DayDetail(day: day) } label: { TimelineRow(day: day) }
                                        .buttonStyle(.plain)
                                }
                                Text("Striped bars show estimates. Times wrap at noon.").font(.caption).foregroundStyle(.secondary)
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
                    DataLink(title: day.hasNightData ? "Manage" : "Add sleep", symbol: "pencil").font(.subheadline)
                }
                if day.mainSleep.isEmpty {
                    Text(day.nightStatus).foregroundStyle(.secondary)
                } else {
                    if day.mainSleep.contains(where: { $0.quality == .estimated }) {
                        Text("Includes estimated time in bed").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(Formatting.duration(day.mainSleep.reduce(0) { $0 + $1.asleepDuration }))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                    ForEach(day.mainSleep, id: \.start) { episode in
                        Text("\(Formatting.time(episode.start)) – \(Formatting.time(episode.end))")
                        Text(SleepDataViewModel.originText(episode.origins)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private extension SleepDay {
    var nightStatus: String {
        if noSleepDetected { return "No sleep detected · phone estimate" }
        return noSleepMarked ? "No sleep logged" : "No night recorded"
    }
}

struct DebtCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let ledger: DebtLedger
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Estimated sleep debt").font(.headline)
                    Spacer()
                    NavigationLink { Contributions(ledger: ledger) } label: {
                        Label("Nightly changes", systemImage: "info.circle").labelStyle(.iconOnly)
                    }
                }
                Text(Formatting.duration(ledger.balanceHours * 3600))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("\(ledger.entries.count - ledger.daysWithoutData) of 14 nights · \(Formatting.duration(ledger.sleepNeedHours * 3600)) target")
                    .font(.subheadline).foregroundStyle(.secondary)
                Chart(ledger.entries, id: \.day) { entry in
                    LineMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                        .foregroundStyle(Palette.sleep).lineStyle(.init(lineWidth: 2.5))
                    if entry.sleepHours != nil {
                        PointMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                            .foregroundStyle(Palette.sleep).symbolSize(24)
                    }
                }.chartYAxis(.hidden).chartXAxis { if !size.isAccessibilitySize { AxisMarks(values: .automatic(desiredCount: 3)) } }
                    .frame(height: 86)
                if ledger.entries.contains(where: \.noSleepDetected) {
                    Label("Includes automatic zero-sleep estimates", systemImage: "iphone").font(.footnote)
                }
                if ledger.daysWithoutData > 0 {
                    Text("Limited data · missing nights leave the balance unchanged.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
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
                                Text("Phone estimated no overnight sleep").font(.caption).foregroundStyle(.secondary)
                            } else if entry.containsEstimatedSleep {
                                Text("Includes estimated time in bed").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            MethodLink()
        }.navigationTitle("Nightly changes")
    }
}

private struct TimelineRow: View {
    let day: SleepDay
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text(day.day, format: .dateTime.weekday(.abbreviated).day()).frame(width: size.isAccessibilitySize ? nil : 64, alignment: .leading)
            if day.episodes.isEmpty {
                Spacer()
                Text(day.nightStatus).foregroundStyle(.secondary)
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.secondary.opacity(0.12))
                        Rectangle().fill(.secondary.opacity(0.4)).frame(width: 1).offset(x: geo.size.width / 2)
                        ForEach(day.episodes, id: \.start) { episode in
                            ForEach(episode.fragments, id: \.start) { fragment in
                                ForEach([-1, 0], id: \.self) { shift in
                                    let start = fraction(fragment.start) + Double(shift)
                                    let width = min(1, fragment.duration / 86400)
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
                                        .frame(width: geo.size.width * width)
                                        .offset(x: geo.size.width * start)
                                }
                            }
                        }
                    }.clipped()
                }.frame(height: 14)
                Text(Formatting.duration(day.totalSleep)).frame(minWidth: 74, alignment: .trailing)
            }
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }.font(.caption.monospacedDigit()).frame(minHeight: 32).contentShape(Rectangle())
    }

    private func fraction(_ date: Date) -> Double {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hours = ((parts.hour ?? 0) + 12) % 24
        let minutes = hours * 60 + (parts.minute ?? 0)
        return Double(minutes) / 1440
    }
}

private struct MonthView: View {
    let days: [SleepDay]
    let need: Double
    @State private var previous = false
    private let calendar = Calendar.current
    var body: some View {
        let today = days.last?.day ?? Date.now
        let date = calendar.date(byAdding: .month, value: previous ? -1 : 0, to: today)!
        let first = calendar.dateInterval(of: .month, for: date)!.start
        let padding = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: date)!.count
        VStack(spacing: 16) {
            HStack {
                Button("Previous month", systemImage: "chevron.left") { previous = true }.disabled(previous)
                Spacer()
                Text(first, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button("Next month", systemImage: "chevron.right") { previous = false }.disabled(!previous)
            }.labelStyle(.iconOnly)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 12) {
                ForEach(0..<7, id: \.self) { i in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7]).foregroundStyle(.secondary)
                }
                ForEach(0..<(padding + count), id: \.self) { index in
                    let current = calendar.date(byAdding: .day, value: index - padding, to: first)!
                    if index < padding { Color.clear }
                    else if let day = days.first(where: { $0.day == current }) {
                        NavigationLink { DayDetail(day: day) } label: {
                            VStack(spacing: 3) {
                                ZStack {
                                    Circle().stroke(.secondary.opacity(0.3), lineWidth: 3)
                                    Circle().trim(from: 0, to: min(1, day.totalSleep / (need * 3600)))
                                        .stroke(Palette.sleep, lineWidth: 3).rotationEffect(.degrees(-90))
                                    Text(current, format: .dateTime.day())
                                }.frame(height: 32)
                                Text(day.hasData ? String(format: "%d:%02d", Int(day.totalSleep / 3600), Int(day.totalSleep / 60) % 60) : "–")
                                    .font(.caption2).minimumScaleFactor(0.65)
                            }
                        }.buttonStyle(.plain)
                    } else { Text(current, format: .dateTime.day()).foregroundStyle(.tertiary) }
                }
            }.font(.caption)
            Text("Hours and minutes · a full ring meets your target.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct DayDetail: View {
    let day: SleepDay
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var confirmRemoval = false
    var body: some View {
        List {
            if day.mainSleep.isEmpty { Text(day.nightStatus) }
            ForEach(day.episodes, id: \.start) { episode in
                VStack(alignment: .leading, spacing: 6) {
                    Text((day.naps.contains(episode) ? "Nap · " : "") + Formatting.duration(episode.asleepDuration)).font(.headline)
                    Text("\(Formatting.time(episode.start)) – \(Formatting.time(episode.end))")
                    Text(SleepDataViewModel.originText(episode.origins)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if day.noSleepDetected {
                Button("Clear automatic no-sleep estimate", role: .destructive) { confirmRemoval = true }
                    .confirmationDialog("Leave this night unknown?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                        Button("Clear estimate", role: .destructive) {
                            do {
                                try dashboard.environment.manual.unmarkNoSleep(nightEndingOn: day.day)
                                Task { await dashboard.refresh() }
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    } message: {
                        Text("Automatic detection will skip this night. You can still add an entry by hand.")
                    }
            }
            DataLink(title: "Manage entries", symbol: "pencil")
        }.navigationTitle(Formatting.day(day.day))
            .alert("Couldn’t clear estimate", isPresented: .constant(error != nil)) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }
}

#Preview { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview())) }
