import Charts
import SleepScience
import SwiftUI

struct DebtCard: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let ledger: DebtLedger
    /// Insights adds the nightly changes under the running balance.
    var showsChanges = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle("Estimated sleep debt")
                    Spacer()
                    NavigationLink { Contributions(ledger: ledger) } label: {
                        Label("Nightly changes", systemImage: "info.circle")
                            .labelStyle(.iconOnly)
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 32, height: 32)
                            .background(Palette.inset, in: Circle())
                            .overlay {
                                Circle().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
                            }
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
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
                AreaMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(
                        colors: [Palette.sleep.opacity(0.32), Palette.sleep.opacity(0.06), Palette.sleep.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                LineMark(x: .value("Day", entry.day), y: .value("Debt in hours", entry.balanceHours))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.sleep)
                    .lineStyle(.init(lineWidth: 2.5, lineCap: .round))
            }
            if let last = ledger.entries.last {
                PointMark(x: .value("Day", last.day), y: .value("Debt in hours", last.balanceHours))
                    .symbol {
                        ZStack {
                            Circle().fill(Palette.sleep.opacity(0.22)).frame(width: 18, height: 18)
                            Circle().fill(Palette.sleep)
                                .overlay(Circle().stroke(Palette.surface, lineWidth: 2.5))
                                .frame(width: 10, height: 10)
                        }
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
                    .cornerRadius(3.5)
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
            } header: { Text("Change in estimated debt") } footer: {
                Text("Each night compared with your \(Formatting.duration(ledger.sleepNeedHours * 3600)) target. We count 86% of an estimated night as sleep, our best estimate from sleep-laboratory studies, so it counts for less than it lasted. Hours you type in count in full. The balance never goes below zero.")
            }
            MethodLink()
        }
        .navigationTitle("Nightly changes").navigationBarTitleDisplayMode(.inline)
    }
}
