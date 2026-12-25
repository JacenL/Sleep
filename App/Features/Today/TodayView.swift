import SleepScience
import SwiftUI

/// The whole day in one picture: last night in stitches, the day as the yarn that comes off it, and tonight as the empty
/// stitches it is heading for.
struct TodayView: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var size
    @State private var reading: AlertnessSample?

    var body: some View {
        TabScreen(title: "Today") {
            if let data = dashboard.snapshot, let forecast = data.forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                Statement(forecast: forecast, events: events, planned: planned, now: data.createdAt, reading: reading)
                if GoodNight.isDue(events: events, forecast: forecast, now: data.createdAt) || dashboard.openBedtime != nil {
                    GoodNight().padding(.top, Spacing.l)
                }
                day(data, forecast, events, planned)
                RowLinks {
                    ForecastBasis(forecast: forecast, planned: planned)
                    MethodLink()
                }
                .padding(.top, Spacing.block)
            } else if dashboard.snapshot != nil || dashboard.error != nil {
                if dashboard.openBedtime != nil { GoodNight().padding(.bottom, Spacing.l) }
                EmptyHistory(hasCat: true)
                if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            }
        }
    }

    private func day(_ data: Dashboard.Snapshot, _ forecast: DayForecast, _ events: [EnergyEvent], _ planned: SleepPlan.Night?) -> some View {
        let calendar = Calendar.current
        let last = data.days.first { $0.day == forecast.day }
        let next = data.plan.week(data.preferences).first
        // Both nights share one clock, so tonight can be compared with last night by eye.
        let axis = NightAxis((last?.mainSleep.map { (forecast.day, $0.span) } ?? [])
                             + (next.map { [(calendar.startOfDay(for: $0.wake), DateInterval(start: min($0.bed, $0.wake), end: $0.wake))] } ?? []), calendar: calendar)
        let tonight = next.map { axis.span(DateInterval(start: min($0.bed, $0.wake), end: $0.wake), on: calendar.startOfDay(for: $0.wake), calendar: calendar) }
        // The yarn only runs into tonight when that is the night this day ends in.
        let leadsOn = next.map { abs($0.bed.timeIntervalSince(forecast.bedtime)) < 8 * 3600 } ?? false
        return VStack(alignment: .leading, spacing: 0) {
            if let last {
                LastNight(day: last, axis: axis, isSoFar: dashboard.environment.manual.isSoFar(last))
                    .padding(.top, Spacing.block + Spacing.xs)
                    .overlay(alignment: .bottomTrailing) {
                        // Feet on the knitting, tail hanging down over it.
                        if !size.isAccessibilitySize { cat(forecast, now: data.createdAt).offset(x: 6, y: TodayCat.hang - NightBand.course * 2 + 2) }
                    }
                    .zIndex(1)
            }
            if size.isAccessibilitySize {
                YarnStrip(forecast: forecast).padding(.vertical, Spacing.xl)
                ForEach(events, id: \.self) { event in
                    link(event, events, planned, data.createdAt).padding(.bottom, Spacing.l)
                }
            } else {
                YarnDay(forecast: forecast, events: events, now: data.createdAt,
                        entry: last?.mainSleep.last.map { axis.span($0.span, on: forecast.day, calendar: calendar).upperBound },
                        exit: leadsOn ? tonight?.lowerBound : nil, reading: $reading) { event in
                    link(event, events, planned, data.createdAt)
                }
                .padding(.horizontal, -Spacing.screenMargin)
            }
            SleepPlanLink(data: data, band: tonight)
        }
    }

    /// It lives through the moment being read: under a finger, or now.
    private func cat(_ forecast: DayForecast, now: Date) -> some View {
        let isUp = now >= forecast.wake && now <= forecast.bedtime && dashboard.openBedtime == nil
        let shown = reading ?? (isUp ? forecast.curve.min { abs($0.time.timeIntervalSince(now)) < abs($1.time.timeIntervalSince(now)) } : nil)
        let rest = shown.map { DisplayConventions.catRest(alertness: $0.alertness, referencePeak: forecast.referencePeak, isAsleep: $0.isAsleep) } ?? 1
        let watching = reading.map { sample in
            let passed = sample.time.timeIntervalSince(forecast.wake) / max(1, forecast.bedtime.timeIntervalSince(forecast.wake))
            return CGPoint(x: 0.9 - rest * 2.2, y: 0.35 + 0.65 * passed)
        }
        return TodayCat(rest: rest, watching: watching, hop: 0.62)
    }

    private func link(_ event: EnergyEvent, _ events: [EnergyEvent], _ planned: SleepPlan.Night?, _ now: Date) -> some View {
        NavigationLink { EventDetailView(event: event, planned: planned != nil) } label: {
            EventLabel(event: event, now: now, isNext: event == events.first { $0.time > now })
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Explains this estimate")
        .accessibilityIdentifier("event-" + event.kind.rawValue)
    }
}

/// One answer: what comes next, or the moment under the finger.
private struct Statement: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    let events: [EnergyEvent]
    let planned: SleepPlan.Night?
    let now: Date
    let reading: AlertnessSample?

    private func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        let (title, detail) = words
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(Typography.statement)
                .minimumScaleFactor(0.7)
                .lineLimit(size.isAccessibilitySize ? 3 : 1)
                .contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.title3).monospacedDigit().contentTransition(.opacity)
            // The ball says this too, but by evening it is below the first screen.
            if let live = forecast.nowPercent {
                Text("Predicted now: " + percent(live) + " of rested peak")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    .opacity(reading == nil ? 1 : 0)
            }
        }
        // Rolling digits can't keep up with a finger, so only picking the ball up and letting it go are animated.
        .animation(.snappy(duration: 0.22), value: reading == nil)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today-statement")
    }

    private var words: (String, String) {
        if let reading {
            let level = percent(RestedPeak.percent(reading.alertness, referencePeak: forecast.referencePeak))
            return (Formatting.time(reading.time), reading.isAsleep ? "In bed" : "Predicted at " + level + " of your rested peak")
        }
        // Before waking, the day ahead is what matters, and its peak is still half a day off.
        if now < forecast.wake {
            return ("Day starts", "Around " + Formatting.moment(forecast.wake) + ", in " + Formatting.duration(forecast.wake.timeIntervalSince(now)))
        }
        let next = events.first { $0.time > now && $0.time <= (planned?.bed ?? forecast.bedtime) }
        let time = next?.time ?? planned?.bed ?? forecast.bedtime
        let title = next?.kind.title ?? (planned == nil ? "Usual bedtime" : "Planned bedtime")
        let wait = time.timeIntervalSince(now)
        return (title, "Around " + Formatting.moment(time) + (wait > 0 && wait < 20 * 3600 ? ", in " + Formatting.duration(wait) : ""))
    }
}

/// Offered from wind-down until waking. Optional: nights are found without it.
private struct GoodNight: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var size

    static func isDue(events: [EnergyEvent], forecast: DayForecast, now: Date) -> Bool {
        now < forecast.wake || events.contains { $0.kind == .windDown && $0.time <= now }
    }

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(spacing: Spacing.l))
        Patch(padding: Spacing.m) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    if let bedtime = dashboard.openBedtime {
                        Text("Bedtime noted at " + Formatting.time(bedtime)).font(.headline)
                        Text(dashboard.environment.reminders.enabled
                             ? "Reminders pause until Sleep detects a wake or you log one."
                             : "Sleep can detect waking automatically.")
                            .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    } else {
                        Text("Going to bed? This marks that you were up until now. It’s optional.").font(.subheadline)
                    }
                }
                if !size.isAccessibilitySize { Spacer(minLength: 0) }
                if let bedtime = dashboard.openBedtime {
                    WakeControl(bedtime: bedtime).id(bedtime)
                } else {
                    Button { Task { await dashboard.logBedtime() } } label: {
                        Text("Good night").font(.headline).foregroundStyle(Palette.onInk).fixedSize()
                            .padding(.horizontal, Spacing.l).frame(minHeight: 44)
                            .background(Palette.ink, in: .rect(cornerRadius: Spacing.patchCornerRadius))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("good-night")
                }
            }
        }
        .animation(.snappy, value: dashboard.openBedtime)
        .sensoryFeedback(.success, trigger: dashboard.openBedtime) { _, new in new != nil }
    }
}

/// The night behind this forecast, in stitches. It opens the night, where it can be changed.
private struct LastNight: View {
    @Environment(\.dynamicTypeSize) private var size
    let day: SleepDay
    let axis: NightAxis
    /// Shown because the app was opened, before movement confirmed the waking (SCIENCE.md 3.1).
    let isSoFar: Bool
    /// The newest night already shown here, so each is made once.
    @AppStorage("knittedThrough") private var seen = 0.0

    var body: some View {
        let night = NightSummary(day: day)
        let known = (night.duration ?? 0) > 0
        DayLink(day: day) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isSoFar ? "Last night so far" : "Last night").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    if known, let duration = night.duration { DurationText(duration, size: 26) }
                    if let bed = night.firstBed, let wake = night.lastWake {
                        Text(Formatting.time(bed) + " to " + Formatting.time(wake)).font(.subheadline.monospacedDigit())
                    }
                }
                if !known {
                    Text(day.hasNightData ? day.nightStatus : "Not recorded yet. A night at your usual times is assumed.")
                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                        .padding(.trailing, size.isAccessibilitySize ? 0 : TodayCat.width)
                }
                NightBand(span: day.mainSleep.flatMap(\.fragments).map { axis.span($0, on: day.day, calendar: .current) },
                          shade: known ? DisplayConventions.blanketShade(hours: night.duration! / 3600) : nil,
                          isNew: known && day.day.timeIntervalSinceReferenceDate > seen)
                    .task(id: day.day) {
                        try? await Task.sleep(for: .seconds(2.5))
                        if known, !Task.isCancelled { seen = max(seen, day.day.timeIntervalSinceReferenceDate) }
                    }
                    // A night found while the app is open is knitted too.
                    .id([day.day.timeIntervalSinceReferenceDate, known ? 1 : 0])
                    .padding(.horizontal, -Spacing.screenMargin)
            }
            .multilineTextAlignment(.leading).foregroundStyle(Color.primary).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

private struct EventLabel: View {
    let event: EnergyEvent
    let now: Date
    let isNext: Bool

    var body: some View {
        let isPast = event.time <= now
        VStack(alignment: .leading, spacing: 1) {
            Text(event.kind.title).font(Typography.rowNumeral).foregroundStyle(isPast ? Palette.secondaryText : .primary)
            Text((event.kind == .windDown ? "" : "about ") + Formatting.time(event.time))
                .font(.subheadline.weight(isNext ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(isNext ? Palette.thread : Palette.secondaryText)
        }
        .multilineTextAlignment(.leading)
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isPast ? "Past" : "")
    }
}

/// Explain the inputs of this specific forecast, including a waking day that crosses midnight.
private struct ForecastBasis: View {
    let forecast: DayForecast
    let planned: SleepPlan.Night?

    var body: some View {
        let nights = forecast.inputDays
        let gaps = forecast.filledNightCount
        let automaticZeros = nights.filter(\.noSleepDetected).count
        let notes = [
            forecast.schedule.isDefault ? "Limited data · using the default schedule"
                : gaps > 0 ? "Limited data · filled \(gaps) of \(nights.count) nights" : nil,
            automaticZeros > 0 ? "Includes automatic zero-sleep estimates"
                : nights.contains(where: \.containsEstimatedSleep) ? "Includes estimated time in bed" : nil,
            planned.map { $0.bed != forecast.bedtime } == true
                ? "The curve ends at your usual bedtime. Wind down follows your plan." : nil,
        ].compactMap(\.self)
        NavigationLink {
            CozyList {
                Section {
                    LabeledContent("Nightly target", value: Formatting.duration(forecast.sleepNeedHours * 3600))
                    LabeledContent("Usual wake", value: forecast.schedule.wake.description)
                    LabeledContent("Usual bedtime", value: forecast.schedule.onset.description)
                    LabeledContent("Daily rhythm", value: forecast.circadianType?.title ?? "From your sleep times")
                } footer: { ListCaption {
                    Text(forecast.schedule.isDefault
                         ? "These are default times. Personal timing starts after five nights with a main sleep interval."
                         : "Times use the median of your latest \(forecast.schedule.daysUsed) nights with a main sleep interval.")
                } }
                Section {
                    DisclosureGroup("What changes predicted energy?") {
                        Text("Your sleep history, nightly target and daily rhythm shape the forecast. A nap counts once it has a wake time.")
                        Text("Length-only naps and rest timers don’t count as sleep. Meals, exercise and other notes are for comparison.")
                        Text("Check-ins help compare predictions. They don’t adjust the curve.")
                    }
                }
                Section {
                    ForecastEffectsSection()
                }
                Section {
                    ForEach(nights.reversed(), id: \.day) { day in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Formatting.day(day.day)).font(.headline)
                            if day.noSleepDetected {
                                Text("Phone estimated zero overnight sleep")
                            } else if day.noSleepMarked {
                                Text("You logged no overnight sleep")
                            } else if !day.hasNightData {
                                Text("Missing night · filled in at your usual times")
                            } else {
                                ForEach(day.mainSleep, id: \.start) { episode in
                                    Text(Formatting.duration(episode.asleepDuration) + " · " + SleepDataViewModel.originText(episode.origins))
                                    if episode.quality == .estimated && !episode.origins.contains(where: \.isTimeInBed) {
                                        Text("Estimated time in bed").font(.caption)
                                    }
                                }
                            }
                            ForEach(day.naps, id: \.start) { nap in
                                Text("Nap · " + Formatting.duration(nap.asleepDuration))
                            }
                        }
                    }
                } header: { ListCaption {
                    Text("Forecast day and \(nights.count - 1) prior days")
                } } footer: { ListCaption {
                    Text("The model uses earlier days to estimate sleep pressure. It counts 86% of an estimated night as sleep, and fills in a missing one. Debt fills one only between recorded nights, once seven of the last 14 are known.")
                } }
                MethodLink()
            }
            .navigationTitle("Forecast inputs").navigationBarTitleDisplayMode(.inline)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Forecast inputs")
                    if forecast.input.shortTerm.waking || forecast.input.shortTerm.caffeine {
                        Text("Short-term estimates on").font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(Palette.secondaryText) }
                }
            } icon: { Image(systemName: "list.bullet") }
        }
        .accessibilityIdentifier("Forecast inputs")
    }
}

extension IngreCircadianType {
    var title: String {
        switch self {
        case .morning: "Morning person"
        case .intermediate: "Somewhere in between"
        case .evening: "Evening person"
        case .extremeEvening: "Real night owl"
        }
    }
}

extension EnergyEvent.Kind {
    var title: String {
        switch self {
        case .dailyPeak: "Daily peak"
        case .lowEnergy: "Lower energy"
        case .morningPeak: "Morning peak"
        case .afternoonDip: "Afternoon dip"
        case .eveningPeak: "Evening peak"
        case .windDown: "Wind down"
        }
    }
}

#Preview("Typical data") { NavigationStack { TodayView() }.environment(Dashboard(environment: .preview())) }
#Preview("No data") { NavigationStack { TodayView() }.environment(Dashboard(environment: .preview(.empty))) }
#Preview("Permission denied") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    return NavigationStack { TodayView() }.environment(Dashboard(environment: .preview(.empty, motion: motion)))
}

private struct ForecastEffectsSection: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        @Bindable var effects = dashboard.environment.effects
        Toggle("Waking grogginess", isOn: $effects.waking)
            .accessibilityIdentifier("wake-estimate")
        Toggle("Logged caffeine", isOn: $effects.caffeine)
            .accessibilityIdentifier("caffeine-estimate")
        if let data = dashboard.snapshot, let forecast = data.forecast {
            if data.logUnavailable {
                Text("Couldn’t read Day log. Caffeine is missing from this forecast.")
            } else if effects.caffeine {
                let inputs = forecast.input.shortTerm
                let recent = inputs.doses.filter { $0.time > data.createdAt.addingTimeInterval(-ShortTermEstimates.horizon) }
                LabeledContent("Doses in the past day", value: "\(recent.count)")
                if inputs.skipped > 0 {
                    Text("Some recent amounts were missing or outside the model’s range.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
            if let live = forecast.nowPercent, let base = forecast.sleepOnlyNowPercent {
                LabeledContent("Predicted now", value: live.formatted(.percent.precision(.fractionLength(0))))
                LabeledContent("Sleep and rhythm alone", value: base.formatted(.percent.precision(.fractionLength(0))))
            }
        }
        DisclosureGroup("About these estimates") {
            Text("Waking can briefly lower energy after recorded sleep of at least 30 minutes. A study found about 1–3.3 points of extra sleepiness out of nine. We use one, mostly gone in an hour. You may feel none after a nap.")
            Text("An 80 mg coffee reduced sleepiness by 1.25–1.92 points in a driving study. We estimate 1.25 after an hour and cap the combined benefit at 1.92. Your benefit could be zero.")
            Text("We use dose timing and amounts up to 600 mg each from the previous 24 hours. The conversion to energy is uncertain. Neither estimate changes sleep debt.")
        }
    }
}

private struct WakeControl: View {
    @Environment(Dashboard.self) private var dashboard
    let bedtime: Date
    @State private var selected = Date.now
    @State private var picking = false
    @State private var saving = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Menu {
                Button("Just woke up", systemImage: "sunrise") { save(.now) }
                Button("Choose wake time", systemImage: "clock") {
                    selected = .now
                    picking = true
                }
            } label: {
                Text("I'm awake").font(.headline).foregroundStyle(Palette.onInk).fixedSize()
                    .padding(.horizontal, Spacing.m).frame(minHeight: 44)
                    .background(Palette.ink, in: .rect(cornerRadius: Spacing.patchCornerRadius))
            }
            .accessibilityIdentifier("wake-control")
            Button("Undo") { Task { await dashboard.undoBedtime() } }
                .fontWeight(.semibold).frame(minWidth: 44, minHeight: 44)
        }
        .disabled(saving)
        .sheet(isPresented: $picking) {
            NavigationStack {
                DatePicker("Wake time", selection: $selected, in: bedtime...max(bedtime, Date.now),
                           displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.wheel)
                    .navigationTitle("Wake time").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") { picking = false; save(selected) }
                                .disabled(selected <= bedtime || saving)
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Couldn’t log waking", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func save(_ time: Date) {
        saving = true
        Task {
            defer { saving = false }
            do { try await dashboard.finishBedtime(bedtime, at: time) }
            catch { problem = error.localizedDescription }
        }
    }
}
