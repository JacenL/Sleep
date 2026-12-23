import Foundation
import Testing
@testable import SleepScience

/// Prompts should land where a rating is worth giving: awake, spread out, and where the two
/// candidate body clocks disagree. SCIENCE.md 7.1.
///
/// The routine here is invented, as every fixture in this repository is.
@Suite struct CheckInPlanTests {
    let clock = TestClock(timeZone: "America/New_York")
    /// An invented late sleeper: 02:10 to 10:50, which makes the two candidates disagree.
    static let onset = ClockTime(hour: 2, minute: 10)
    static let wakeTime = ClockTime(hour: 10, minute: 50)
    static let nightHours = 8.0

    func routine(days: Int = 11, on day: Date) -> [DateInterval] {
        (1...days).reversed().compactMap { back in
            let earlier = clock.adding(days: -back, to: day)
            guard let wake = Self.wakeTime.on(day: earlier, in: clock.calendar) else { return nil }
            return DateInterval(start: wake.addingTimeInterval(-Self.nightHours * 3600), end: wake)
        }
    }

    func waking(on day: Date) -> DateInterval {
        let wake = Self.wakeTime.on(day: day, in: clock.calendar)!
        return DateInterval(start: wake, end: wake.addingTimeInterval((24 - Self.nightHours) * 3600))
    }

    var schedule: HabitualSchedule {
        HabitualSchedule(onset: Self.onset, wake: Self.wakeTime, midSleep: ClockTime(hour: 6, minute: 30),
                         daysUsed: 11, observedHours: Self.nightHours)
    }

    @Test func aRatedAnswerGivesTwoCandidatesToTellApart() {
        let two = CheckInPlan.candidates(circadianType: .evening, schedule: schedule)
        #expect(two.count == 2)
        // The rated answer drops the 12 h term; the observed one keeps the published model.
        #expect(two[0].parameters.ultradianAmplitude == 0)
        #expect(two[1].parameters.ultradianAmplitude != 0)
        #expect(abs(two[0].acrophaseHours - IngreCircadianType.evening.phaseHours) < 1e-9)
        // For a late routine the two disagree by hours, which is the whole reason to ask.
        #expect(abs(two[1].acrophaseHours - two[0].acrophaseHours) > 2)
        // Without an answer there is nothing to tell apart.
        #expect(CheckInPlan.candidates(circadianType: nil, schedule: schedule).count == 1)
    }

    @Test func promptsAreAwakeSpacedAndClearOfWakingAndBedtime() {
        let day = clock.day(2031, 6, 10)
        let window = waking(on: day)
        let times = CheckInPlan.times(waking: window,
                                      candidates: CheckInPlan.candidates(circadianType: .evening, schedule: schedule),
                                      sleep: routine(on: day), sleepNeedHours: 8, count: 3, calendar: clock.calendar)
        #expect(times.count == 3)
        #expect(times == times.sorted())
        for time in times {
            #expect(time >= window.start.addingTimeInterval(CheckInPlan.settleAfterWake))
            #expect(time <= window.end.addingTimeInterval(-CheckInPlan.stopBeforeBed))
        }
        for (earlier, later) in zip(times, times.dropFirst()) {
            #expect(later.timeIntervalSince(earlier) >= CheckInPlan.minimumGap)
        }
    }

    /// The point of the exercise: the chosen times must separate the candidates better than
    /// times picked for convenience, such as evenly spaced ones.
    @Test func theChosenTimesSeparateTheCandidates() {
        let day = clock.day(2031, 6, 10)
        let window = waking(on: day)
        let sleep = routine(on: day)
        let candidates = CheckInPlan.candidates(circadianType: .evening, schedule: schedule)
        let chosen = CheckInPlan.times(waking: window, candidates: candidates, sleep: sleep,
                                       sleepNeedHours: 8, count: 3, calendar: clock.calendar)
        let evenly = CheckInPlan.times(waking: window, candidates: [candidates[0]], sleep: sleep,
                                       sleepNeedHours: 8, count: 3, calendar: clock.calendar)

        func spread(_ times: [Date]) -> Double {
            times.reduce(0.0) { total, time in
                let values = candidates.map { candidate -> Double in
                    let model = ThreeProcessModel(parameters: candidate.parameters)
                    let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8,
                                               acrophaseHours: candidate.acrophaseHours, calendar: clock.calendar)
                    return model.predict(input, from: time, to: time, step: 60).first?.alertness ?? 0
                }
                return total + ((values.max() ?? 0) - (values.min() ?? 0))
            }
        }
        #expect(spread(chosen) > spread(evenly))
        // And the disagreement at each chosen time is worth a rating at all.
        #expect(spread(chosen) / 3 > 0.5)
    }

    /// One candidate means nothing to tell apart, so the prompts simply cover the day.
    @Test func withoutARatedAnswerThePromptsSpreadOut() {
        let day = clock.day(2031, 6, 10)
        let window = waking(on: day)
        let times = CheckInPlan.times(waking: window,
                                      candidates: CheckInPlan.candidates(circadianType: nil, schedule: schedule),
                                      sleep: routine(on: day), sleepNeedHours: 8, count: 3, calendar: clock.calendar)
        #expect(times.count == 3)
        #expect(times.first!.timeIntervalSince(window.start) >= CheckInPlan.settleAfterWake)
        #expect(window.end.timeIntervalSince(times.last!) >= CheckInPlan.stopBeforeBed)
        #expect(times[1].timeIntervalSince(times[0]) >= CheckInPlan.minimumGap)
    }

    @Test func noPromptsWhenThereIsNoRoomOrNoneWanted() {
        let day = clock.day(2031, 6, 10)
        let window = waking(on: day)
        let candidates = CheckInPlan.candidates(circadianType: .evening, schedule: schedule)
        #expect(CheckInPlan.times(waking: window, candidates: candidates, sleep: routine(on: day),
                                  sleepNeedHours: 8, count: 0, calendar: clock.calendar).isEmpty)
        // A waking day shorter than the two buffers leaves nowhere to ask.
        let brief = DateInterval(start: window.start, duration: CheckInPlan.settleAfterWake)
        #expect(CheckInPlan.times(waking: brief, candidates: candidates, sleep: routine(on: day),
                                  sleepNeedHours: 8, count: 3, calendar: clock.calendar).isEmpty)
    }

    /// More than four a day is nagging, whatever is asked for.
    @Test func theDailyCountIsCapped() {
        let day = clock.day(2031, 6, 10)
        let times = CheckInPlan.times(waking: waking(on: day),
                                      candidates: CheckInPlan.candidates(circadianType: .evening, schedule: schedule),
                                      sleep: routine(on: day), sleepNeedHours: 8, count: 99, calendar: clock.calendar)
        #expect(times.count <= CheckInPlan.maximumPerDay)
    }
}
