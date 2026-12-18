import SwiftUI
import SleepScience

struct TodayView: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        ScreenScaffold(title: "Energy", wash: Palette.dawn) {
            if let data = dashboard.snapshot, let forecast = data.forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                EnergyHero(forecast: forecast, events: events, planned: planned, evaluatedAt: data.createdAt)
                ForecastBasis(forecast: forecast, planned: planned)
                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        CardTitle("Today’s schedule").padding(.bottom, Spacing.s)
                        let next = events.first { $0.time > data.createdAt }
                        ForEach(events, id: \.self) { event in
                            NavigationLink { EventDetailView(event: event, planned: planned != nil) } label: {
                                EventRow(event: event, planned: planned != nil, now: data.createdAt, isNext: event == next,
                                         isLast: event == events.last)
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityHint("Explains this estimate")
                            .accessibilityIdentifier("event-" + event.kind.rawValue)
                        }
                    }
                }
                SleepPlanLink(data: data)
                if let day = data.days.first(where: { $0.day == forecast.day }) { NightCard(day: day, need: data.ledger.sleepNeedHours) }
                RowLinks { MethodLink() }
            } else {
                EmptyHistory()
                if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            }
        }
        .navigationSubtitle(SkyMoment.greeting(.now) + " · " + Formatting.day(.now))
        .toolbar { DataLink(title: "Settings", symbol: "gearshape") }
    }
}

/// One stop on the day's path. Past stops step back, and the next one carries a countdown.
private struct EventRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let event: EnergyEvent
    let planned: Bool
    let now: Date
    let isNext: Bool
    let isLast: Bool
    private var isPast: Bool { event.time <= now }

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            VStack(spacing: 4) {
                IconBadge(symbol: isPast ? "checkmark" : event.kind.symbol,
                          tint: isPast ? Palette.secondaryText : event.kind == .windDown ? Palette.sleep : Palette.energyHigh)
                if !isLast && !size.isAccessibilitySize {
                    Capsule().fill(Palette.secondaryText.opacity(0.2)).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(event.kind.title).font(.headline).foregroundStyle(isPast ? Palette.secondaryText : .primary)
                Text(event.kind == .windDown && planned ? "90 minutes before your planned bedtime" : event.kind.detail)
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                if isNext {
                    Text("in " + Formatting.duration(event.time.timeIntervalSince(now)))
                        .font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Palette.accent.opacity(0.1), in: .capsule).padding(.top, 3)
                }
            }
            .padding(.top, 2).padding(.bottom, isLast ? 0 : 18)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            Text(Formatting.moment(event.time)).font(.subheadline.weight(.semibold).monospacedDigit()).fixedSize()
                .foregroundStyle(isPast ? Palette.secondaryText : .primary).padding(.top, 3)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// What comes next, over the day's predicted curve. Drag to explore it.
private struct EnergyHero: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    let events: [EnergyEvent]
    let planned: SleepPlan.Night?
    let evaluatedAt: Date
    @State private var selected: Date?

    private func nearest(_ date: Date) -> AlertnessSample? {
        forecast.curve.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }
    private func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        let sample = selected.flatMap(nearest)
        let moment = SkyMoment(sample?.time ?? evaluatedAt)
        VStack(spacing: 0) {
            headline.padding(.horizontal, Spacing.card).padding(.top, Spacing.card)
            AlertnessChart(forecast: forecast, moment: moment, events: events,
                           cursor: sample ?? (forecast.nowPercent == nil ? nil : nearest(evaluatedAt)))
                .chartXSelection(value: $selected)
                .frame(height: 177)
            VStack(spacing: 12) {
                CurveTimes(forecast: forecast)
                figures(sample)
                Text("Compared with your rested peak. Drag to explore.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Spacing.card).padding(.top, -12)
            .background(moment.hill)
        }
        .foregroundStyle(.white)
        .background(SkyBackground(moment: moment))
        .clipShape(.rect(cornerRadius: Spacing.cardCornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.4), value: moment)
        .sensoryFeedback(.selection, trigger: sample.map { Calendar.current.component(.hour, from: $0.time) }) { old, new in old != nil && new != nil }
    }

    private var headline: some View {
        let next = events.first { $0.time > evaluatedAt && $0.time <= (planned?.bed ?? forecast.bedtime) }
        let time = next?.time ?? planned?.bed ?? forecast.bedtime
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(next == nil ? "Tonight" : "Up next")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                Text(next?.kind.title ?? (planned == nil ? "Usual bedtime" : "Planned bedtime"))
                    .font(.title.bold())
                Text("Around " + Formatting.moment(time)).font(.headline.weight(.medium)).foregroundStyle(.white.opacity(0.92))
            }
            Spacer(minLength: 0)
            if !size.isAccessibilitySize && forecast.nowPercent == nil && selected == nil {
                SkyMarker(moment: SkyMoment(evaluatedAt)).scaleEffect(1.65)
                    .padding(.trailing, 12).accessibilityHidden(true)
            }
        }.accessibilityElement(children: .combine)
    }

    private func figures(_ sample: AlertnessSample?) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            if let sample {
                figure(Formatting.time(sample.time), sample.isAsleep ? "In bed" : percent(RestedPeak.percent(sample.alertness, referencePeak: forecast.referencePeak)))
            } else if let live = forecast.nowPercent {
                figure("Now", percent(live))
            } else if evaluatedAt < forecast.wake {
                figure("Starts at", Formatting.time(forecast.wake))
            } else if let peak = forecast.curve.filter({ !$0.isAsleep }).max(by: { $0.alertness < $1.alertness }) {
                figure("Peak time", Formatting.time(peak.time))
            }
            if !size.isAccessibilitySize {
                Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 50)
            }
            figure("Predicted peak", percent(forecast.todayPercent))
        }
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            Text(value).font(.title.bold().monospacedDigit()).minimumScaleFactor(0.8).contentTransition(.numericText()).animation(.snappy(duration: 0.2), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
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
                HStack(spacing: Spacing.m) {
                    Image(systemName: "list.bullet.rectangle").foregroundStyle(Palette.accent).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Forecast inputs").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent)
                        ForEach(notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(Palette.secondaryText) }
                    }
                    Spacer(minLength: 0)
                    Chevron()
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Spacing.s).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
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
