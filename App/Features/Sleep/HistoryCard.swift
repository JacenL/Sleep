import SleepScience
import SwiftUI

/// A link to every recorded night, for places that only need the link.
struct HistoryLink: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        NavigationLink {
            NightlyHistoryView(model: NightlyHistory(environment: dashboard.environment))
        } label: { Label("Sleep history", systemImage: "tablecells") }
            .accessibilityHint("Browse every night or export a spreadsheet")
    }
}

/// How much you have slept lately, and the way to every night and the spreadsheet.
struct HistoryCard: View {
    @Environment(Dashboard.self) private var dashboard
    let data: Dashboard.Snapshot

    var body: some View {
        NavigationLink {
            NightlyHistoryView(model: NightlyHistory(environment: dashboard.environment))
        } label: {
            Card {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack {
                        CardTitle("Sleep history")
                        Spacer()
                        Chevron()
                    }
                    let nights = data.days.suffix(7).map(NightSummary.init)
                    let report = NightlyReport(days: nights.map(\.day), calendar: .current, allowanceMinutes: 0)
                    HStack(alignment: .bottom, spacing: Spacing.l) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let average = report.average { DurationText(average) } else { Text("—").font(Typography.largeNumeral) }
                            Text("average over \(report.count) of the last 7 nights")
                                .font(.subheadline)
                                .foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        WeekBars(nights: nights, targetHours: data.ledger.sleepNeedHours, allowance: data.allowance)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "tablecells")
                            .font(.caption.weight(.semibold))
                        Text("See every night or export a spreadsheet")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 2)
                }
                .multilineTextAlignment(.leading).foregroundStyle(Color.primary)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Sleep history")
        .accessibilityHint("Browse every night or export a spreadsheet")
    }
}

/// Seven small bars. The exact figures are one tap away, so these carry only the shape of the week.
private struct WeekBars: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false
    let nights: [NightSummary]
    let targetHours: Double
    let allowance: TimeInterval

    var body: some View {
        if !size.isAccessibilitySize {
            // Time asleep, because the dashed line is a target for sleep.
            let most = max(max(8, targetHours) * 3600, nights.compactMap { $0.asleep(allowance: allowance) }.max() ?? 0)
            let maxBarHeight: CGFloat = 50
            let targetY = maxBarHeight * min(1, (targetHours * 3600) / most)
            VStack(spacing: 5) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(nights.enumerated()), id: \.element.id) { index, night in
                        Group {
                            if let duration = night.asleep(allowance: allowance) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(LinearGradient(colors: [Palette.sleep, Palette.sleep.opacity(0.76)], startPoint: .top, endPoint: .bottom))
                                    .frame(width: 11, height: max(4, maxBarHeight * duration / most))
                                    .scaleEffect(y: grown || reduceMotion ? 1 : 0.08, anchor: .bottom)
                                    .animation(.smooth(duration: 0.5).delay(Double(index) * 0.03), value: grown)
                            } else {
                                Capsule().fill(Palette.secondaryText.opacity(0.35)).frame(width: 8, height: 2.5)
                            }
                        }.frame(width: 13)
                    }
                }
                .frame(height: maxBarHeight, alignment: .bottom)
                // Measured up from the foot of the bars, so it stays on the target whatever the label size.
                .background(alignment: .bottom) {
                    Line().stroke(Palette.secondaryText.opacity(0.45), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
                        .frame(height: 0.75).offset(y: -targetY)
                }
                HStack(spacing: 4) {
                    ForEach(Array(nights.enumerated()), id: \.element.id) { index, night in
                        let isLatest = index == nights.count - 1
                        Text(night.id, format: .dateTime.weekday(.narrow))
                            .font(.caption2.weight(isLatest ? .bold : .regular))
                            .foregroundStyle(isLatest ? Color.primary : Palette.secondaryText)
                            .fixedSize().frame(width: 13)
                    }
                }
            }
            .onAppear { grown = true }
            .accessibilityHidden(true)
        }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}
