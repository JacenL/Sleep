import SleepScience
import SwiftUI

/// Every night you have: the latest one first, then all of them as knitting.
struct SleepView: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        let latest = dashboard.snapshot.flatMap { data in data.days.last(where: \.hasNightData) ?? data.days.last(where: \.hasData) }
        TabScreen(title: "Nights") {
            if let data = dashboard.snapshot, let latest {
                LatestNight(day: latest, isToday: latest.day == data.days.last?.day, need: data.ledger.sleepNeedHours, allowance: data.allowance,
                            isSoFar: dashboard.environment.manual.isSoFar(latest))
                NightsBlock(data: data)
                if !data.recorded.isEmpty { DebtBlock(ledger: data.ledger) }
                HistoryBlock(data: data)
            } else {
                EmptyHistory()
                if dashboard.snapshot != nil { RowLinks { HistoryLink() } }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button("Add", systemImage: "plus") { adding = true } }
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

/// How long the latest night was, in the largest type in the app.
private struct LatestNight: View {
    @Environment(Dashboard.self) private var dashboard
    let day: SleepDay
    let isToday: Bool
    let need: Double
    /// Time allowed for falling asleep, already off the recorded night.
    var allowance: TimeInterval = 0
    /// Shown because the app was opened, before movement confirmed the waking (SCIENCE.md 3.1).
    var isSoFar = false

    var body: some View {
        let night = NightSummary(day: day)
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(isToday ? (isSoFar ? "Last night so far" : "Last night") : "Latest night, " + Formatting.day(day.day)).font(.title3)
                if let duration = night.duration, !(duration == 0 && night.firstBed == nil) {
                    // The big figure is the night as recorded, so it agrees with the times beside it.
                    // The line below compares sleep with a target that means sleep (SCIENCE.md 3.2).
                    let asleep = night.asleep(allowance: allowance) ?? duration
                    DurationText(duration, size: 60)
                    if let bed = night.firstBed, let wake = night.lastWake {
                        Text(Formatting.time(bed) + " to " + Formatting.time(wake)).font(.title3.monospacedDigit())
                    }
                    Text(comparison(asleep: asleep, recorded: duration)).fixedSize(horizontal: false, vertical: true)
                        .font(.subheadline).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.xs)
                } else {
                    Text(day.nightStatus).font(Typography.largeNumeral)
                }
                Text(source(night)).font(.subheadline).foregroundStyle(Palette.secondaryText)
                if isSoFar {
                    Text("If you fall asleep again, this updates by itself.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(PressableStyle())
        .padding(.bottom, Spacing.block)
        .accessibilityIdentifier("last-night")
        .accessibilityHint("Review or edit this night")
    }

    private func comparison(asleep: TimeInterval, recorded: TimeInterval) -> String {
        let target = "Your target is " + Formatting.duration(need * 3600) + "."
        return asleep < recorded ? "About " + Formatting.duration(asleep) + " asleep. " + target : target
    }

    private func source(_ night: NightSummary) -> String {
        if day.mainSleep.isEmpty { return day.noSleepMarked ? "Tap to change this night" : "Tap to add your sleep" }
        return night.estimated ? "Estimated time in bed · " + night.source : night.source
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

#Preview("Typical data") { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview())) }
#Preview("No data") { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview(.empty))) }
#Preview("Permission denied") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    return NavigationStack { SleepView() }.environment(Dashboard(environment: .preview(.empty, motion: motion)))
}
