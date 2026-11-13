import Foundation
import Observation
import SleepScience

/// State for the M2 data screen: every source merged, plus the controls for recording sleep by hand.
@Observable
@MainActor
final class SleepDataViewModel {
    struct EpisodeRow: Identifiable, Equatable {
        let id: Date
        let interval: DateInterval
        let asleep: TimeInterval
        let isNap: Bool
        let isEstimated: Bool
        let originText: String
    }

    struct DayRow: Identifiable, Equatable {
        var id: Date { day }
        let day: Date
        let episodes: [EpisodeRow]
        let noSleepMarked: Bool
        let total: TimeInterval
    }

    /// Days shown, newest first.
    static let dayCount = 14

    private let env: AppEnvironment
    private let calendar: Calendar
    private let healthAccessOverride: HealthKitSleepStore.AccessState?

    private(set) var days: [DayRow] = []
    private(set) var entries: [SleepEntry] = []
    private(set) var suggestions: [MotionSuggestion] = []
    private(set) var needsReview: [SleepEntry] = []
    private(set) var openBedtime: Date?
    private(set) var healthAccess: HealthKitSleepStore.AccessState = .unavailable
    private(set) var motionAuthorization: MotionAuthorization = .notDetermined
    private(set) var motionAvailable = false
    private(set) var hasLoaded = false
    var motionSuggestionsEnabled = false {
        didSet {
            guard hasLoaded, oldValue != motionSuggestionsEnabled else { return }
            env.settings().motionSuggestionsEnabled = motionSuggestionsEnabled
            Task { await load() }
        }
    }
    var errorMessage: String?

    init(env: AppEnvironment, calendar: Calendar = .current,
         healthAccessOverride: HealthKitSleepStore.AccessState? = nil) {
        self.env = env
        self.calendar = calendar
        self.healthAccessOverride = healthAccessOverride
    }

    var isEmpty: Bool { days.allSatisfy { $0.episodes.isEmpty && !$0.noSleepMarked } && entries.isEmpty }
    var lastNight: Date { calendar.startOfDay(for: .now) }
    var lastNightMarkedNoSleep: Bool { days.first { $0.day == lastNight }?.noSleepMarked ?? false }

    func load(now: Date = .now) async {
        do {
            let manual = env.manual
            try manual.reviewStaleOpenEntries(now: now)
            if let healthAccessOverride {
                healthAccess = healthAccessOverride
            } else {
                healthAccess = await env.healthKit?.accessState() ?? .unavailable
            }
            motionAvailable = env.motion.isAvailable
            motionSuggestionsEnabled = env.settings().motionSuggestionsEnabled

            let history = try await env.combined.history(days: Self.dayCount, endingAt: now, calendar: calendar)
            if motionSuggestionsEnabled {
                try await MotionSuggestionService(provider: env.motion, manualStore: manual)
                    .refresh(days: history.days, now: now, calendar: calendar)
            }
            motionAuthorization = env.motion.authorization

            days = history.days.reversed().map(dayRow)
            entries = try manual.entries().filter { $0.status != .needsReview }
            needsReview = try manual.entriesNeedingReview()
            suggestions = try manual.pendingSuggestions()
            openBedtime = try manual.openEntry()?.start
            hasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func dayRow(_ day: SleepDay) -> DayRow {
        DayRow(day: day.day,
               episodes: day.episodes.map { episode in
                   EpisodeRow(id: episode.start, interval: episode.span, asleep: episode.asleepDuration,
                              isNap: day.naps.contains(episode), isEstimated: episode.quality == .estimated,
                              originText: Self.originText(episode.origins))
               },
               noSleepMarked: day.noSleepMarked, total: day.totalSleep)
    }

    static func originText(_ origins: Set<SleepSample.Origin>) -> String {
        origins.sorted { $0.rawValue < $1.rawValue }.map { origin in
            switch origin {
            case .healthKit: "Health"
            case .automation: "Logged by automation · time in bed"
            case .motionConfirmed: "Confirmed from phone motion · time in bed"
            case .typed: "Entered by you"
            }
        }.joined(separator: " + ")
    }

    // MARK: Actions

    private func perform(_ action: () throws -> Void) async {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    func requestHealthAccess() async {
        do {
            try await env.healthKit?.requestAccess()
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    func toggleTracking() async {
        await perform {
            if openBedtime == nil {
                try env.manual.logBedtime(at: .now)
            } else {
                try env.manual.logWakeUp(at: .now)
            }
        }
    }

    func save(_ entry: SleepEntry?, start: Date, end: Date) async {
        await perform {
            if let entry {
                try env.manual.update(entry, start: start, end: end)
            } else {
                try env.manual.add(start: start, end: end)
            }
        }
    }

    func delete(_ entry: SleepEntry) async {
        await perform { try env.manual.delete(entry) }
    }

    func setNoSleep(_ marked: Bool, nightEndingOn day: Date) async {
        await perform {
            if marked {
                try env.manual.markNoSleep(nightEndingOn: day)
            } else {
                try env.manual.unmarkNoSleep(nightEndingOn: day)
            }
        }
    }

    func confirm(_ suggestion: MotionSuggestion) async {
        await perform { try env.manual.confirm(suggestion) }
    }

    func adjust(_ suggestion: MotionSuggestion, start: Date, end: Date) async {
        await perform { try env.manual.adjust(suggestion, start: start, end: end) }
    }

    func rejectAsNoSleep(_ suggestion: MotionSuggestion) async {
        await perform { try env.manual.rejectAsNoSleep(suggestion) }
    }
}
