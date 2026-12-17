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
    @State var model: MonthModel
    let need: Double
    /// Changes when the log does, so the month reloads after an edit.
    let revision: Date

    private struct Key: Hashable { let month: Date; let revision: Date }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button { model.move(by: -1) } label: { arrow("Previous month", "chevron.left", .leading) }
                Spacer()
                Text(model.first, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { model.move(by: 1) } label: { arrow("Next month", "chevron.right", .trailing) }
                    .disabled(model.isCurrent())
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 12) {
                ForEach(Array(model.weekdays.enumerated()), id: \.offset) { _, name in
                    Text(name).foregroundStyle(Palette.secondaryText)
                }.accessibilityHidden(true)
                ForEach(0..<(model.padding + model.dayCount), id: \.self) { index in
                    if index < model.padding { Color.clear.accessibilityHidden(true) }
                    else { cell(model.date(index - model.padding)) }
                }
            }.font(.caption)
            if let error = model.error {
                Text(error).font(.footnote)
            } else if model.hasLoaded, !model.days.contains(where: \.hasData) {
                Text("No sleep recorded this month.").font(.footnote)
            }
            Text("A full ring meets your target.").font(.caption).foregroundStyle(Palette.secondaryText)
        }
        .task(id: Key(month: model.first, revision: revision)) { await model.load() }
    }

    private func arrow(_ title: String, _ symbol: String, _ edge: Alignment) -> some View {
        Label(title, systemImage: symbol).labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44, alignment: edge).contentShape(Rectangle())
    }

    @ViewBuilder private func cell(_ date: Date) -> some View {
        if let day = model.days.first(where: { $0.day == date }) {
            DayLink(day: day) {
                VStack(spacing: 3) {
                    ZStack {
                        Circle().fill(Palette.sleep.opacity(day.hasData ? 0.12 : 0))
                        Circle().stroke(Palette.secondaryText.opacity(0.16), lineWidth: 3.5)
                        Circle().trim(from: 0, to: min(1, day.totalSleep / (need * 3600)))
                            .stroke(Palette.sleep, style: .init(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(date, format: .dateTime.day()).font(.footnote.weight(.semibold))
                    }.frame(width: 36, height: 36)
                    Text(day.hasData ? Formatting.compactDuration(day.totalSleep) : "–")
                        .font(.caption2.monospacedDigit()).foregroundStyle(Palette.secondaryText).minimumScaleFactor(0.65)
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
