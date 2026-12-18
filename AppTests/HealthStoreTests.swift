import Foundation
import HealthKit
import SleepScience
import Testing
@testable import Sleep

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private func sample(_ value: HKCategoryValueSleepAnalysis, _ start: Date, _ end: Date) -> HKCategorySample {
    HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: value.rawValue, start: start, end: end)
}

private func night(_ month: Int, _ day: Int) -> HKCategorySample {
    sample(.asleepCore, date(month, day, 1), date(month, day, 8))
}

/// Health's answers in order, and what it was asked.
@MainActor
private final class HealthScript {
    var answers: [Result<HealthKitSleepStore.Changes, any Error>]
    var asked: [(from: Date, anchor: HKQueryAnchor?)] = []
    private var reading = 0
    private(set) var mostAtOnce = 0

    init(_ answers: [Result<HealthKitSleepStore.Changes, any Error>]) { self.answers = answers }

    func store(ownBundle: String? = "this.app") -> HealthKitSleepStore {
        HealthKitSleepStore(isAvailable: true, ownBundle: ownBundle) { [self] from, anchor in
            asked.append((from, anchor))
            reading += 1
            mostAtOnce = max(mostAtOnce, reading)
            defer { reading -= 1 }
            await Task.yield()
            return try answers.removeFirst().get()
        }
    }
}

@MainActor
struct HealthStoreTests {
    private let may = DateInterval(start: date(5, 1, 0), end: date(6, 1, 0))
    private struct Unreachable: Error {}

    private func changes(_ added: [HKCategorySample], deleted: [UUID] = [], anchor: Int) -> Result<HealthKitSleepStore.Changes, any Error> {
        .success(.init(added: added, deleted: deleted, anchor: HKQueryAnchor(fromValue: anchor)))
    }

    @Test func everyKindOfHealthSampleIsRead() throws {
        let wanted: [(HKCategoryValueSleepAnalysis, SleepSample.Kind)] = [
            (.inBed, .inBed), (.awake, .awake), (.asleepUnspecified, .asleep), (.asleepCore, .asleep),
            (.asleepDeep, .asleep), (.asleepREM, .asleep),
        ]
        for (value, kind) in wanted {
            let mapped = try #require(HealthKitSleepStore.map(sample(value, date(5, 2, 1), date(5, 2, 8))))
            #expect(mapped.kind == kind)
            #expect(mapped.origin == .healthKit)
            #expect(mapped.interval == DateInterval(start: date(5, 2, 1), end: date(5, 2, 8)))
        }
    }

    @Test func laterReadsApplyOnlyWhatChanged() async throws {
        let first = night(5, 2), second = night(5, 3), third = night(5, 4)
        let health = HealthScript([changes([first, second], anchor: 1), changes([third], deleted: [first.uuid], anchor: 2), changes([], anchor: 3)])
        let store = health.store()
        #expect(try await store.records(in: may).samples.map(\.interval.start) == [date(5, 2, 1), date(5, 3, 1)])
        #expect(try await store.records(in: may).samples.map(\.interval.start) == [date(5, 3, 1), date(5, 4, 1)])
        #expect(try await store.records(in: may).samples.count == 2)
        #expect(health.asked[0].anchor == nil)
        #expect(health.asked[1].anchor == HKQueryAnchor(fromValue: 1))
        #expect(health.asked[2].anchor == HKQueryAnchor(fromValue: 2))
    }

    @Test func onlyTheRequestedRangeIsReturned() async throws {
        let health = HealthScript([changes([night(5, 2), night(5, 9)], anchor: 1)])
        let range = DateInterval(start: date(5, 8, 12), end: date(5, 9, 12))
        #expect(try await health.store().records(in: range).samples.map(\.interval.start) == [date(5, 9, 1)])
    }

    @Test func theAppsOwnEntriesAreNotReadBack() async throws {
        let own = night(5, 2)
        let health = HealthScript([changes([own], anchor: 1)])
        #expect(try await health.store(ownBundle: own.sourceRevision.source.bundleIdentifier).records(in: may).samples.isEmpty)
    }

    @Test func anOlderRangeIsReadFromTheStartAndReplacesTheCache() async throws {
        let health = HealthScript([changes([night(5, 2)], anchor: 1), changes([night(5, 2), night(1, 2)], anchor: 2), changes([], anchor: 3)])
        let store = health.store()
        _ = try await store.records(in: may)
        let year = DateInterval(start: Calendar.current.date(byAdding: .year, value: -3, to: .now)!, end: date(6, 1, 0))
        _ = try await store.records(in: year)
        #expect(health.asked[1].anchor == nil)
        #expect(health.asked[1].from == year.start)
        // The shorter range then keeps using the longer cache instead of starting over.
        #expect(try await store.records(in: may).samples.count == 1)
        #expect(health.asked[2].from == year.start)
        #expect(health.asked[2].anchor == HKQueryAnchor(fromValue: 2))
    }

    @Test func aFailedReadLosesNothing() async throws {
        let health = HealthScript([changes([night(5, 2)], anchor: 1), .failure(Unreachable()), changes([night(5, 3)], anchor: 2)])
        let store = health.store()
        _ = try await store.records(in: may)
        await #expect(throws: Unreachable.self) { try await store.records(in: may) }
        #expect(try await store.records(in: may).samples.count == 2)
        #expect(health.asked[2].anchor == HKQueryAnchor(fromValue: 1))
    }

    @Test func accessAllowedLaterStillFindsEarlierNights() async throws {
        // Denied access looks the same as an empty Health: no samples, but a new anchor.
        let health = HealthScript([changes([], anchor: 5), changes([night(5, 2)], anchor: 6)])
        let store = health.store()
        #expect(try await store.records(in: may).samples.isEmpty)
        #expect(try await store.records(in: may).samples.count == 1)
        #expect(health.asked[1].anchor == nil)
    }

    @Test func overlappingReadsTakeTurns() async throws {
        let health = HealthScript([changes([night(5, 2)], anchor: 1), changes([], anchor: 2), changes([], anchor: 3)])
        let store = health.store()
        async let a = store.records(in: may)
        async let b = store.records(in: may)
        async let c = store.records(in: may)
        let counts = try await [a, b, c].map(\.samples.count)
        #expect(counts == [1, 1, 1])
        #expect(health.mostAtOnce == 1)
    }

    @Test func aDeviceWithoutHealthIsEmptyAndNeverAsked() async throws {
        let store = HealthKitSleepStore(isAvailable: false) { _, _ in
            Issue.record("Health was asked")
            throw Unreachable()
        }
        #expect(try await store.records(in: may) == SleepRecords())
        #expect(await store.accessState() == .unavailable)
    }
}
