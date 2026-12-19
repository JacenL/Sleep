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
                        WeekBars(nights: nights, targetHours: data.ledger.sleepNeedHours)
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

    var body: some View {
        if !size.isAccessibilitySize {
            let most = max(max(8, targetHours) * 3600, nights.compactMap(\.duration).max() ?? 0)
            let maxBarHeight: CGFloat = 50
            let targetY = maxBarHeight * min(1, (targetHours * 3600) / most)
            ZStack(alignment: .bottom) {
                // Subtle dashed target guide across the mini week bars.
                Path { path in
                    let y = maxBarHeight - targetY + 14
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: 112, y: y))
                }
                .stroke(Palette.secondaryText.opacity(0.24), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
                .frame(width: 112, height: maxBarHeight + 16)

                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(nights.enumerated()), id: \.element.id) { index, night in
                        let isLatest = index == nights.count - 1
                        VStack(spacing: 5) {
                            if let duration = night.duration {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Palette.sleep, Palette.sleep.opacity(0.76)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ))
                                    .frame(width: 11, height: max(4, maxBarHeight * duration / most))
                                    .scaleEffect(y: grown || reduceMotion ? 1 : 0.08, anchor: .bottom)
                                    .animation(.smooth(duration: 0.5).delay(Double(index) * 0.03), value: grown)
                            } else {
                                Capsule()
                                    .fill(Palette.secondaryText.opacity(0.35))
                                    .frame(width: 8, height: 2.5)
                            }
                            Text(night.id, format: .dateTime.weekday(.narrow))
                                .font(.caption2.weight(isLatest ? .bold : .regular))
                                .foregroundStyle(isLatest ? Color.primary : Palette.secondaryText)
                        }
                    }
                }
            }
            .onAppear { grown = true }
            .accessibilityHidden(true)
        }
    }
}
