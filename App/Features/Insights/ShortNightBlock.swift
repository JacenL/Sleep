import Charts
import SleepScience
import SwiftUI

/// How short nights are predicted to add up. Only the difference from a steady eight hours is shown, in whole
/// reactions, because the model isn't meant as an absolute level and misses by more than one (SCIENCE.md section 4.2).
struct ShortNightBlock: View {
    @Environment(\.dynamicTypeSize) private var size
    let trend: ShortNightTrend

    var body: some View {
        if let last = trend.entries.last {
            let extra = Int(last.extraLapses.rounded())
            Block {
                VStack(alignment: .leading, spacing: 6) {
                    BlockTitle("Repeated short nights")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Self.headline(extra)).font(Typography.largeNumeral)
                        Text(Self.explanation(extra)).font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("short-nights")
                    chart(last).padding(.top, Spacing.m)
                    Text(caption).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    static func headline(_ extra: Int) -> String {
        extra == 0 ? "About the same" : "\(abs(extra)) \(extra > 0 ? "more" : "fewer")"
    }

    static func explanation(_ extra: Int) -> String {
        extra == 0 ? "as after eight hours in bed every night"
            : "slow \(abs(extra) == 1 ? "reaction" : "reactions") on a 10-minute test than after eight hours in bed every night"
    }

    private var caption: String {
        let missing = trend.assumedNights
        let error = McCauleyParameters.validationError.formatted(.number.precision(.fractionLength(0)))
        return "Predicted for an average person from time in bed. It isn’t a test of you, and in studies the model was typically off by about \(error)."
            + (missing == 0 ? "" : missing == 1 ? " One missing night counts as eight hours." : " \(missing) missing nights count as eight hours.")
    }

    private func chart(_ last: ShortNightTrend.Entry) -> some View {
        let values = trend.entries.map(\.extraLapses)
        // Never zoomed in further than this, so a difference smaller than the model's error looks small.
        let top = max(4, (values.max() ?? 0) + 0.5)
        let days = trend.entries.map(\.day)
        // The label goes on the side of the line that the trend isn't on.
        let startsBelow = values.prefix(5).reduce(0, +) < -0.5
        return Chart {
            RuleMark(y: .value("Eight hours a night", 0))
                .foregroundStyle(Palette.secondaryText.opacity(0.5))
                .lineStyle(.init(lineWidth: 1, dash: [3, 3]))
                .annotation(position: startsBelow ? .top : .bottom, alignment: .leading, spacing: 3) {
                    if !size.isAccessibilitySize { Text("8 h a night").font(.caption2).foregroundStyle(Palette.secondaryText) }
                }
            ForEach(trend.entries) { entry in
                LineMark(x: .value("Day", entry.day), y: .value("Extra slow reactions", entry.extraLapses))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.sleep)
                    .lineStyle(.init(lineWidth: 3, lineCap: .round))
            }
            PointMark(x: .value("Day", last.day), y: .value("Extra slow reactions", last.extraLapses))
                .symbol {
                    Circle().fill(Palette.sleep).frame(width: 10, height: 10)
                }
        }
        .chartYScale(domain: min(-top * 0.3, (values.min() ?? 0) - 0.5)...top)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine(stroke: .init(lineWidth: 0.75, dash: [2, 3])).foregroundStyle(Palette.secondaryText.opacity(0.35))
                AxisValueLabel {
                    if let extra = mark.as(Double.self), extra != 0 {
                        Text(extra.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always()))).font(.caption2.monospacedDigit())
                            .foregroundStyle(Palette.secondaryText).dynamicTypeSize(...DynamicTypeSize.large)
                    }
                }
            }
        }
        .chartXAxis {
            if !size.isAccessibilitySize {
                AxisMarks(values: [days[0], days[days.count / 2], last.day]) { mark in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated),
                                   anchor: mark.index == 0 ? .topLeading : mark.index == mark.count - 1 ? .topTrailing : .top)
                        .foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trend of repeated short nights")
        .accessibilityValue(Self.headline(Int(last.extraLapses.rounded())))
        .accessibilityChartDescriptor(ShortNightAudioGraph(trend: trend))
    }
}

#Preview("Short nights") { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview(.short))) }
#Preview("Steady nights") { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview())) }
#Preview("No data") { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview(.empty))) }
