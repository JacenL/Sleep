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
                Color.clear.frame(height: 440).background { HeroSky(sky: sky) }.accessibilityHidden(true)
            } else if let data = dashboard.snapshot, let forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                EnergyHero(forecast: forecast, events: forecast.displayedEvents(for: planned), planned: planned,
                           evaluatedAt: data.createdAt, sky: sky, scrubbed: $scrubbed)
            }
        } content: {
            if let data = dashboard.snapshot, let forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                if BedtimeCard.isDue(events: events, forecast: forecast, now: data.createdAt) || dashboard.openBedtime != nil { BedtimeCard() }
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
        .sensoryFeedback(.selection, trigger: scrubbed.map { Calendar.current.component(.hour, from: $0.time) }) { old, new in old != nil && new != nil }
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
    private func level(_ sample: AlertnessSample) -> String { percent(RestedPeak.percent(sample.alertness, referencePeak: forecast.referencePeak)) }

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
            .frame(height: 236)
            VStack(spacing: Spacing.l) {
                CurveTimes(forecast: forecast)
                figures
            }
            .padding(.horizontal, Spacing.card).padding(.bottom, Spacing.xl)
            .background {
                sky.hill.clipShape(.rect(bottomLeadingRadius: Spacing.heroCornerRadius, bottomTrailingRadius: Spacing.heroCornerRadius, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .background { HeroSky(sky: sky) }
    }

    private var headline: some View {
        HStack(alignment: .top) {
            let (kicker, title, detail) = words
            VStack(alignment: .leading, spacing: 3) {
                Text(kicker).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                Text(title).font(.largeTitle.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(size.isAccessibilitySize ? 2 : 1)
                Text(detail).font(.body.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.9))
            }
            .contentTransition(.opacity)
            Spacer(minLength: 0)
            // With no point on the curve to stand on, the moon is simply in the sky.
            if !size.isAccessibilitySize, forecast.nowPercent == nil, scrubbed == nil, sky.isNight {
                Moon(date: evaluatedAt, size: 50).padding(.top, 10).padding(.trailing, 14).transition(.opacity)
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
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.l))
        return layout {
            if let live = forecast.nowPercent {
                figure("Now", percent(live))
            } else if let peak = forecast.curve.filter({ !$0.isAsleep }).max(by: { $0.alertness < $1.alertness }) {
                figure("Peak time", Formatting.time(peak.time))
            }
            figure("Predicted peak", percent(forecast.todayPercent))
            if size.isAccessibilitySize { Text("Compared with your rested peak").font(.footnote).foregroundStyle(.white.opacity(0.75)) } else {
                Text("compared with your rested peak").font(.caption).foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 104, alignment: .leading).padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(Typography.statNumeral).contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: value)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Offered from wind-down until waking. Optional: nights are found without it.
private struct BedtimeCard: View {
    @Environment(Dashboard.self) private var dashboard

    static func isDue(events: [EnergyEvent], forecast: DayForecast, now: Date) -> Bool {
        now < forecast.wake || events.contains { $0.kind == .windDown && $0.time <= now }
    }

    var body: some View {
        Card(padding: Spacing.l) {
            HStack(spacing: Spacing.m) {
                if let bedtime = dashboard.openBedtime {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bedtime noted at " + Formatting.time(bedtime)).font(.headline)
                        Text("Sleep well. No need to tap when you wake up.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Button("Undo") { Task { await dashboard.undoBedtime() } }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Putting your phone down?").font(.headline)
                        Text("Optional. It marks that you were up until now.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Button { Task { await dashboard.logBedtime() } } label: {
                        Text("Good night").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.onInk)
                            .padding(.horizontal, Spacing.l).frame(minHeight: 44).background(Palette.ink, in: .capsule).fixedSize()
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("good-night")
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
                CardTitle("Today’s schedule").padding(.bottom, Spacing.l)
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
    let event: EnergyEvent
    let planned: Bool
    let now: Date
    let isNext: Bool
    let isFirst: Bool
    let isLast: Bool
    private var isPast: Bool { event.time <= now }

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.m))
        layout {
            Text(Formatting.time(event.time)).font(Typography.rowNumeral).fixedSize()
                .frame(minWidth: size.isAccessibilitySize ? nil : 46, alignment: .leading)
                .foregroundStyle(isPast ? Palette.secondaryText : .primary)
            if !size.isAccessibilitySize { stop }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(event.kind.title).font(.body.weight(.semibold)).foregroundStyle(isPast ? Palette.secondaryText : .primary)
                    Spacer(minLength: 0)
                    if isNext {
                        Text("in " + Formatting.duration(event.time.timeIntervalSince(now)))
                            .font(.subheadline.weight(.medium).monospacedDigit()).foregroundStyle(Palette.accent).fixedSize()
                    } else if isPast {
                        Image(systemName: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Palette.secondaryText).accessibilityLabel("Past")
                    }
                }
                Text(event.kind == .windDown && planned ? "90 minutes before your planned bedtime" : event.kind.detail)
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
            .padding(.bottom, isLast ? 0 : Spacing.xl)
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// A filled dot is next, a ring is later, and the rail ties them into one day.
    private var stop: some View {
        let tint = event.kind == .windDown ? Palette.sleep : Palette.energyHigh
        return ZStack(alignment: .top) {
            if !isLast { Rectangle().fill(Palette.secondaryText.opacity(0.22)).frame(width: 1.5).padding(.top, 18) }
            Circle().fill(isNext ? tint : .clear)
                .overlay(Circle().strokeBorder(isPast ? Palette.secondaryText.opacity(0.5) : tint, lineWidth: 2))
                .frame(width: 11, height: 11).padding(.top, 5)
        }
        .frame(width: 14).frame(maxHeight: .infinity, alignment: .top)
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
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.m))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last night").font(.headline)
                        if let bed = night.firstBed, let wake = night.lastWake {
                            Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                        } else {
                            Text(day.hasNightData ? day.nightStatus : "Not recorded yet. Your usual night is assumed.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                    if let duration = night.duration, duration > 0 { Text(Formatting.duration(duration)).font(Typography.rowNumeral) }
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
                                    Text("Assumed target duration · missing night")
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
                        Text("The model uses earlier days to estimate sleep pressure. Only the forecast fills missing nights. Debt skips them.")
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
