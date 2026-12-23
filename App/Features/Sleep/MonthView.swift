import Observation
import SleepScience
import SwiftUI

/// One calendar month, read from the store when it is shown, so going back isn't limited to what Energy loads.
@MainActor @Observable
final class MonthModel {
    private let environment: AppEnvironment
    private let calendar: Calendar
    /// The start of the month on screen.
    private(set) var first: Date
    private(set) var days: [SleepDay] = []
    private(set) var hasLoaded = false
    private(set) var error: String?
    private var allowance: TimeInterval = 0

    init(environment: AppEnvironment, now: Date = .now, calendar: Calendar = .current) {
        self.environment = environment
        self.calendar = calendar
        first = calendar.dateInterval(of: .month, for: now)!.start
    }

    /// Blank cells before the first of the month.
    var padding: Int { (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7 }
    var dayCount: Int { calendar.range(of: .day, in: .month, for: first)!.count }
    var weekdays: [String] {
        (0..<7).map { calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }
    /// Naps and estimated time asleep, as the debt counts them (SCIENCE.md 3.2).
    func asleep(_ day: SleepDay) -> TimeInterval {
        SleepEstimates.live.asleepSeconds(of: day, alreadyTrimmed: allowance)
    }
    func date(_ index: Int) -> Date { calendar.startOfDay(offsetBy: index, from: first) }
    func isCurrent(now: Date = .now) -> Bool { calendar.isDate(first, equalTo: now, toGranularity: .month) }

    func move(by months: Int, now: Date = .now) {
        guard let target = calendar.date(byAdding: .month, value: months, to: first),
              let month = calendar.dateInterval(of: .month, for: target), month.start <= now else { return }
        first = month.start
        days = []
        hasLoaded = false
    }

    func load(now: Date = .now) async {
        let month = first
        let allowance = Double(environment.settings().fallAsleepMinutes) * 60
        self.allowance = allowance
        do {
            // Stop at today so future dates stay blank instead of reading as missing nights.
            let end = min(now, calendar.dateInterval(of: .month, for: month)!.end.addingTimeInterval(-1))
            let history = try await environment.combined.history(days: calendar.component(.day, from: end), endingAt: end,
                                                                 calendar: calendar, fallAsleepAllowance: allowance)
            // A slow Health read for a month the user has already left must not land on this one.
            guard month == first else { return }
            days = history.days
            error = nil
        } catch {
            guard month == first else { return }
            self.error = error.localizedDescription
        }
        hasLoaded = true
    }
}

struct MonthView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var model: MonthModel
    let need: Double
    /// Changes when the log does, so the month reloads after an edit.
    let revision: Date

    private struct Key: Hashable { let month: Date; let revision: Date }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { model.move(by: -1) } label: { arrow("Previous month", "chevron.left") }
                Spacer()
                Text(model.first, format: .dateTime.month(.wide).year())
                    .font(.headline)
                    .contentTransition(.numericText())
                Spacer()
                Button { model.move(by: 1) } label: { arrow("Next month", "chevron.right") }
                    .disabled(model.isCurrent())
            }
            .padding(.vertical, -5)
            Grid(horizontalSpacing: 4, verticalSpacing: 6) {
                GridRow {
                    ForEach(Array(model.weekdays.enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.secondaryText)
                            .frame(maxWidth: .infinity)
                    }
                }.accessibilityHidden(true)
                ForEach(0..<(model.padding + model.dayCount + 6) / 7, id: \.self) { week in
                    GridRow {
                        ForEach(0..<7, id: \.self) { weekday in
                            let index = week * 7 + weekday - model.padding
                            if index < 0 || index >= model.dayCount { Color.clear.frame(height: 1).accessibilityHidden(true) }
                            else { cell(model.date(index)).frame(maxWidth: .infinity) }
                        }
                    }
                }
            }.font(.caption)
            if let error = model.error {
                Text(error).font(.footnote)
            } else if model.hasLoaded, !model.days.contains(where: \.hasData) {
                Text("No sleep recorded this month.").font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            Text("A full ring meets your target, by estimated time asleep.").font(.caption).foregroundStyle(Palette.secondaryText)
        }
        .task(id: Key(month: model.first, revision: revision)) { await model.load() }
    }

    private func arrow(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .frame(width: 32, height: 32)
            .background(Palette.inset, in: Circle())
            .overlay {
                Circle().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    @ViewBuilder private func cell(_ date: Date) -> some View {
        if let day = model.days.first(where: { $0.day == date }) {
            // The target means sleep, so the ring uses time asleep. The figure below stays what was recorded.
            let asleep = model.asleep(day)
            let fraction = need > 0 ? min(1, asleep / (need * 3600)) : 0
            let metTarget = asleep >= need * 3600 && day.hasData
            DayLink(day: day) {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(Palette.sleep.opacity(metTarget ? (scheme == .dark ? 0.22 : 0.14) : day.hasData ? 0.08 : 0))
                        Circle()
                            .stroke(Palette.secondaryText.opacity(0.16), lineWidth: 3.5)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(
                                Palette.sleep,
                                style: .init(lineWidth: 3.5, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: fraction)
                        Text(date, format: .dateTime.day())
                            .font(.footnote.weight(metTarget ? .bold : .semibold))
                            .foregroundStyle(Color.primary)
                    }.frame(width: 34, height: 34)
                    Text(day.hasData ? Formatting.compactDuration(day.totalSleep) : "–")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Palette.secondaryText)
                        .minimumScaleFactor(0.65)
                }.contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(Formatting.day(date))
            .accessibilityValue(day.hasData ? Formatting.duration(day.totalSleep) : "No night recorded")
        } else {
            Text(date, format: .dateTime.day()).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
        }
    }
}
