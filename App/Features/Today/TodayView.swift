import SwiftUI
import Charts
import SleepScience

struct TodayView: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ScreenScaffold(title: "Energy") {
            if let data = dashboard.snapshot, let forecast = data.forecast {
                let planned = data.plan.night(after: forecast, preferences: data.preferences)
                let events = forecast.displayedEvents(for: planned)
                EnergyChart(forecast: forecast, events: events, planned: planned)
                Card {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Today’s schedule").font(.headline)
                        ForEach(events, id: \.self) { event in
                            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                            layout {
                                Image(systemName: event.kind.symbol).frame(width: 24)
                                    .foregroundStyle(event.kind == .windDown ? Palette.sleep : Palette.energyHigh)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(event.kind.title).font(.headline)
                                    Text(event.kind == .windDown && planned != nil ? "90 minutes before your planned bedtime." : event.kind.detail).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Formatting.moment(event.time)).font(.subheadline.monospacedDigit()).fixedSize()
                            }
                            .accessibilityElement(children: .combine)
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

private struct EnergyChart: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    let events: [EnergyEvent]
    let planned: SleepPlan.Night?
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
                    Text("Around \(Formatting.moment(event.time))").foregroundStyle(.secondary)
                } else {
                    let bed = planned?.bed ?? forecast.bedtime
                    Text(planned == nil ? "Usual bedtime" : "Planned bedtime").font(.title2.bold())
                    Text(Formatting.moment(bed)).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Rested peak")
                    Spacer()
                    if forecast.nowPercent != nil && selected == nil { Text("│ Now") }
                }.font(.caption).foregroundStyle(.secondary)
                Chart {
                    ForEach(forecast.curve, id: \.time) { point in
                        AreaMark(x: .value("Time", point.time), y: .value("Predicted alertness", point.alertness))
                            .foregroundStyle(LinearGradient(colors: [Palette.energyHigh.opacity(0.32), Palette.energyLow.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Time", point.time), y: .value("Predicted alertness", point.alertness))
                            .lineStyle(StrokeStyle(lineWidth: 3, dash: [6, 3]))
                            .foregroundStyle(LinearGradient(gradient: Palette.energyGradient, startPoint: .bottom, endPoint: .top))
                    }
                    RuleMark(y: .value("Rested peak", forecast.referencePeak))
                        .foregroundStyle(.secondary.opacity(0.35))
                    if let cursor = sample?.time ?? (forecast.nowPercent == nil ? nil : Date.now) {
                        RuleMark(x: .value("Time", cursor)).foregroundStyle(.secondary)
                    }
                    if let sample {
                        PointMark(x: .value("Time", sample.time), y: .value("Prediction", sample.alertness))
                            .foregroundStyle(Palette.energyHigh)
                    }
                }
                .chartYScale(domain: ThreeProcessParameters.published.scaleMinimum...max(forecast.referencePeak, forecast.curve.map(\.alertness).max() ?? forecast.referencePeak))
                .chartYAxis(.hidden)
                .chartXAxis { if !size.isAccessibilitySize { AxisMarks(values: .automatic(desiredCount: 4)) } }
                .chartXSelection(value: $selected)
                .frame(height: 175)
                .accessibilityLabel("Predicted alertness from wake to bedtime")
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
                    .font(.footnote).foregroundStyle(.secondary)
                if let planned, planned.bed != forecast.bedtime {
                    Text("The curve follows your usual bedtime of \(Formatting.moment(forecast.bedtime)). Wind-down follows your plan.")
                        .font(.footnote).foregroundStyle(.secondary)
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
        let gaps = nights.filter { !$0.hasNightData }.count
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
            }
        }.font(.footnote)
    }
}

private extension EnergyEvent.Kind {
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
