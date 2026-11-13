import CoreMotion
import Foundation
import SleepScience

/// The phone's stored motion history. iOS keeps about seven days of it (CMMotionActivityManager).
@MainActor
protocol MotionHistoryProvider: AnyObject {
    var isAvailable: Bool { get }
    var authorization: MotionAuthorization { get }
    /// Records overlapping `from`…`to`, sorted by start. The first may start before `from`. Asking for the first
    /// time shows the Motion & Fitness permission prompt.
    func records(from: Date, to: Date) async throws -> [MotionRecord]
}

enum MotionAuthorization: Equatable { case notDetermined, authorized, denied, restricted }

@MainActor
final class CoreMotionHistoryProvider: MotionHistoryProvider {
    private let manager = CMMotionActivityManager()

    var isAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }

    var authorization: MotionAuthorization {
        switch CMMotionActivityManager.authorizationStatus() {
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        default: .notDetermined
        }
    }

    func records(from: Date, to: Date) async throws -> [MotionRecord] {
        guard isAvailable else { return [] }
        let records: [MotionRecord] = try await withCheckedThrowingContinuation { continuation in
            manager.queryActivityStarting(from: from, to: to, to: .main) { activities, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    // The agreed convention: stationary, or no estimate (phone off), counts as still (SCIENCE.md 3.1).
                    continuation.resume(returning: (activities ?? []).map {
                        MotionRecord(start: $0.startDate, isStill: $0.stationary || $0.unknown)
                    })
                }
            }
        }
        return records.sorted { $0.start < $1.start }
    }
}

/// A scripted motion history for previews, tests and the simulator, which has no motion hardware.
@MainActor
final class FakeMotionHistoryProvider: MotionHistoryProvider {
    var isAvailable = true
    var authorization = MotionAuthorization.authorized
    var history: [MotionRecord]

    init(history: [MotionRecord] = []) {
        self.history = history
    }

    func records(from: Date, to: Date) async throws -> [MotionRecord] {
        history.filter { $0.start < to }
    }
}

/// Turns motion history into pending suggestions for recent nights that have no night data.
@MainActor
struct MotionSuggestionService {
    let provider: any MotionHistoryProvider
    let manualStore: ManualSleepStore

    /// Days of motion history iOS keeps.
    static let historyDays = 7

    func refresh(days: [SleepDay], now: Date, calendar: Calendar) async throws {
        let nightsWithData = Set(days.filter(\.hasNightData).map(\.day))
        try manualStore.withdrawSuggestions(forNightsWithData: nightsWithData)
        guard provider.isAvailable, provider.authorization != .denied, provider.authorization != .restricted,
              let from = calendar.date(byAdding: .day, value: -Self.historyDays, to: now) else { return }

        let records = try await provider.records(from: from, to: now)
        let today = calendar.startOfDay(for: now)
        for offset in 0..<Self.historyDays {
            guard let night = calendar.date(byAdding: .day, value: -offset, to: today),
                  !nightsWithData.contains(night),
                  let suggestion = NightSuggester.suggestion(forNightEndingOn: night, records: records, now: now,
                                                             calendar: calendar)
            else { continue }
            try manualStore.storeSuggestion(suggestion)
        }
    }
}
