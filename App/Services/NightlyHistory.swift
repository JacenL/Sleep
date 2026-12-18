import Foundation
import Observation
import SleepScience

/// The evening-to-morning portion of a wake date. An absent observation
/// stays absent even when a nap was logged later that day.
struct NightSummary: Identifiable, Sendable {
    let day: SleepDay
    var id: Date { day.day }
    var duration: TimeInterval? {
        day.hasNightData ? day.mainSleep.reduce(0) { $0 + $1.asleepDuration } : nil
    }
    var napDuration: TimeInterval { day.naps.reduce(0) { $0 + $1.asleepDuration } }
    var firstBed: Date? { day.mainSleep.map(\.start).min() }
    var lastWake: Date? { day.mainSleep.map(\.end).max() }
    var estimated: Bool { day.noSleepDetected || day.mainSleep.contains { $0.quality == .estimated } }
    var status: String {
        if day.noSleepDetected { return "Estimated zero" }
        if day.noSleepMarked { return "Logged zero" }
        if !day.hasNightData { return day.naps.isEmpty ? "Missing" : "Nap only" }
        return estimated ? "Estimated" : "Recorded"
    }
    var source: String {
        if day.noSleepDetected { return "Phone motion" }
        if day.noSleepMarked { return "Manual" }
        return Self.sources(day.mainSleep)
    }

    static func sources(_ episodes: [SleepEpisode]) -> String {
        let origins = Set(episodes.flatMap(\.origins))
        return SleepSample.Origin.allCases.filter { origins.contains($0) }.map {
            switch $0 {
            case .typed: "Manual"
            case .motionDetected: "Phone motion"
            case .automation: "Bedtime log"
            case .healthKit: "Health"
            }
        }.joined(separator: " + ")
    }
}

/// One immutable set of rows drives the graph, the log and the exported spreadsheet.
struct NightlyReport: Sendable {
    let nights: [NightSummary]
    let calendar: Calendar
    let allowanceMinutes: Int
    let incomplete: Bool
    let count: Int
    let average: TimeInterval?
    let estimatedCount: Int

    init(days: [SleepDay], calendar: Calendar, allowanceMinutes: Int, incomplete: Bool = false) {
        self.calendar = calendar
        self.allowanceMinutes = allowanceMinutes
        self.incomplete = incomplete
        nights = days.map(NightSummary.init)
        let values = nights.compactMap(\.duration)
        count = values.count
        average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        estimatedCount = nights.count(where: \.estimated)
    }

    var hasRecords: Bool { nights.contains { $0.day.hasData } }

    func csv() -> ExportFile {
        let local = calendar.timeZone
        let stamp = ISO8601DateFormatter()
        stamp.timeZone = local
        let date = ISO8601DateFormatter()
        date.timeZone = local
        date.formatOptions = [.withFullDate]
        let locale = Locale(identifier: "en_US_POSIX")
        func minutes(_ seconds: TimeInterval?) -> String {
            seconds.map { String(Int(($0 / 60).rounded())) } ?? ""
        }
        let rows: [[String]] = nights.map { night in
            let day = night.day
            let hours = night.duration.map { String(format: "%.4f", locale: locale, $0 / 3600) } ?? ""
            let total = day.hasNightData ? minutes(day.totalSleep) : ""
            return [date.string(from: day.day), night.status, hours, minutes(night.duration),
                    night.firstBed.map(stamp.string) ?? "", night.lastWake.map(stamp.string) ?? "",
                    night.source, String(day.mainSleep.count), day.hasData ? minutes(night.napDuration) : "",
                    NightSummary.sources(day.naps), total, local.identifier, String(allowanceMinutes),
                    incomplete ? "partial" : "no_read_error"]
        }
        let start = rows.first?.first ?? ""
        let end = rows.last?.first ?? ""
        return ExportFile(name: "sleep-nights-\(start)-\(end).csv",
            header: ["wake_date", "night_status", "night_hours", "night_minutes", "first_bed", "last_wake",
                     "night_source", "night_episodes", "nap_minutes", "nap_source", "total_minutes",
                     "time_zone", "allowance_minutes", "source_read_status"], rows: rows)
    }
}

@MainActor @Observable
final class NightlyHistory {
    enum Period: String, CaseIterable { case week = "7D", month = "30D", quarter = "90D", year = "1Y", custom = "Custom" }
    private let environment: AppEnvironment
    let calendar: Calendar
    var period: Period = .month
    var from: Date
    var through: Date
    private(set) var report: NightlyReport?
    private(set) var loading = false
    private(set) var revision = 0

    init(environment: AppEnvironment, now: Date = .now, calendar: Calendar = .current) {
        self.environment = environment
        self.calendar = calendar
        from = calendar.startOfDay(offsetBy: -29, from: now)
        through = calendar.startOfDay(for: now)
    }

    func range(now: Date) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: now)
        let start: Date
        switch period {
        case .week: start = calendar.startOfDay(offsetBy: -6, from: today)
        case .month: start = calendar.startOfDay(offsetBy: -29, from: today)
        case .quarter: start = calendar.startOfDay(offsetBy: -89, from: today)
        case .year:
            let yearAgo = calendar.date(byAdding: .year, value: -1, to: today)!
            start = calendar.startOfDay(offsetBy: 1, from: yearAgo)
        case .custom:
            let end = min(today, calendar.startOfDay(for: through))
            return min(end, calendar.startOfDay(for: from))...end
        }
        return start...today
    }

    func load(now: Date = .now) async {
        revision += 1
        let request = revision
        let bounds = range(now: now)
        let calendar = calendar
        let allowance = environment.settings().fallAsleepMinutes
        // A brief awakening can straddle midnight. Read far enough past
        // the cutoff to merge both fragments before assigning the wake date.
        let midnight = calendar.startOfDay(offsetBy: 1, from: bounds.upperBound)
        let end = min(now, midnight.addingTimeInterval(DisplayConventions.fragmentJoinGap))
        let start = calendar.startOfDay(offsetBy: -1, from: bounds.lowerBound)
        loading = true
        defer { if request == revision { loading = false } }
        let result = await environment.combined.readSources(in: DateInterval(start: start, end: end))
        guard request == revision, !Task.isCancelled else { return }
        let next = await Task.detached(priority: .userInitiated) {
            let history = SleepHistoryView(records: result.records, firstDay: bounds.lowerBound, lastDay: bounds.upperBound,
                                           calendar: calendar, fallAsleepAllowance: Double(allowance) * 60)
            return NightlyReport(days: history.days, calendar: calendar,
                                 allowanceMinutes: allowance, incomplete: result.incomplete)
        }.value
        guard request == revision, !Task.isCancelled, bounds == range(now: now) else { return }
        report = next
    }
}
