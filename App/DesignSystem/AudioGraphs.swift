import Accessibility
import SleepScience
import SwiftUI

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
        let points = zip(days, ledger.entries).map { day, entry -> AXDataPoint in
            // A filled night is still a night nobody recorded, and VoiceOver says so.
            let label = entry.sleepHours == nil ? "No night recorded"
                : entry.filledFromUsualNight ? "No night recorded, filled with your usual night" : nil
            return AXDataPoint(x: day, y: entry.balanceHours, label: label)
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

/// Each point is one day beside a steady eight hours, with the assumed nights named.
struct ShortNightAudioGraph: AXChartDescriptorRepresentable {
    let trend: ShortNightTrend

    func makeChartDescriptor() -> AXChartDescriptor {
        let days = trend.entries.map { Formatting.day($0.day) }
        let values = trend.entries.map(\.extraLapses)
        let y = AXNumericDataAxisDescriptor(title: "Slow reactions beside eight hours a night",
                                            range: min(-1, values.min() ?? -1)...max(1, values.max() ?? 1), gridlinePositions: [0]) {
            let count = abs($0).formatted(.number.precision(.fractionLength(1)))
            return $0 < 0 ? count + " fewer" : count + " more"
        }
        return AXChartDescriptor(title: "Repeated short nights", summary: nil,
                                 xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: days),
                                 yAxis: y, additionalAxes: [], series: [
                                     AXDataSeriesDescriptor(name: "Predicted difference", isContinuous: true,
                                                            dataPoints: zip(days, trend.entries).map { day, entry in
                                         AXDataPoint(x: day, y: entry.extraLapses, label: entry.isAssumed ? "Night missing, counted as eight hours" : nil)
                                     }),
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
