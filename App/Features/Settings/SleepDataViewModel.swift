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
        let noSleepDetected: Bool
        let total: TimeInterval
    }

    /// Days shown, newest first.
    static let dayCount = 14

    let env: AppEnvironment
    private let calendar: Calendar
    private let healthAccessOverride: HealthKitSleepStore.AccessState?

    private(set) var days: [DayRow] = []
    private(set) var entries: [SleepEntry] = []
    /// The bedtime that "I'm awake" would end. Motion may already have used it for a night still being decided.
    private(set) var openBedtime: Date?
    private(set) var healthAccess: HealthKitSleepStore.AccessState = .unavailable
    private(set) var motionAuthorization: MotionAuthorization = .notDetermined
    private(set) var motionAvailable = false
    private(set) var lastDetectionRun: Date?
    private(set) var hasLoaded = false
    /// The user's fall-asleep allowance in minutes (SCIENCE.md 3.1).
    var fallAsleepMinutes = 0 {
        didSet {
            guard hasLoaded, oldValue != fallAsleepMinutes else { return }
            let settings = env.settings()
            guard settings.fallAsleepMinutes != fallAsleepMinutes else { return }
            settings.fallAsleepMinutes = fallAsleepMinutes
            saveForecastSettings(reloadHistory: true)
        }
    }
    var sleepNeed = DisplayConventions.defaultSleepNeedHours {
        didSet {
            guard hasLoaded, oldValue != sleepNeed else { return }
            let settings = env.settings()
            guard settings.sleepNeedHours != sleepNeed else { return }
            settings.sleepNeedHours = sleepNeed
            saveForecastSettings(reloadHistory: false)
        }
    }

    private func saveForecastSettings(reloadHistory: Bool) {
        do {
            try env.container.mainContext.save()
            NotificationCenter.default.post(name: .sleepDataChanged, object: self)
            Task {
                if reloadHistory { await load() }
                await env.refreshReminders()
            }
        } catch { errorMessage = error.localizedDescription }
    }
    var errorMessage: String?
    private(set) var requestingAccess = false

    init(env: AppEnvironment, calendar: Calendar = .current,
         healthAccessOverride: HealthKitSleepStore.AccessState? = nil) {
        self.env = env
        self.calendar = calendar
        self.healthAccessOverride = healthAccessOverride
    }

    var isEmpty: Bool { days.allSatisfy { $0.episodes.isEmpty && !$0.noSleepMarked } && entries.isEmpty }
    var lastNight: Date { calendar.startOfDay(for: .now) }
    var lastNightMarkedNoSleep: Bool { days.first { $0.day == lastNight }?.noSleepMarked ?? false }

    /// Detection runs on every load, so opening the screen resolves the past week with nothing to confirm.
    func load(now: Date = .now) async {
        do {
            let manual = env.manual
            try await env.runDetection(now: now, calendar: calendar)
            if let healthAccessOverride {
                healthAccess = healthAccessOverride
            } else {
                healthAccess = await env.healthKit?.accessState() ?? .unavailable
            }
            let settings = env.settings()
            sleepNeed = settings.sleepNeedHours
            motionAvailable = env.motion.isAvailable
            motionAuthorization = env.motion.authorization
            lastDetectionRun = settings.lastDetectionRun
            fallAsleepMinutes = settings.fallAsleepMinutes

            let history = try await env.combined.history(days: Self.dayCount, endingAt: now, calendar: calendar,
                                                         fallAsleepAllowance: Double(settings.fallAsleepMinutes) * 60)
            days = history.days.reversed().map(dayRow)
            entries = try manual.entries()
            openBedtime = try manual.bedtimeAwaitingWake(at: now)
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
               noSleepMarked: day.noSleepMarked, noSleepDetected: day.noSleepDetected, total: day.totalSleep)
    }

    static func originText(_ origins: Set<SleepSample.Origin>) -> String {
        origins.sorted { $0.rawValue < $1.rawValue }.map { origin in
            switch origin {
            case .healthKit: "Health"
            case .automation: "Logged by automation · time in bed"
            case .motionDetected: "Detected from phone motion · time in bed"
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
        await env.refreshReminders()
    }

    func requestMotionAccess() async {
        guard !requestingAccess else { return }
        requestingAccess = true
        defer {
            requestingAccess = false
            NotificationCenter.default.post(name: .sleepDataChanged, object: self)
        }
        do {
            try await env.motion.requestAccess(now: .now)
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    func requestHealthAccess() async {
        guard !requestingAccess else { return }
        requestingAccess = true
        defer {
            requestingAccess = false
            NotificationCenter.default.post(name: .sleepDataChanged, object: self)
        }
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
}
