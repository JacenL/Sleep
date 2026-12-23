import Observation
import SleepScience
import SwiftUI

/// One night and the waking day after it, read from the store so that it stays live while the user edits.
@MainActor @Observable
final class DayDetailModel {
    let day: Date
    private let environment: AppEnvironment
    private let calendar: Calendar

    private(set) var record: SleepDay
    /// Entries this app stored for the day. Health records are not listed because the app can't change them.
    private(set) var entries: [SleepEntry] = []
    private(set) var markedByHand = false
    /// Recomputed from the current log. Nil when there is too little history for Energy to show a forecast.
    private(set) var forecast: DayForecast?
    private(set) var hasLoaded = false
    var error: String?

    init(record: SleepDay, environment: AppEnvironment, calendar: Calendar = .current) {
        self.record = record
        day = record.day
        self.environment = environment
        self.calendar = calendar
    }

    var includesHealth: Bool { record.episodes.contains { $0.origins.contains(.healthKit) } }
    var canMarkNoSleep: Bool { !record.hasNightData }

    /// Use only what had been logged up to the end of this day, over the same range Energy reads, so later
    /// nights can't change an earlier forecast.
    func load(now: Date = .now) async {
        do {
            let end = min(now, calendar.startOfDay(offsetBy: 1, from: day).addingTimeInterval(-1))
            let settings = environment.settings()
            let need = settings.sleepNeedHours
            let type = settings.circadianType
            let allowance = Double(settings.fallAsleepMinutes) * 60
            let history = try await environment.combined.history(days: Dashboard.historyDays, endingAt: end, calendar: calendar,
                fallAsleepAllowance: allowance)
            let stored = try environment.manual.stored(onDay: day)
            let (day, calendar) = (day, calendar)
            let result = await Task.detached(priority: .userInitiated) { () -> DayForecast? in
                guard history.days.suffix(DisplayConventions.debtWindowDays).contains(where: \.hasNightData) else { return nil }
                return EnergyForecaster(circadianType: type, sleepNeedHours: need, calendar: calendar,
                                        estimates: .live, fallAsleepAllowance: allowance)
                    .forecast(episodes: history.episodes, noSleepDays: history.noSleepDays,
                              detectedNoSleepDays: history.detectedNoSleepDays, for: day)
            }.value
            record = history.days.last ?? SleepDay(day: day)
            entries = stored.entries
            markedByHand = stored.markedNoSleep
            forecast = result
            hasLoaded = true
        } catch { self.error = error.localizedDescription }
    }

    func save(_ entry: SleepEntry?, start: Date, end: Date) async {
        await perform {
            if let entry { try environment.manual.update(entry, start: start, end: end) }
            else { try environment.manual.add(start: start, end: end) }
        }
    }

    func delete(_ entry: SleepEntry) async { await perform { try environment.manual.delete(entry) } }

    func setNoSleep(_ marked: Bool) async {
        await perform {
            if marked { try environment.manual.markNoSleep(nightEndingOn: day) }
            else { try environment.manual.unmarkNoSleep(nightEndingOn: day) }
        }
    }

    private func perform(_ action: () throws -> Void) async {
        do {
            try action()
            // A correction can free or settle a recent night.
            try await environment.runDetection(calendar: calendar)
        } catch { self.error = error.localizedDescription }
        await load()
        NotificationCenter.default.post(name: .sleepDataChanged, object: self)
    }
}

struct DayDetailView: View {
    @State var model: DayDetailModel
    @State private var editing: EditorTarget?
    @State private var confirmRemoval = false

    var body: some View {
        CozyList {
            recorded
            stored
            energy
        }
        .navigationTitle(Formatting.day(model.day))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Add", systemImage: "plus") { editing = .night(model.day) } }
        .sheet(item: $editing) { target in
            let entry: SleepEntry? = if case .entry(let entry) = target { entry } else { nil }
            EntryEditorView(target: target, onDelete: entry.map { entry in { Task { await model.delete(entry) } } }) { start, end in
                Task { await model.save(entry, start: start, end: end) }
            }
        }
        .alert("Couldn’t update this day", isPresented: .constant(model.error != nil)) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .task { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { change in
            guard change.object as? DayDetailModel !== model else { return }
            Task { await model.load() }
        }
    }

    private var recorded: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.l) {
                let night = NightSummary(day: model.record)
                HStack(alignment: .top, spacing: Spacing.m) {
                    IconBadge(systemName: "moon.zzz.fill", tint: Palette.sleep, size: 40, symbolSize: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        if let duration = night.duration, duration > 0 {
                            DurationText(duration, size: 42)
                            Text(model.record.mainSleep.count > 1 ? "overnight, in \(model.record.mainSleep.count) parts" : "overnight")
                                .font(.subheadline).foregroundStyle(Palette.secondaryText)
                        } else {
                            Text(model.record.nightStatus).font(.title3.weight(.semibold))
                        }
                    }
                }.accessibilityElement(children: .combine)
                if !model.record.episodes.isEmpty { NightStrip(day: model.record) }
            }
            .padding(.vertical, Spacing.s)
            ForEach(model.record.episodes, id: \.start) { episode in
                let isNap = model.record.naps.contains(episode)
                HStack(alignment: .top, spacing: Spacing.m) {
                    IconBadge(systemName: isNap ? "powersleep" : "bed.double.fill",
                              tint: isNap ? Palette.energyHigh : Palette.sleep, size: 30, symbolSize: 13)
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent {
                            Text(Formatting.duration(episode.asleepDuration)).monospacedDigit()
                        } label: {
                            Text((isNap ? "Nap · " : "") + "\(Formatting.time(episode.start)) – \(Formatting.time(episode.end))").monospacedDigit()
                        }
                        Text(SleepDataViewModel.originText(episode.origins)).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }.accessibilityElement(children: .combine)
            }
        } footer: {
            if model.includesHealth {
                Text("Change Health records in the Health app. An entry you add here replaces Health for the time it covers.")
            }
        }
    }

    private var stored: some View {
        Section("Your entries") {
            ForEach(model.entries) { entry in
                Button { editing = .entry(entry) } label: {
                    HStack {
                        IconBadge(systemName: "square.and.pencil", tint: Palette.accent, size: 28, symbolSize: 13)
                        Text("\(Formatting.time(entry.start)) – \(Formatting.time(entry.end ?? entry.start))")
                            .monospacedDigit()
                        Spacer()
                        Image(systemName: "pencil").foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
                    }.contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Edit or delete")
                .accessibilityIdentifier("day-entry")
                .swipeActions { Button("Delete", role: .destructive) { Task { await model.delete(entry) } } }
            }
            if model.record.noSleepDetected {
                Button("Clear automatic no-sleep estimate", role: .destructive) { confirmRemoval = true }
                    .confirmationDialog("Leave this night unknown?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                        Button("Clear estimate", role: .destructive) { Task { await model.setNoSleep(false) } }
                    } message: {
                        Text("Automatic detection will skip this night. You can still add an entry by hand.")
                    }
            } else if model.markedByHand {
                Button("Remove “I didn’t sleep”") { Task { await model.setNoSleep(false) } }
            } else if model.canMarkNoSleep {
                Button("I didn’t sleep") { Task { await model.setNoSleep(true) } }
            }
            Button("Add sleep or a nap", systemImage: "plus") { editing = .night(model.day) }
        }
    }

    private var energy: some View {
        Section {
            if let forecast = model.forecast {
                VStack(spacing: 0) {
                    EnergyCurve(forecast: forecast, sky: Sky(.dusk), events: forecast.events).frame(height: 200)
                    CurveTimes(forecast: forecast).padding([.horizontal, .bottom], Spacing.l).background(Sky(.dusk).hill)
                }
                .background(SkyBackground(sky: Sky(.dusk))).listRowInsets(EdgeInsets())
                LabeledContent("Predicted peak", value: forecast.todayPercent.formatted(.percent.precision(.fractionLength(0))))
                // Wind-down is a planning prompt, and the plan in force on a past day isn't stored.
                ForEach(forecast.events.filter { $0.kind != .windDown }, id: \.self) { event in
                    let sameDay = Calendar.current.isDate(event.time, inSameDayAs: model.day)
                    LabeledContent(event.kind == .dailyPeak ? "Likely peak time" : event.kind.title,
                                   value: "About " + (sameDay ? Formatting.time(event.time) : Formatting.moment(event.time)))
                }
                if forecast.filledNightCount > 0 || forecast.schedule.isDefault {
                    Text("Limited data · filled \(forecast.filledNightCount) of \(forecast.inputDays.count) nights")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            } else if model.hasLoaded {
                Text("There isn’t enough recorded sleep before this day for an estimate.").foregroundStyle(Palette.secondaryText)
            } else { ProgressView() }
        } header: { Text("Estimated energy") } footer: {
            if model.forecast != nil {
                Text("Worked out now from your current log and target, using sleep up to this day. It can differ from what Energy showed at the time.")
            }
        }
    }
}

/// The night drawn against the clock, naps included.
private struct NightStrip: View {
    let day: SleepDay

    var body: some View {
        let calendar = Calendar.current
        let axis = NightAxis(day.episodes.map { (day.day, $0.span) }, calendar: calendar)
        let mixed = day.episodes.contains { $0.quality == .estimated } && day.episodes.contains { $0.quality != .estimated }
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Capsule().fill(Palette.inset).frame(height: 14)
                ForEach(day.episodes, id: \.start) { episode in
                    ForEach(episode.fragments, id: \.start) { fragment in
                        let span = axis.span(fragment, on: day.day, calendar: calendar)
                        SleepBar(striped: mixed && episode.quality == .estimated)
                            .frame(width: max(5, geo.size.width * (span.upperBound - span.lowerBound)), height: 14)
                            .offset(x: geo.size.width * span.lowerBound)
                    }
                }
                ForEach(axis.ticks, id: \.self) { tick in
                    Text(NightAxis.label(tick)).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondaryText).fixedSize()
                        .position(x: geo.size.width * axis.position(hours: Double(tick)), y: 28)
                }
            }
        }
        .frame(height: 36).accessibilityHidden(true)
    }
}

extension SleepDay {
    var nightStatus: String {
        if noSleepDetected { return "No sleep detected · phone estimate" }
        return noSleepMarked ? "No sleep logged" : "No night recorded"
    }
}

#Preview("Typical") {
    let calendar = Calendar.current
    NavigationStack {
        DayDetailView(model: DayDetailModel(record: SleepDay(day: calendar.startOfDay(offsetBy: -3, from: .now)), environment: .preview(.irregular)))
    }
}

#Preview("No data") {
    NavigationStack {
        DayDetailView(model: DayDetailModel(record: SleepDay(day: Calendar.current.startOfDay(for: .now)), environment: .preview(.empty)))
    }
}
