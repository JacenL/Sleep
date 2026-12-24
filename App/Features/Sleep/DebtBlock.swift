import Charts
import SleepScience
import SwiftUI

struct DebtBlock: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let ledger: DebtLedger
    /// Patterns adds the nightly changes under the running balance.
    var showsChanges = false

    var body: some View {
        Block {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    BlockTitle("Estimated sleep debt")
                    Spacer()
                    NavigationLink { Contributions(ledger: ledger) } label: {
                        Text("Each night").font(.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Nightly changes")
                }.padding(.vertical, -8)
                let compact = !showsChanges && size <= .large
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        DurationText(ledger.balanceHours * 3600)
                        Text("over \(ledger.entries.count - ledger.daysWithoutData) of the last 14 nights")
                            .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }.layoutPriority(1)
                    if compact {
                        Spacer(minLength: 0)
                        trend.frame(maxWidth: 126)
                    }
                }
                if !compact { trend.padding(.top, Spacing.m) }
                if showsChanges { NightlyChanges(ledger: ledger) }
                if ledger.entries.contains(where: \.noSleepDetected) {
                    Text("Includes nights the phone estimated as zero sleep.").font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                if ledger.daysWithoutData > 0 {
                    Text(missingNights).font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }

    private var missingNights: String {
        let filled = ledger.entries.count(where: \.filledFromUsualNight)
        if filled == 0 { return "Limited data. Missing nights leave the balance unchanged." }
        return filled == ledger.daysWithoutData
            ? "Limited data. Missing nights are filled with your usual night."
            : "Limited data. Missing nights between recorded ones are filled with your usual night. Others leave the balance unchanged."
    }

    private var trend: some View {
        Chart {
            ForEach(ledger.entries, id: \.day) { entry in
                LineMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.sleep)
                    .lineStyle(.init(lineWidth: 3, lineCap: .round))
            }
            if let last = ledger.entries.last {
                PointMark(x: .value("Day", last.day), y: .value("Debt in hours", last.balanceHours))
                    .symbol {
                        Circle().fill(Palette.sleep).frame(width: 10, height: 10)
                    }
            }
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            if !size.isAccessibilitySize && (showsChanges || size > .large) {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .frame(height: showsChanges || size > .large ? 114 : 52)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep debt trend")
        .accessibilityValue(Formatting.duration(ledger.balanceHours * 3600))
        .accessibilityHint("Open Nightly changes for individual nights.")
        .accessibilityChartDescriptor(DebtAudioGraph(ledger: ledger))
    }
}

/// The change each night made to the balance, as listed in Nightly changes. Direction carries the meaning.
private struct NightlyChanges: View {
    let ledger: DebtLedger

    var body: some View {
        Text("Change each night").font(.subheadline.weight(.semibold)).padding(.top, Spacing.l)
        Chart {
            ForEach(ledger.entries.filter { $0.sleepHours != nil }, id: \.day) { entry in
                BarMark(x: .value("Day", entry.day, unit: .day), y: .value("Change in hours", entry.change), width: .ratio(0.56))
                    .cornerRadius(1)
                    .foregroundStyle(Palette.sleep.opacity(entry.change > 0 ? 1 : 0.45))
            }
            RuleMark(y: .value("No change", 0))
                .foregroundStyle(Palette.secondaryText.opacity(0.32))
                .lineStyle(.init(lineWidth: 1, dash: [3, 3]))
        }
        .chartYAxis(.hidden).chartXAxis(.hidden)
        .frame(height: 82)
        .accessibilityChartDescriptor(ChangeAudioGraph(ledger: ledger))
        Text("Bars above the line added to your debt. Bars below paid some back.")
            .font(.footnote).foregroundStyle(Palette.secondaryText)
    }
}

private struct Contributions: View {
    let ledger: DebtLedger
    var body: some View {
        CozyList {
            Section {
                ForEach(ledger.entries.reversed(), id: \.day) { entry in
                    LabeledContent {
                        if entry.sleepHours == nil { Text("Unknown") }
                        else {
                            Text((entry.change > 0 ? "+" : entry.change < 0 ? "−" : "") + Formatting.duration(abs(entry.change) * 3600)).monospacedDigit()
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(Formatting.day(entry.day))
                            if entry.noSleepDetected {
                                Text("Phone estimated no overnight sleep").font(.caption).foregroundStyle(Palette.secondaryText)
                            } else if entry.filledFromUsualNight {
                                Text("No data: filled with your usual night").font(.caption).foregroundStyle(Palette.secondaryText)
                            } else if entry.containsEstimatedSleep {
                                Text("Sleep estimated from time in bed").font(.caption).foregroundStyle(Palette.secondaryText)
                            }
                        }
                    }
                }
            } header: { ListCaption { Text("Change in estimated debt") } } footer: { ListCaption {
                Text("Each night compared with your \(Formatting.duration(ledger.sleepNeedHours * 3600)) target. We count 86% of an estimated night as sleep, our best estimate from sleep-laboratory studies, so it counts for less than it lasted. Hours you type in count in full. The balance never goes below zero.")
            } }
            MethodLink()
        }
        .navigationTitle("Nightly changes").navigationBarTitleDisplayMode(.inline)
    }
}
