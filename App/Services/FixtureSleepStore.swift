import Foundation
import SleepScience

/// Invented sleep histories for previews and tests. Never real data (the repository is public).
@MainActor
final class FixtureSleepStore: SleepStore {
    enum History: String, CaseIterable, Sendable {
        /// 23:00–07:00 every night.
        case regular
        /// 00:30–06:00 every night.
        case short
        /// Onset and length vary night to night, with one nap and one all-nighter.
        case irregular
        /// About one night in three recorded.
        case sparse
        case empty
    }

    let history: History
    let days: Int
    let calendar: Calendar
    let today: Date

    init(_ history: History, days: Int = 28, endingOn today: Date = .now, calendar: Calendar = .current) {
        self.history = history
        self.days = days
        self.calendar = calendar
        self.today = calendar.startOfDay(for: today)
    }

    func records(in interval: DateInterval) async throws -> SleepRecords {
        let all = allRecords()
        return SleepRecords(samples: all.samples.filter { $0.interval.intersects(interval) },
                            noSleepDays: all.noSleepDays.filter { interval.contains($0) })
    }

    func allRecords() -> SleepRecords {
        var records = SleepRecords()
        for offset in 0..<days {
            guard let wakeDay = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            switch history {
            case .regular:
                records.samples.append(night(endingOn: wakeDay, onset: (23, 0), hours: 8))
            case .short:
                records.samples.append(night(endingOn: wakeDay, onset: (0, 30), hours: 5.5))
            case .irregular:
                if offset == 5 {
                    records.noSleepDays.insert(wakeDay)
                    records.samples.append(nap(on: wakeDay, at: (14, 0), minutes: 90))
                    continue
                }
                let onsets = [(22, 30), (0, 45), (23, 15), (1, 30), (23, 50), (2, 0), (22, 0)]
                let lengths = [8.5, 6.0, 7.25, 5.5, 9.0, 6.5, 7.75]
                records.samples.append(night(endingOn: wakeDay, onset: onsets[offset % 7], hours: lengths[offset % 7],
                                             kind: offset % 3 == 0 ? .inBed : .asleep,
                                             origin: offset % 3 == 0 ? .automation : .healthKit))
                if offset == 9 { records.samples.append(nap(on: wakeDay, at: (15, 0), minutes: 30)) }
            case .sparse:
                if offset % 3 == 0 { records.samples.append(night(endingOn: wakeDay, onset: (23, 30), hours: 7)) }
            case .empty:
                break
            }
        }
        return records
    }

    private func night(endingOn wakeDay: Date, onset: (Int, Int), hours: Double, kind: SleepSample.Kind = .asleep,
                       origin: SleepSample.Origin = .healthKit) -> SleepSample {
        let onsetDay = onset.0 >= 12 ? calendar.date(byAdding: .day, value: -1, to: wakeDay)! : wakeDay
        let start = calendar.date(bySettingHour: onset.0, minute: onset.1, second: 0, of: onsetDay)!
        return SleepSample(start: start, end: start.addingTimeInterval(hours * 3600), kind: kind,
                           source: "fixture", origin: origin)
    }

    private func nap(on day: Date, at time: (Int, Int), minutes: Double) -> SleepSample {
        let start = calendar.date(bySettingHour: time.0, minute: time.1, second: 0, of: day)!
        return SleepSample(start: start, end: start.addingTimeInterval(minutes * 60), kind: .asleep, source: "fixture",
                           origin: .typed)
    }
}
