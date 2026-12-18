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
                VStack(alignment: .leading, spacing: Spacing.m) {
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
                            Text("average over \(report.count) of the last 7 nights").font(.subheadline).foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        WeekBars(nights: nights)
                    }
                    Text("See every night or export a spreadsheet").font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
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
    let nights: [NightSummary]

    var body: some View {
        if !size.isAccessibilitySize {
            let most = max(8 * 3600, nights.compactMap(\.duration).max() ?? 0)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(nights) { night in
                    VStack(spacing: 4) {
                        if let duration = night.duration {
                            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Palette.sleep)
                                .frame(width: 11, height: max(3, 46 * duration / most))
                        } else {
                            Capsule().fill(Palette.secondaryText.opacity(0.4)).frame(width: 7, height: 2)
                        }
                        Text(night.id, format: .dateTime.weekday(.narrow)).font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                }
            }.accessibilityHidden(true)
        }
    }
}
