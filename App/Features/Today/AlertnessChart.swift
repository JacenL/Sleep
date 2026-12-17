import Accessibility
import Charts
import SleepScience
import SwiftUI

/// The predicted curve for one waking day, drawn as a hill under the sky. Energy adds scrubbing and the sun.
/// Day detail shows it plain. The dotted line marks a prediction (DESIGN.md, "Measured vs predicted").
struct AlertnessChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false
    let forecast: DayForecast
    let moment: SkyMoment
    var events: [EnergyEvent] = []
    var cursor: AlertnessSample?

    /// From the published sleepiness level (or the day's lowest point) up to the rested peak, so the shape is
    /// readable. Both ends are labelled because the axis doesn't start at zero.
    private var range: ClosedRange<Double> {
        let values = forecast.curve.map(\.alertness)
        let low = min(ThreeProcessParameters.published.sleepinessThreshold, values.min() ?? .infinity)
        return low...max(forecast.referencePeak, values.max() ?? forecast.referencePeak)
    }

    var body: some View {
        Chart {
            ForEach(forecast.curve, id: \.time) { point in
                AreaMark(x: .value("Time", point.time), yStart: .value("Base", range.lowerBound), yEnd: .value("Predicted alertness", point.alertness))
                    .foregroundStyle(LinearGradient(colors: [moment.hill.opacity(0.55), moment.hill], startPoint: .top, endPoint: .bottom))
            }
            RuleMark(y: .value("Rested peak", forecast.referencePeak))
                .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(.white.opacity(0.22))
                .annotation(position: .top, alignment: .leading, spacing: 5) { guide("Rested peak") }
            RuleMark(y: .value("Lower energy", ThreeProcessParameters.published.sleepinessThreshold))
                .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(.white.opacity(0.14))
                .annotation(position: .top, alignment: .leading, spacing: 3) { guide("Lower energy") }
            ForEach(forecast.curve, id: \.time) { point in
                LineMark(x: .value("Time", point.time), y: .value("Predicted alertness", point.alertness))
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [0.1, 7]))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0xA9B8E8), Color(hex: 0xFFD9A0)], startPoint: .bottom, endPoint: .top))
            }
            ForEach(marked, id: \.time) { event in
                PointMark(x: .value("Time", event.time), y: .value("Predicted alertness", event.alertness ?? 0))
                    .symbol { Circle().strokeBorder(.white, lineWidth: 2).background(Circle().fill(moment.hill)).frame(width: 11, height: 11) }
            }
            if let cursor {
                RuleMark(x: .value("Time", cursor.time), yStart: .value("Base", range.lowerBound), yEnd: .value("Prediction", cursor.alertness))
                    .lineStyle(StrokeStyle(lineWidth: 1.5)).foregroundStyle(.white.opacity(0.35))
                PointMark(x: .value("Time", cursor.time), y: .value("Prediction", cursor.alertness))
                    .symbol { SkyMarker(moment: moment) }
            }
        }
        .chartYScale(domain: range, range: .plotDimension(startPadding: 0, endPadding: 34))
        .chartXScale(domain: forecast.wake...forecast.bedtime)
        .chartYAxis(.hidden)
        .chartXAxis(.hidden)
        .padding(.horizontal, -1)
        .scaleEffect(y: risen || reduceMotion ? 1 : 0.75, anchor: .bottom)
        .opacity(risen || reduceMotion ? 1 : 0)
        .onAppear { withAnimation(.smooth(duration: 0.5)) { risen = true } }
        .accessibilityLabel("Predicted alertness from wake to bedtime")
        .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: forecast))
    }

    private func guide(_ text: String) -> some View {
        Text(text).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.8)).padding(.leading, Spacing.card)
            .accessibilityHidden(true)
    }

    private var marked: [EnergyEvent] { events.filter { $0.alertness != nil } }
}

/// Clock times under the hill. The plot spans exactly the predicted waking day.
struct CurveTimes: View {
    let forecast: DayForecast
    var body: some View {
        HStack {
            Label(Formatting.time(forecast.wake), systemImage: "sunrise.fill").accessibilityLabel("Wake \(Formatting.time(forecast.wake))")
            Spacer()
            Label(Formatting.time(forecast.bedtime), systemImage: "bed.double.fill").accessibilityLabel("Usual bedtime \(Formatting.time(forecast.bedtime))")
        }
        .font(.caption.weight(.medium).monospacedDigit()).labelStyle(.titleAndIcon).foregroundStyle(.white.opacity(0.8))
    }
}

/// Reads the curve in the same percentage as the figures. The raw model scale has no meaning to a listener.
struct AlertnessAudioGraph: AXChartDescriptorRepresentable {
    let forecast: DayForecast

    func makeChartDescriptor() -> AXChartDescriptor {
        let wake = forecast.wake
        let minutes = max(1, forecast.bedtime.timeIntervalSince(wake) / 60)
        let points = forecast.curve.map { sample in
            AXDataPoint(x: sample.time.timeIntervalSince(wake) / 60, y: sample.isAsleep ? nil : percent(sample),
                        label: sample.isAsleep ? "In bed" : nil)
        }
        let highest = forecast.curve.filter { !$0.isAsleep }.map(percent).max() ?? 100
        let x = AXNumericDataAxisDescriptor(title: "Time", range: 0...minutes, gridlinePositions: []) {
            Formatting.time(wake.addingTimeInterval($0 * 60))
        }
        let y = AXNumericDataAxisDescriptor(title: "Percent of rested peak",
                                            range: 0...max(100, highest), gridlinePositions: [100]) {
            "\(Int($0.rounded())) percent"
        }
        return AXChartDescriptor(title: "Predicted alertness", summary: summary, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [
                                     AXDataSeriesDescriptor(name: "Predicted alertness", isContinuous: true, dataPoints: points),
                                 ])
    }

    private var summary: String {
        guard let peak = forecast.events.first(where: { $0.kind == .dailyPeak }) else {
            return "Estimated alertness relative to a rested peak."
        }
        return "Likely highest around \(Formatting.time(peak.time)), at about \(Int((forecast.todayPercent * 100).rounded())) percent of a rested peak."
    }

    private func percent(_ sample: AlertnessSample) -> Double {
        RestedPeak.percent(sample.alertness, referencePeak: forecast.referencePeak) * 100
    }
}

/// Each bar of sound is one night's closing balance. A night with no record is named, not read as zero.
struct DebtAudioGraph: AXChartDescriptorRepresentable {
    let ledger: DebtLedger

    func makeChartDescriptor() -> AXChartDescriptor {
        let days = ledger.entries.map { Formatting.day($0.day) }
        let points = zip(days, ledger.entries).map { day, entry in
            AXDataPoint(x: day, y: entry.balanceHours, label: entry.sleepHours == nil ? "No night recorded" : nil)
        }
        let y = AXNumericDataAxisDescriptor(title: "Estimated debt",
                                            range: 0...max(1, ledger.entries.map(\.balanceHours).max() ?? 1),
                                            gridlinePositions: []) { Formatting.duration($0 * 3600) }
        return AXChartDescriptor(title: "Estimated sleep debt",
                                 summary: "Now \(Formatting.duration(ledger.balanceHours * 3600)) over the last \(ledger.entries.count) nights.",
                                 xAxis: AXCategoricalDataAxisDescriptor(title: "Night ending", categoryOrder: days),
                                 yAxis: y, additionalAxes: [], series: [
                                     AXDataSeriesDescriptor(name: "Estimated debt", isContinuous: true, dataPoints: Array(points)),
                                 ])
    }
}

/// Missing nights have no point, so silence can't be mistaken for a night that met the target.
struct ChangeAudioGraph: AXChartDescriptorRepresentable {
    let ledger: DebtLedger

    func makeChartDescriptor() -> AXChartDescriptor {
        let known = ledger.entries.filter { $0.sleepHours != nil }
        let range = known.map(\.change)
        let y = AXNumericDataAxisDescriptor(title: "Change in estimated debt",
                                            range: min(-1, range.min() ?? -1)...max(1, range.max() ?? 1), gridlinePositions: [0]) {
            $0 == 0 ? "No change" : ($0 > 0 ? "Added " : "Reduced by ") + Formatting.duration(abs($0) * 3600)
        }
        return AXChartDescriptor(title: "Change each night", summary: nil,
                                 xAxis: AXCategoricalDataAxisDescriptor(title: "Night ending", categoryOrder: known.map { Formatting.day($0.day) }),
                                 yAxis: y, additionalAxes: [], series: [
                                     AXDataSeriesDescriptor(name: "Change", isContinuous: false, dataPoints: known.map {
                                         AXDataPoint(x: Formatting.day($0.day), y: $0.change)
                                     }),
                                 ])
    }
}
