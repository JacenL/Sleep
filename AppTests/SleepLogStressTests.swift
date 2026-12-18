import Foundation
import SleepScience
import Testing
@testable import Sleep

/// Long random histories with fixed seeds, so a failure always repeats. Every step checks what must hold whatever the
/// user, a Shortcuts action or detection does. Set TEST_RUNNER_STRESS_SEEDS for a longer run than the everyday one.
@MainActor
struct SleepLogStressTests {
    nonisolated private static let seeds = 1...(ProcessInfo.processInfo.environment["STRESS_SEEDS"].flatMap(Int.init) ?? 3)

    /// SplitMix64. The system generator can't be seeded.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @MainActor private final class World {
        var random: Seeded
        var calendar: Calendar
        var now: Date
        let provider = FakeMotionHistoryProvider()
        private(set) var store: ManualSleepStore!
        private(set) var combined: CombinedSleepStore!
        private var motion: [MotionRecord] = []
        /// What the user said, kept apart from the store.
        var typed: [UUID: DateInterval] = [:]
        /// Nights whose detected result the user deleted or edited. Detection must never fill them again.
        var corrected: Set<Date> = []
        var log: [String] = []

        init(seed: UInt64, from start: DateComponents, days: Int) {
            random = Seeded(state: seed)
            calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "America/New_York")!
            now = calendar.date(from: start)!
            let first = calendar.startOfDay(for: now)
            motion.append(MotionRecord(start: first.addingTimeInterval(-10 * 86400), isStill: false))
            for offset in -8...days {
                let day = calendar.startOfDay(offsetBy: offset, from: first)
                if Int.random(in: 0..<8, using: &random) == 0 { continue }  // up all night
                let asleep = day.addingTimeInterval(Double(Int.random(in: -120...240, using: &random)) * 60)
                let awake = asleep.addingTimeInterval(Double(Int.random(in: 180...600, using: &random)) * 60)
                motion.append(MotionRecord(start: asleep, isStill: true))
                motion.append(MotionRecord(start: awake, isStill: false))
            }
            motion.sort { $0.start < $1.start }
            store = ManualSleepStore(container: Persistence.inMemory(), calendar: { [unowned self] in self.calendar })
            combined = CombinedSleepStore([store])
        }

        func pick(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }

        func detect() async throws {
            // iOS keeps about a week.
            let oldest = now.addingTimeInterval(-7 * 86400)
            provider.history = motion.filter { $0.start >= oldest && $0.start <= now }
            try await NightDetectionService(provider: provider, manualStore: store, combined: combined).run(now: now, calendar: calendar)
        }

        func span() -> DateInterval {
            let end = now.addingTimeInterval(-Double(pick(0...4000)) * 60)
            return DateInterval(start: end.addingTimeInterval(-Double(pick(5...660)) * 60), end: end)
        }

        /// Recent nights with a final decision, and the stretch motion found, if any.
        func finalNights() throws -> [Date: DateInterval?] {
            let today = calendar.startOfDay(for: now)
            let entries = try store.entries().filter { $0.origin == .motionDetected && $0.detectionFinal }
            return Dictionary(uniqueKeysWithValues: try (0..<12).map { calendar.startOfDay(offsetBy: -$0, from: today) }
                .filter(store.hasFinalDetection).map { day in
                    (day, entries.first { $0.interval.map(night(of:)) == day }?.interval)
                })
        }

        /// Whether something ranked above motion replaces what it found, `stretch` or no sleep at all. Entries less
        /// than 30 minutes apart are one sleep (SCIENCE.md section 3, rule 3), so two naps can do it together.
        func isSettled(_ night: Date, over stretch: DateInterval?) async throws -> Bool {
            if try store.hasHandRecord(nightEndingOn: night) { return true }
            let records = try await combined.records(days: 14, endingAt: now, calendar: calendar)
            let days = DayAssigner.days(from: EpisodeMerger.episodes(from: records.records.withoutDetections.samples),
                                        noSleepDays: records.records.noSleepDays, firstDay: night, lastDay: night, calendar: calendar)
            return days.flatMap(\.mainSleep).contains { main in
                stretch.map { NightDetector.replaces(main, typed: Array(typed.values), night: $0) } ?? !NightDetector.isShortEntry(main)
            }
        }

        /// Recent closed nights where the rule finds a stretch in the phone's history.
        func nightsMotionShows() -> [(night: Date, stretch: DateInterval)] {
            (0..<6).compactMap { offset in
                let night = calendar.startOfDay(offsetBy: -offset, from: calendar.startOfDay(for: now))
                guard NightDetector.isFinal(nightEndingOn: night, now: now, calendar: calendar),
                      case .night(let stretch) = NightDetector.detect(nightEndingOn: night, activity: provider.history, steps: [],
                                                                      habitualWake: DisplayConventions.defaultHabitualWake,
                                                                      now: now, calendar: calendar) else { return nil }
                return (night, stretch)
            }
        }

        /// Every entry in local time, for reading a failure.
        func table() throws -> String {
            let style = Date.ISO8601FormatStyle(timeZone: calendar.timeZone)
            let zeros = try store.detectedNoSleepDays().map { "no sleep detected \($0.formatted(style))" }
            return try zeros.joined(separator: ", ") + "\n  " + store.entries().reversed().map {
                "\($0.originRaw)\($0.detectionFinal ? " final" : "") \($0.start.formatted(style))/\($0.end?.formatted(style) ?? "open")"
            }.joined(separator: "\n  ")
        }

        /// The night a detected stretch belongs to. One that starts from 18:00 on and ends before midnight is the start
        /// of the next night.
        func night(of stretch: DateInterval) -> Date {
            let day = calendar.startOfDay(for: stretch.end)
            return calendar.startOfDay(for: stretch.start) == day && calendar.component(.hour, from: stretch.start) >= 18
                ? calendar.startOfDay(offsetBy: 1, from: day) : day
        }

        func detected() throws -> [DateInterval] {
            try store.entries().filter { $0.origin == .motionDetected }.compactMap(\.interval).sorted { $0.start < $1.start }
        }
    }

    private func run(seed: UInt64, from start: DateComponents, travel: Bool) async throws {
        let world = World(seed: seed, from: start, days: 16)
        let store = world.store!
        for step in 0..<110 {
            world.now += Double(world.pick(10...400)) * 60
            let before = try world.finalNights()
            let earlier = try world.table()
            var moved = false
            let action = world.pick(0...(travel ? 11 : 10))
            switch action {
            case 0, 1, 2, 3: world.log.append("detect"); try await world.detect()
            case 4:
                let span = world.span()
                let entry = try store.add(start: span.start, end: span.end, now: world.now)
                world.typed[entry.id] = span
                world.log.append("type \(span)")
            case 5:
                guard let entry = try store.entries().filter({ $0.status == .complete }).randomElement(using: &world.random) else { continue }
                let span = world.span()
                if entry.origin == .motionDetected { world.corrected.insert(world.night(of: entry.interval!)) }
                try store.update(entry, start: span.start, end: span.end, now: world.now)
                world.typed[entry.id] = span
                world.log.append("edit to \(span)")
            case 6:
                guard let entry = try store.entries().randomElement(using: &world.random) else { continue }
                world.typed[entry.id] = nil
                world.log.append("delete \(entry.originRaw)")
                if entry.origin == .motionDetected { world.corrected.insert(world.night(of: entry.interval!)) }
                try store.delete(entry)
            case 7:
                let day = world.calendar.startOfDay(offsetBy: -world.pick(0...3), from: world.calendar.startOfDay(for: world.now))
                if world.pick(0...1) == 0 { try store.markNoSleep(nightEndingOn: day) } else { try store.unmarkNoSleep(nightEndingOn: day) }
                world.log.append("mark or unmark \(day)")
            case 8: world.log.append("bedtime"); try store.logBedtime(at: world.now)
            case 9: world.log.append("wake-up"); try store.logWakeUp(at: world.now)
            case 10: world.log.append("app use"); try store.logAppUse(at: world.now)
            default:
                let zones = ["America/New_York", "Europe/London", "Asia/Tokyo", "Pacific/Auckland", "America/Los_Angeles"]
                world.calendar.timeZone = TimeZone(identifier: zones.randomElement(using: &world.random)!)!
                world.log.append("travel to \(world.calendar.timeZone.identifier)")
                moved = true
            }

            let story = Comment(rawValue: "seed \(seed), step \(step), \(world.now): " + world.log.suffix(6).joined(separator: " | "))
            let entries = try store.entries()
            let kept = Dictionary(uniqueKeysWithValues: entries.filter { $0.origin == .typed }.map { ($0.id, $0.interval) })
            try #require(kept == world.typed.mapValues(Optional.some), story)
            try #require(entries.filter { $0.status == .open }.count <= 1, story)
            let found = try world.detected()
            try #require(zip(found, found.dropFirst()).allSatisfy { $0.end <= $1.start }, story)
            // Away from home a date can mean a different night, so this holds only without travel.
            if !travel { try #require(found.allSatisfy { !world.corrected.contains(world.night(of: $0)) }, story) }
            if !moved {
                for (night, stretch) in before where try !store.hasFinalDetection(nightEndingOn: night) {
                    let lost = Comment(rawValue: "\(story.rawValue)\nLost \(night) in \(world.calendar.timeZone.identifier)\nBefore\n  \(earlier)\nAfter\n  \(try world.table())")
                    try #require(try await world.isSettled(night, over: stretch), lost)
                }
            }
            if action <= 3 {
                let marks = try store.detectedNoSleepDays()
                try #require(Set(marks).isDisjoint(with: try store.noSleepDays()), story)
                // Every night motion shows is stored, unless something that outranks it replaces it.
                for (night, stretch) in world.nightsMotionShows() where try !store.hasFinalDetection(nightEndingOn: night) {
                    let missing = Comment(rawValue: "\(story.rawValue)\nMissing \(night), \(stretch)\n  \(try world.table())")
                    try #require(try await world.isSettled(night, over: stretch), missing)
                }
                try await world.detect()
                try #require(try world.detected() == found, story)
                try #require(try store.detectedNoSleepDays() == marks, story)
            }
        }
    }

    @Test(arguments: seeds) func nothingIsLostOrDoubledAtHome(seed: Int) async throws {
        try await run(seed: UInt64(seed), from: DateComponents(year: 2026, month: 5, day: 4, hour: 12), travel: false)
    }

    /// The clocks go forward on March 8 and back on November 1.
    @Test(arguments: seeds) func nothingIsLostOrDoubledWhenTheClocksChange(seed: Int) async throws {
        try await run(seed: UInt64(100 + seed), from: DateComponents(year: 2026, month: 3, day: 2, hour: 12), travel: false)
        try await run(seed: UInt64(200 + seed), from: DateComponents(year: 2026, month: 10, day: 26, hour: 12), travel: false)
    }

    @Test(arguments: seeds) func nothingIsLostOrDoubledWhileTravelling(seed: Int) async throws {
        try await run(seed: UInt64(300 + seed), from: DateComponents(year: 2026, month: 5, day: 4, hour: 12), travel: true)
    }
}
