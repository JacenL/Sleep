import SwiftUI
import SleepScience

struct TodayView: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        ScreenScaffold(title: "Energy") {
            if let data = dashboard.snapshot, let forecast = data.forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                EnergyChart(forecast: forecast, events: events, planned: planned, evaluatedAt: data.createdAt)
                Card {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Today’s schedule").font(.headline)
                        ForEach(events, id: \.self) { event in
                            NavigationLink { EventDetailView(event: event, planned: planned != nil) } label: {
                                EventRow(event: event, planned: planned != nil)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Explains this estimate")
                            .accessibilityIdentifier("event-" + event.kind.rawValue)
                        }
                    }
                }
                SleepPlanLink(data: data)
                if let day = data.days.first(where: { $0.day == forecast.day }) { NightCard(day: day) }
                MethodLink()
            } else {
                EmptyHistory()
                if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            }
        }
        .toolbar { DataLink(title: "Settings", symbol: "gearshape") }
    }
}

private struct EventRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let event: EnergyEvent
    let planned: Bool

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            Image(systemName: event.kind.symbol).frame(width: 24).accessibilityHidden(true)
                .foregroundStyle(event.kind == .windDown ? Palette.sleep : Palette.energyHigh)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.kind.title).font(.headline)
                Text(event.kind == .windDown && planned ? "90 minutes before your planned bedtime." : event.kind.detail)
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
            if !size.isAccessibilitySize { Spacer() }
            Text(Formatting.moment(event.time)).font(.subheadline.monospacedDigit()).fixedSize()
            if !size.isAccessibilitySize {
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct EnergyChart: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    let events: [EnergyEvent]
    let planned: SleepPlan.Night?
    let evaluatedAt: Date
    @State private var selected: Date?
    private var sample: AlertnessSample? {
        guard let selected else { return nil }
        return forecast.curve.min { abs($0.time.timeIntervalSince(selected)) < abs($1.time.timeIntervalSince(selected)) }
    }
    private func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                if let event = events.first(where: { $0.time > .now && $0.time <= (planned?.bed ?? forecast.bedtime) }) {
                    Text("Next · \(event.kind.title)").font(.title2.bold())
                    Text("Around \(Formatting.moment(event.time))").foregroundStyle(Palette.secondaryText)
                } else {
                    let bed = planned?.bed ?? forecast.bedtime
                    Text(planned == nil ? "Usual bedtime" : "Planned bedtime").font(.title2.bold())
                    Text(Formatting.moment(bed)).foregroundStyle(Palette.secondaryText)
                }
                HStack {
                    Text("Rested peak")
                    Spacer()
                    if forecast.nowPercent != nil && selected == nil { Text("│ Now") }
                }.font(.caption).foregroundStyle(Palette.secondaryText)
                AlertnessChart(forecast: forecast,
                               cursor: sample?.time ?? (forecast.nowPercent == nil ? nil : evaluatedAt), sample: sample)
                .chartXSelection(value: $selected)
                .frame(height: 175)
                let figures = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top))
                figures {
                    VStack(alignment: .leading) {
                        if let sample {
                            Text(Formatting.time(sample.time))
                            Text(sample.isAsleep ? "In bed" : percent(RestedPeak.percent(sample.alertness, referencePeak: forecast.referencePeak))).font(.title.bold())
                        } else {
                            Text("Now")
                            Text(forecast.nowPercent.map(percent) ?? "—").font(.title.bold())
                        }
                    }
                    Spacer()
                    VStack(alignment: size.isAccessibilitySize ? .leading : .trailing) {
                        Text("Predicted peak")
                        Text(percent(forecast.todayPercent)).font(.title.bold())
                    }
                }.font(.subheadline).monospacedDigit()
                Text("Estimated alertness relative to your rested peak. Drag across the curve to explore.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
                if let planned, planned.bed != forecast.bedtime {
                    Text("The curve follows your usual bedtime of \(Formatting.moment(forecast.bedtime)). Wind-down follows your plan.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                ForecastBasis(forecast: forecast)
            }
        }
    }
}

/// Explain the inputs of this specific forecast, including a waking day that crosses midnight.
private struct ForecastBasis: View {
    let forecast: DayForecast

    var body: some View {
        let nights = forecast.inputDays
        let gaps = forecast.filledNightCount
        let automaticZeros = nights.filter(\.noSleepDetected).count
        VStack(alignment: .leading, spacing: 6) {
            if forecast.schedule.isDefault {
                Text("Limited data · using the default schedule")
            } else if gaps > 0 {
                Text("Limited data · filled \(gaps) of \(nights.count) nights")
            }
            if automaticZeros > 0 {
                Text("Includes automatic zero-sleep estimates")
            } else if nights.contains(where: \.containsEstimatedSleep) {
                Text("Includes estimated time in bed")
            }
            NavigationLink {
                List {
                    Section {
                        LabeledContent("Nightly target", value: Formatting.duration(forecast.sleepNeedHours * 3600))
                        LabeledContent("Usual wake", value: forecast.schedule.wake.description)
                        LabeledContent("Usual bedtime", value: forecast.schedule.onset.description)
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
                .scrollContentBackground(.hidden)
                .background(Palette.background)
                .navigationTitle("Forecast inputs").navigationBarTitleDisplayMode(.inline)
            } label: {
                Label("Forecast inputs", systemImage: "list.bullet.rectangle")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
        }.font(.footnote)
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
        case .dailyPeak: "Highest predicted alertness today."
        case .lowEnergy: "You may start feeling sleepy."
        case .morningPeak, .eveningPeak: "A likely rise in alertness."
        case .afternoonDip: "A likely lull in alertness."
        case .windDown: "A reminder ahead of your usual bedtime."
        }
    }
}

#Preview { NavigationStack { TodayView() }.environment(Dashboard(environment: .preview())) }
