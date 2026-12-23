import SleepScience
import SwiftUI

struct TodayView: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var scrubbed: AlertnessSample?

    var body: some View {
        let forecast = dashboard.snapshot?.forecast
        let sky = Sky(at: scrubbed?.time ?? dashboard.snapshot?.createdAt ?? .now)
        let loading = dashboard.snapshot == nil && dashboard.error == nil
        TabScreen(title: "Energy", ceiling: forecast == nil && !loading ? nil : sky.top) {
            if loading {
                // The sky is there from the first frame, so opening the app doesn't flash pale and then dark.
                Color.clear.frame(height: 452).background { HeroSky(sky: sky) }.accessibilityHidden(true)
            } else if let data = dashboard.snapshot, let forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                EnergyHero(forecast: forecast, events: forecast.displayedEvents(for: planned), planned: planned,
                           evaluatedAt: data.createdAt, sky: sky, scrubbed: $scrubbed)
            }
        } content: {
            // There from the first frame. Logging doesn't need the forecast, and a first Health read can take a while.
            JournalBar()
            if let data = dashboard.snapshot, let forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                if BedtimeCard.isDue(events: events, forecast: forecast, now: data.createdAt) || dashboard.openBedtime != nil {
                    BedtimeCard()
                }
                ScheduleCard(events: events, planned: planned != nil, now: data.createdAt)
                SleepPlanLink(data: data)
                if let day = data.days.first(where: { $0.day == forecast.day }) { LastNightRow(day: day) }
                RowLinks {
                    ForecastBasis(forecast: forecast, planned: planned)
                    MethodLink()
                }
            } else if !loading {
                EmptyHistory()
                if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
        .sensoryFeedback(.selection, trigger: scrubbed.map { Calendar.current.component(.hour, from: $0.time) }) { old, new in
            old != nil && new != nil
        }
    }
}

/// What comes next, over the day's predicted curve. Drag sideways to read any moment, and the sky follows.
private struct EnergyHero: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    let events: [EnergyEvent]
    let planned: SleepPlan.Night?
    let evaluatedAt: Date
    let sky: Sky
    @Binding var scrubbed: AlertnessSample?

    private func nearest(_ date: Date) -> AlertnessSample? {
        forecast.curve.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }
    private func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }
    private func level(_ sample: AlertnessSample) -> String {
        percent(RestedPeak.percent(sample.alertness, referencePeak: forecast.referencePeak))
    }

    private var focusX: Double? {
        guard let time = scrubbed?.time ?? (forecast.nowPercent != nil ? evaluatedAt : nil) else { return nil }
        let span = forecast.bedtime.timeIntervalSince(forecast.wake)
        guard span > 0 else { return nil }
        return min(1, max(0, time.timeIntervalSince(forecast.wake) / span))
    }

    var body: some View {
        VStack(spacing: 0) {
            headline.padding(.horizontal, Spacing.card).padding(.top, Spacing.m)
            EnergyCurve(forecast: forecast, sky: sky, events: events,
                        cursor: scrubbed ?? (forecast.nowPercent == nil ? nil : nearest(evaluatedAt)),
                        isScrubbing: scrubbed != nil) { sample in
                // Picking the sun up and letting go are animated. In between it stays under the finger.
                if scrubbed == nil || sample == nil { withAnimation(.smooth(duration: 0.3)) { scrubbed = sample } }
                else { scrubbed = sample }
            }
            .frame(height: 232)
            VStack(spacing: Spacing.m) {
                CurveTimes(forecast: forecast)
                figures
            }
            .padding(.horizontal, Spacing.card).padding(.bottom, Spacing.l)
            .background {
                sky.hill
                    .clipShape(.rect(bottomLeadingRadius: Spacing.heroCornerRadius, bottomTrailingRadius: Spacing.heroCornerRadius, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .background { HeroSky(sky: sky, focusX: focusX) }
    }

    private var headline: some View {
        HStack(alignment: .top) {
            let (kicker, title, detail) = words
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if scrubbed != nil || forecast.nowPercent != nil {
                        PulseDot(color: sky.glow, size: 5)
                    }
                    Text(kicker)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.84))
                }
                Text(title)
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(size.isAccessibilitySize ? 2 : 1)
                    .contentTransition(.numericText())
                Text(detail)
                    .font(.body.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
            }
            .contentTransition(.opacity)
            Spacer(minLength: 0)
            // With no point on the curve to stand on, the moon is simply in the sky.
            if !size.isAccessibilitySize, forecast.nowPercent == nil, scrubbed == nil, sky.isNight {
                Moon(date: evaluatedAt, size: 48).padding(.top, 8).padding(.trailing, 10).transition(.opacity)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// One answer at a time: the moment under the finger, or what comes next.
    private var words: (String, String, String) {
        if let scrubbed {
            return ("Predicted", Formatting.time(scrubbed.time), scrubbed.isAsleep ? "In bed" : level(scrubbed) + " of your rested peak")
        }
        // Before waking, the day ahead is what matters, and its peak is still half a day off.
        if evaluatedAt < forecast.wake {
            return ("Tonight", "Day starts", "Around " + Formatting.moment(forecast.wake) + " · in " + Formatting.duration(forecast.wake.timeIntervalSince(evaluatedAt)))
        }
        let next = events.first { $0.time > evaluatedAt && $0.time <= (planned?.bed ?? forecast.bedtime) }
        let time = next?.time ?? planned?.bed ?? forecast.bedtime
        let title = next?.kind.title ?? (planned == nil ? "Usual bedtime" : "Planned bedtime")
        let wait = time.timeIntervalSince(evaluatedAt)
        let countdown = wait > 0 && wait < 20 * 3600 ? " · in " + Formatting.duration(wait) : ""
        return (next == nil ? "Tonight" : "Up next", title, "Around " + Formatting.moment(time) + countdown)
    }

    private var figures: some View {
        let peakSample = forecast.curve.filter { !$0.isAsleep }.max(by: { $0.alertness < $1.alertness })
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
        return VStack(alignment: .leading, spacing: Spacing.s) {
            Rectangle().fill(.white.opacity(0.10)).frame(height: 0.75)
            layout {
                if let live = forecast.nowPercent {
                    figure("Now", percent(live), detail: nil)
                } else if let peakSample {
                    figure("Peak time", Formatting.time(peakSample.time), detail: nil)
                }
                if !size.isAccessibilitySize {
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 0.75, height: 36)
                }
                figure("Predicted peak", percent(forecast.todayPercent),
                       detail: forecast.nowPercent != nil ? peakSample.map { "around " + Formatting.time($0.time) } : nil)
            }
            Text("Compared with your rested peak")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 2)
    }

    private func figure(_ title: String, _ value: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(Typography.statNumeral)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: value)
                if let detail, !size.isAccessibilitySize {
                    Text(detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Offered from wind-down until waking. Optional: nights are found without it.
private struct BedtimeCard: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var size

    static func isDue(events: [EnergyEvent], forecast: DayForecast, now: Date) -> Bool {
        now < forecast.wake || events.contains { $0.kind == .windDown && $0.time <= now }
    }

    var body: some View {
        Card(padding: Spacing.l, tint: Palette.sleep) {
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
            layout {
                if let bedtime = dashboard.openBedtime {
                    HStack(spacing: Spacing.m) {
                        if !size.isAccessibilitySize {
                            IconBadge(systemName: "bed.double.fill", tint: Palette.sleep, size: 38, symbolSize: 16)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bedtime noted at " + Formatting.time(bedtime)).font(.headline)
                            Text("Sleep well. No need to tap when you wake up.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                    Button("Undo") { Task { await dashboard.undoBedtime() } }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HStack(spacing: Spacing.s) {
                            if !size.isAccessibilitySize {
                                IconBadge(systemName: "moon.stars.fill", tint: Palette.sleep, size: 30, symbolSize: 13)
                            }
                            Text("Putting your phone down?")
                                .font(.headline)
                        }
                        let rowLayout = size.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
                            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
                        rowLayout {
                            Text("Optional. It marks that you were up until now.")
                                .font(.subheadline)
                                .foregroundStyle(Palette.secondaryText)
                            if !size.isAccessibilitySize { Spacer(minLength: 0) }
                            Button { Task { await dashboard.logBedtime() } } label: {
                                Text("Good night")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Palette.onInk)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                                    .background(Palette.ink, in: .capsule)
                                    .fixedSize()
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("good-night")
                        }
                    }
                }
            }
        }
        .animation(.smooth, value: dashboard.openBedtime)
        .sensoryFeedback(.success, trigger: dashboard.openBedtime) { _, new in new != nil }
    }
}

/// The day as a timetable. Past stops step back, and the next one carries a countdown.
private struct ScheduleCard: View {
    let events: [EnergyEvent]
    let planned: Bool
    let now: Date

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    CardTitle("Today’s schedule")
                    Spacer()
                    Text("Estimated").font(.caption.weight(.medium)).foregroundStyle(Palette.secondaryText)
                }
                .padding(.bottom, Spacing.l)
                let next = events.first { $0.time > now }
                ForEach(events, id: \.self) { event in
                    NavigationLink { EventDetailView(event: event, planned: planned) } label: {
                        ScheduleRow(event: event, planned: planned, now: now, isNext: event == next, isFirst: event == events.first, isLast: event == events.last)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Explains this estimate")
                    .accessibilityIdentifier("event-" + event.kind.rawValue)
                }
            }
        }
    }
}

private struct ScheduleRow: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let event: EnergyEvent
    let planned: Bool
    let now: Date
    let isNext: Bool
    let isFirst: Bool
    let isLast: Bool
    private var isPast: Bool { event.time <= now }

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.m))
        layout {
            Text(Formatting.time(event.time))
                .font(Typography.rowNumeral)
                .fixedSize()
                .frame(minWidth: size.isAccessibilitySize ? nil : 52, alignment: .leading)
                .foregroundStyle(isPast ? Palette.secondaryText : .primary)
                .padding(.top, 2)
            if !size.isAccessibilitySize { stop }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: Spacing.s) {
                    Text(event.kind.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isPast ? Palette.secondaryText : .primary)
                    Spacer(minLength: 0)
                    if isNext {
                        Text("in " + Formatting.duration(event.time.timeIntervalSince(now)))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Palette.accent)
                            .fixedSize()
                    } else if isPast {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.secondaryText)
                            .accessibilityLabel("Past")
                    }
                    if !size.isAccessibilitySize { Chevron() }
                }
                Text(event.kind == .windDown && planned ? "90 minutes before your planned bedtime" : event.kind.detail)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
            }
            .padding(.bottom, isLast ? 0 : Spacing.l)
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// A glowing dot is next, a symbol ring is later, and the rail ties them into one day.
    private var stop: some View {
        let tint = event.kind == .windDown ? Palette.sleep : (event.kind == .lowEnergy || event.kind == .afternoonDip ? Palette.energyLow : Palette.energyHigh)
        return ZStack(alignment: .top) {
            if !isLast {
                Capsule()
                    .fill(LinearGradient(
                        colors: [isPast ? Palette.secondaryText.opacity(0.20) : tint.opacity(0.35), Palette.secondaryText.opacity(0.18)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: 2)
                    .padding(.top, 26)
                    .padding(.bottom, 2)
            }
            ZStack {
                Circle()
                    .fill(isNext ? tint.opacity(scheme == .dark ? 0.22 : 0.14) : Palette.inset)
                    .frame(width: 24, height: 24)
                if isNext {
                    PulseDot(color: tint, size: 7)
                } else {
                    Image(systemName: event.kind.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPast ? Palette.secondaryText.opacity(0.75) : tint)
                }
            }
        }
        .frame(width: 24)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// One quiet line about the night behind this forecast. It opens the night, where it can be changed.
private struct LastNightRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let day: SleepDay

    var body: some View {
        let night = NightSummary(day: day)
        DayLink(day: day) {
            Card(padding: Spacing.l) {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
                layout {
                    if !size.isAccessibilitySize {
                        IconBadge(systemName: "moon.zzz.fill", tint: Palette.sleep, size: 36, symbolSize: 16)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last night").font(.headline)
                        if let bed = night.firstBed, let wake = night.lastWake {
                            Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                        } else {
                            Text(day.hasNightData ? day.nightStatus : "Not recorded yet. A night at your usual times is assumed.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                    if let duration = night.duration, duration > 0 {
                        Text(Formatting.duration(duration)).font(Typography.rowNumeral)
                    }
                    if !size.isAccessibilitySize { Chevron() }
                }
                .multilineTextAlignment(.leading).foregroundStyle(Color.primary)
            }
        }
        .buttonStyle(PressableStyle())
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
                } footer: {
                    Text(forecast.schedule.isDefault
                         ? "These are default times. Personal timing starts after five nights with a main sleep interval."
                         : "Times use the median of your latest \(forecast.schedule.daysUsed) nights with a main sleep interval.")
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
                } header: {
                    Text("Forecast day and \(nights.count - 1) prior days")
                } footer: {
                    Text("The model uses earlier days to estimate sleep pressure. It counts 86% of an estimated night as sleep, and fills in a missing one. Debt fills one only between recorded nights, once seven of the last 14 are known.")
                }
                MethodLink()
            }
            .navigationTitle("Forecast inputs").navigationBarTitleDisplayMode(.inline)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Forecast inputs")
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
    var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .intermediate: "sun.max.fill"
        case .evening: "sunset.fill"
        case .extremeEvening: "moon.stars.fill"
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
    var symbol: String {
        switch self {
        case .windDown: "moon.stars.fill"
        case .lowEnergy, .afternoonDip: "sun.horizon"
        default: "sun.max.fill"
        }
    }
    var detail: String {
        switch self {
        case .dailyPeak: "Likely your brightest stretch"
        case .lowEnergy: "You may start feeling sleepy"
        case .morningPeak, .eveningPeak: "A likely rise in alertness"
        case .afternoonDip: "A likely lull in alertness"
        case .windDown: "90 minutes before your usual bedtime"
        }
    }
}

#Preview { NavigationStack { TodayView() }.environment(Dashboard(environment: .preview())) }
