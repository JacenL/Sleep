import Foundation
import HealthKit
import SleepScience

/// Reads sleep analysis from HealthKit. Read permission cannot be queried: an empty result may mean "denied",
/// so callers must always offer manual logging.
@MainActor
final class HealthKitSleepStore: SleepStore {
    enum AccessState: Equatable {
        case unavailable
        /// The permission sheet has not been shown yet.
        case notRequested
        /// The sheet was shown. The user may have allowed or denied reading; the app cannot tell which.
        case requested
    }

    /// How far back the first load reaches. Later loads are incremental through the anchor.
    static let historyDays = 60

    private let store = HKHealthStore()
    private let sleepType = HKCategoryType(.sleepAnalysis)
    private var anchor: HKQueryAnchor?
    private var cacheStart: Date?
    private var cache: [UUID: SleepSample] = [:]
    private var readInProgress: Task<SleepRecords, Error>?
    private var observer: HKObserverQuery?

    /// Called on the main actor after HealthKit reports a change, including in the background.
    var onChange: (@MainActor () async -> Void)?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func accessState() async -> AccessState {
        guard isAvailable else { return .unavailable }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: [sleepType])
        return status == .shouldRequest ? .notRequested : .requested
    }

    func requestAccess() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [], read: [sleepType])
    }

    func records(in interval: DateInterval) async throws -> SleepRecords {
        guard isAvailable else { return SleepRecords() }
        // A dashboard refresh and a request for an older year can overlap
        // while HealthKit is suspended. Each anchor belongs to its own
        // predicate. Finish the matching cache update before widening it.
        while let active = readInProgress { _ = await active.result }
        try Task.checkCancellation()
        let read = Task { @MainActor in
            defer { readInProgress = nil }
            try await refresh(coveringFrom: interval.start)
            let samples = cache.values.filter { $0.interval.intersects(interval) }
            return SleepRecords(samples: samples.sorted { $0.interval.start < $1.interval.start })
        }
        readInProgress = read
        return try await read.value
    }

    /// Anchored query: the first run loads the window, later runs apply only additions and deletions.
    private func refresh(coveringFrom start: Date) async throws {
        let windowStart = Calendar.current.date(byAdding: .day, value: -Self.historyDays, to: .now) ?? start
        let needed = min(start, windowStart)
        let lowerBound = min(cacheStart ?? needed, needed)
        let previous = lowerBound == cacheStart ? anchor : nil
        let predicate = HKQuery.predicateForSamples(withStart: lowerBound, end: nil)
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)], anchor: previous)
        let result = try await descriptor.result(for: store)
        if previous == nil { cache.removeAll() }
        cacheStart = lowerBound
        for deleted in result.deletedObjects {
            cache[deleted.uuid] = nil
        }
        let ownBundle = Bundle.main.bundleIdentifier
        for sample in result.addedSamples where sample.sourceRevision.source.bundleIdentifier != ownBundle {
            if let mapped = Self.map(sample) { cache[sample.uuid] = mapped }
        }
        anchor = result.newAnchor
    }

    static func map(_ sample: HKCategorySample) -> SleepSample? {
        guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
        let kind: SleepSample.Kind
        switch value {
        case .inBed: kind = .inBed
        case .awake: kind = .awake
        case .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM: kind = .asleep
        @unknown default: return nil
        }
        return SleepSample(start: sample.startDate, end: sample.endDate, kind: kind,
                           source: sample.sourceRevision.source.bundleIdentifier, origin: .healthKit)
    }

    /// Observer query with background delivery, so a night written by another app wakes this one.
    /// Must be called at every launch, before the app finishes launching, for background delivery to work.
    func startObserving() {
        guard isAvailable, observer == nil else { return }
        let query = HKObserverQuery(sampleType: sleepType, predicate: nil) { [weak self] _, completion, error in
            guard error == nil else { completion(); return }
            // HealthKit's escaping completion predates Sendable. Only this task owns
            // the success path and calls it exactly once, after rescheduling.
            nonisolated(unsafe) let finish = completion
            Task { @MainActor in
                defer { finish() }
                await self?.onChange?()
            }
        }
        observer = query
        store.execute(query)
        store.enableBackgroundDelivery(for: sleepType, frequency: .immediate) { _, _ in }
    }
}
