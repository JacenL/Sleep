import Foundation
import Testing
@testable import SleepScience

/// Opening the app in the morning (SCIENCE.md 3.1). Invented times.
struct MorningNightTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()
    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: h, minute: m))!
    }
    private func still(_ date: Date) -> MotionRecord { MotionRecord(start: date, isStill: true) }
    private func moving(_ date: Date) -> MotionRecord { MotionRecord(start: date, isStill: false) }
    /// Bed 23:00, up 07:00, mid-sleep 03:00.
    private let usual = HabitualSchedule.default

    private func soFar(_ activity: [MotionRecord], opened: Date, schedule: HabitualSchedule? = nil) -> DateInterval? {
        NightDetector.nightSoFar(nightEndingOn: at(9, 0), activity: activity, steps: [], opened: opened,
                                 schedule: schedule ?? usual, calendar: cal)
    }
    /// The smoothing window is cut off at the opening, so the wake can sit up to half a window from where it settles.
    private func matches(_ found: DateInterval?, _ start: Date, _ end: Date) -> Bool {
        guard let found else { return false }
        return found.start == start && abs(found.end.timeIntervalSince(end)) <= DisplayConventions.detectionSmoothingWindow / 2
    }
    private func detect(_ activity: [MotionRecord], now: Date) -> NightDetection {
        NightDetector.detect(nightEndingOn: at(9, 0), activity: activity, steps: [], habitualWake: usual.wake, now: now, calendar: cal)
    }

    @Test func openingRightAfterWakingShowsTheNight() {
        let night = [moving(at(8, 8)), still(at(8, 22, 15)), moving(at(9, 6, 20))]
        #expect(detect(night, now: at(9, 6, 22)) == .undecided)
        #expect(matches(soFar(night, opened: at(9, 6, 22)), at(8, 22, 15), at(9, 6, 20)))
        // The ordinary rule reaches the same night once movement has confirmed it.
        #expect(detect(night, now: at(9, 6, 35)) == .night(DateInterval(start: at(8, 22, 15), end: at(9, 6, 20))))
    }

    /// Reading in bed with the phone on a stand: it never moved, and the person is up all the same.
    @Test func aPhoneThatNeverMovedEndsTheNightAtTheOpening() {
        #expect(soFar([moving(at(8, 8)), still(at(8, 22, 15))], opened: at(9, 6, 30)) == DateInterval(start: at(8, 22, 15), end: at(9, 6, 30)))
    }

    /// The last look at the phone before bed must not turn a still evening into a night.
    @Test func openingBeforeTheUsualMidSleepSaysNothing() {
        let evening = [moving(at(8, 8)), still(at(8, 20, 10)), moving(at(9, 1, 35))]
        #expect(soFar(evening, opened: at(9, 1, 40)) == nil)
        let earlyNight = [moving(at(8, 8)), still(at(8, 22, 15)), moving(at(9, 2, 50))]
        #expect(soFar(earlyNight, opened: at(9, 2, 55)) == nil)
        #expect(soFar(earlyNight, opened: at(9, 3, 5)) != nil)
    }

    /// Up all night beside a still phone, then a look at the app before finally going to bed.
    @Test func aStretchAsShortAsANapIsNotANight() {
        #expect(soFar([moving(at(8, 8)), still(at(9, 1, 45)), moving(at(9, 4, 40))], opened: at(9, 4, 42)) == nil)
    }

    @Test func fallingBackAsleepReplacesTheShorterNight() {
        let woke = [moving(at(8, 8)), still(at(8, 22, 15)), moving(at(9, 5, 0))]
        #expect(matches(soFar(woke, opened: at(9, 5, 2)), at(8, 22, 15), at(9, 5)))
        // Down again within a quarter of an hour, so it is one night.
        let slept = woke + [still(at(9, 5, 10)), moving(at(9, 6, 35))]
        #expect(matches(soFar(slept, opened: at(9, 6, 37)), at(8, 22, 15), at(9, 6, 35)))
    }

    @Test func aLateSleeperIsJudgedByTheirOwnMidSleep() {
        let late = HabitualSchedule(onset: ClockTime(hour: 4, minute: 0), wake: ClockTime(hour: 12, minute: 0),
                                    midSleep: ClockTime(hour: 8, minute: 0), daysUsed: 14)
        let stillEvening = [moving(at(8, 8)), still(at(8, 22, 15)), moving(at(9, 3, 50))]
        #expect(soFar(stillEvening, opened: at(9, 3, 52)) != nil)
        #expect(soFar(stillEvening, opened: at(9, 3, 52), schedule: late) == nil)
    }

    @Test func nothingIsClaimedOutsideTheWindowOrWithoutHistory() {
        let night = [moving(at(8, 8)), still(at(8, 22, 15)), moving(at(9, 6, 20))]
        #expect(soFar(night, opened: at(9, 14)) == nil)
        #expect(soFar(night, opened: at(8, 17)) == nil)
        #expect(soFar([], opened: at(9, 6, 22)) == nil)
    }
}
