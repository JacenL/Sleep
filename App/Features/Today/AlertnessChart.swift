import Accessibility
import Charts
import SleepScience
import SwiftUI

/// The predicted curve for one waking day. Energy adds scrubbing and a "now" rule. Day detail shows it plain.
struct AlertnessChart: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    var cursor: Date?
    var sample: AlertnessSample?

    var body: some View {
        Chart {
            ForEach(forecast.curve, id: \.time) { point in
                AreaMark(x: .value("Time", point.time), y: .value("Predicted alertness", point.alertness))
                    .foregroundStyle(LinearGradient(colors: [Palette.energyHigh.opacity(0.32), Palette.energyLow.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.time), y: .value("Predicted alertness", point.alertness))
                    .lineStyle(StrokeStyle(lineWidth: 3, dash: [6, 3]))
                    .foregroundStyle(LinearGradient(gradient: Palette.energyGradient, startPoint: .bottom, endPoint: .top))
            }
            RuleMark(y: .value("Rested peak", forecast.referencePeak))
                .foregroundStyle(Color.secondary.opacity(0.35))
            if let cursor {
                RuleMark(x: .value("Time", cursor)).foregroundStyle(Color.secondary)
            }
            if let sample {
                PointMark(x: .value("Time", sample.time), y: .value("Prediction", sample.alertness))
                    .foregroundStyle(Palette.energyHigh)
            }
        }
        .chartYScale(domain: ThreeProcessParameters.published.scaleMinimum...max(forecast.referencePeak, forecast.curve.map(\.alertness).max() ?? forecast.referencePeak))
        .chartYAxis(.hidden)
        .chartXScale(domain: forecast.wake...forecast.bedtime)
        .chartXAxis {
            if !size.isAccessibilitySize {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisTick()
                    // Keep a label near either edge (often midnight) inside the plot.
                    let position = (value.as(Date.self) ?? forecast.wake).timeIntervalSince(forecast.wake)
                        / forecast.bedtime.timeIntervalSince(forecast.wake)
                    let anchor: UnitPoint = position < 0.08 ? .topLeading : position > 0.92 ? .topTrailing : .top
                    AxisValueLabel(format: .dateTime.hour().minute(), centered: false, anchor: anchor)
                }
            }
        }
        .accessibilityLabel("Predicted alertness from wake to bedtime")
        .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: forecast))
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
