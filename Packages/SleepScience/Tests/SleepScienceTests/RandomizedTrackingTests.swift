import Foundation
import Testing
@testable import SleepScience

/// Fixed streams and explicit integer mapping keep a failed case repeatable across Swift versions.
private struct Stream {
    var seed: UInt64

    mutating func below(_ limit: Int) -> Int {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return Int(seed % UInt64(limit))
    }
}

struct RandomizedTrackingTests {
    // Include both sides of a one-hour and a half-hour clock change, a skipped
    // midnight and a leap day on opposite sides of the international date line.
    private let cases = [
        ("America/New_York", 2024, 3, 10), ("America/New_York", 2024, 11, 3),
        ("Australia/Lord_Howe", 2024, 4, 7), ("Australia/Lord_Howe", 2024, 10, 6),
        ("America/Santiago", 2024, 9, 8), ("Asia/Kathmandu", 2024, 2, 29),
        ("Pacific/Kiritimati", 2024, 2, 29), ("Pacific/Honolulu", 2024, 2, 29)
    ]

    @Test func motionWithInterruptionsAndMissingEdges() throws {
        var rng = Stream(seed: 0xAC71_0171)
        for (zone, y, m, d) in cases {
            let clock = TestClock(timeZone: zone)
            let cal = clock.calendar
            let day = clock.day(y, m, d)
            let yesterday = clock.adding(days: -1, to: clock.date(y, m, d, 12))
            let evening = try #require(cal.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday))
            let close = clock.date(y, m, d, 14)
            let window = DateInterval(start: evening, end: close)
            #expect(NightDetector.window(forNightEndingOn: day, calendar: cal) == window)
            for trial in 0..<24 {
                let tag = Comment(rawValue: "\(zone) \(y)-\(m)-\(d) case \(trial)")
                let start = evening.addingTimeInterval(.minutes(Double(180 + rng.below(160))))
                let end = clock.date(y, m, d, 5 + rng.below(4), rng.below(60))
                let gap = start.addingTimeInterval(.minutes(Double(65 + rng.below(30))))
                let resume = gap.addingTimeInterval(.minutes(Double(20 + rng.below(30))))
                let records = [MotionRecord(start: start, state: .still),
                               MotionRecord(start: gap, state: .unknown),
                               MotionRecord(start: resume, state: .still),
                               MotionRecord(start: end, state: .moving)]
                func detect(_ history: [MotionRecord], _ now: Date, steps: [StepSlice] = []) -> NightDetection {
                    NightDetector.detect(nightEndingOn: day, activity: history, steps: steps,
                                         habitualWake: .init(hour: 7, minute: 0), now: now, calendar: cal)
                }
                let night = DateInterval(start: start, end: end)
                #expect(detect(records, end.addingTimeInterval(899)) == .undecided, tag)
                #expect(detect(records, end.addingTimeInterval(900)) == .night(night), tag)
                let walk = StepSlice(interval: DateInterval(start: gap, duration: 300), steps: 1 + rng.below(40))
                // The interruption is early enough that the second block is always longer.
                #expect(detect(records, close, steps: [walk]) == .night(.init(start: resume, end: end)), tag)
                #expect(detect([], close, steps: [walk]) == .undecided, tag)

                let cutoff = evening.addingTimeInterval(window.duration / 10)
                let late = cutoff.addingTimeInterval(Double(1 + rng.below(600)))
                #expect(detect([.init(start: cutoff, state: .moving)], close) == .noSleep(provisional: false), tag)
                #expect(detect([.init(start: late, state: .moving)], close) == .undecided, tag)
            }
        }
    }

    @Test func mergeMatchesFiveMinuteOccupancyAndLocalEndDates() {
        var rng = Stream(seed: 0xC105_E0FF)
        for (zone, y, m, d) in cases {
            let clock = TestClock(timeZone: zone)
            let end = clock.date(y, m, d, 9)
            let start = end.addingTimeInterval(-12 * 3600)
            func time(_ slot: Int) -> Date { start.addingTimeInterval(Double(slot * 300)) }
            let travel = TestClock(timeZone: "Pacific/Honolulu").calendar
            for trial in 0..<24 {
                let tag = Comment(rawValue: "\(zone) \(y)-\(m)-\(d) case \(trial)")
                var samples: [SleepSample] = []
                var asleep = Set<Int>(), awake = Set<Int>(), typed = Set<Int>()
                for i in 0..<18 {
                    let from = rng.below(144)
                    let to = min(144, from + 1 + rng.below(24))
                    let slot = from..<to
                    switch i % 3 {
                    case 0: asleep.formUnion(slot)
                    case 1: awake.formUnion(slot)
                    default: typed.formUnion(slot)
                    }
                    samples.append(.init(start: time(from), end: time(to),
                                         kind: i % 3 == 1 ? .awake : .asleep, source: "sample \(i)",
                                         origin: i % 3 == 2 ? .typed : .healthKit))
                }
                // The whole time-in-bed session overlaps measured sleep. A duplicate
                // from another read and a different order must not add any minutes.
                samples.append(.init(start: start, end: end, kind: .inBed, source: "phone", origin: .motionDetected))
                let expected = asleep.subtracting(awake).union(typed).sorted()
                let episodes = EpisodeMerger.episodes(from: samples)
                #expect(EpisodeMerger.episodes(from: samples.reversed() + [samples[rng.below(18)]]) == episodes, tag)
                let slots = episodes.flatMap(\.fragments).flatMap { span in
                    let first = Int(span.start.timeIntervalSince(start) / 300)
                    let count = Int(span.duration / 300)
                    return Array(first..<(first + count))
                }
                #expect(slots == expected, tag)
                // Six empty slots make a 30-minute gap. Smaller gaps stay in the same episode.
                let breaks = zip(expected, expected.dropFirst()).filter { $1 - $0 > 6 }
                #expect(episodes.map(\.end) == (breaks.map { time($0.0 + 1) } + [time(expected.last! + 1)]), tag)
                for cal in [clock.calendar, travel] {
                    let days = DayAssigner.days(from: episodes, firstDay: start, lastDay: end, calendar: cal)
                    #expect(days.flatMap(\.episodes) == episodes, tag)
                    #expect(days.allSatisfy { day in
                        day.episodes.allSatisfy { cal.isDate($0.end, inSameDayAs: day.day) }
                    }, tag)
                }
            }
        }
    }

    @Test func debtMatchesIntegerMinutesIncludingMissingNightsAndNaps() throws {
        var rng = Stream(seed: 0xDEB7_2024)
        for (zone, y, m, d) in cases {
            let clock = TestClock(timeZone: zone)
            let cal = clock.calendar
            // Step local noons independently of the package's start-of-day traversal.
            let noon = clock.date(y, m, d, 12)
            let dates = (-8...6).map { clock.adding(days: $0, to: noon) }
            let today = try #require(dates.last)
            for trial in 0..<24 {
                let tag = Comment(rawValue: "\(zone) \(y)-\(m)-\(d) case \(trial)")
                let need = 360 + 15 * rng.below(17)
                var episodes: [SleepEpisode] = []
                var zeros = Set<Date>(), detected = Set<Date>()
                var minutes: [Int?] = []
                for date in dates {
                    let day = cal.startOfDay(for: date)
                    let nap = rng.below(2) == 0 ? 0 : 10 + rng.below(80)
                    func add(_ length: Int, ending end: Date) {
                        let span = DateInterval(start: end.addingTimeInterval(-Double(length * 60)), end: end)
                        episodes.append(SleepEpisode(fragments: [span], quality: .manual, origins: [.typed]))
                    }
                    if nap > 0 { add(nap, ending: date) }
                    switch trial == 0 ? 1 : rng.below(6) {
                    case 0: minutes.append(nil)
                    case 1:
                        if rng.below(2) == 0 { zeros.insert(day) } else { detected.insert(day) }
                        minutes.append(nap)
                    default:
                        let main = 180 + rng.below(480)
                        add(main, ending: rng.below(3) == 0 ? day : date.addingTimeInterval(-6 * 3600))
                        minutes.append(main + nap)
                    }
                }
                let days = DayAssigner.days(from: episodes, noSleepDays: zeros, detectedNoSleepDays: detected,
                                            firstDay: dates[0], lastDay: today, calendar: cal)
                let ledger = DebtLedger.compute(days: days.reversed(), today: today,
                                                sleepNeedHours: Double(need) / 60, calendar: cal)
                try #require(ledger.entries.count == 14, tag)
                var balance = 0
                for (i, entry) in ledger.entries.enumerated() {
                    let expected = minutes[i + 1] // Drop the extra oldest day.
                    let previous = balance
                    if let expected { balance = min(7 * need, max(0, balance + need - expected)) }
                    #expect(entry.day == cal.startOfDay(for: dates[i + 1]), tag)
                    #expect(entry.sleepHours == expected.map { Double($0) / 60 }, tag)
                    #expect(entry.noSleepDetected == detected.contains(entry.day), tag)
                    #expect(abs(entry.balanceHours * 60 - Double(balance)) < 1e-8, tag)
                    #expect(abs(entry.change * 60 - Double(balance - previous)) < 1e-8, tag)
                }
                #expect(ledger.daysWithoutData == minutes.suffix(14).filter { $0 == nil }.count, tag)
            }
        }
    }
}
