import CoreTransferable
import Foundation
import SwiftData

/// One CSV, built in memory and handed to the share sheet. Nothing is written to disk by the app.
struct ExportFile: Transferable, Identifiable, Sendable, Equatable {
    let name: String
    let text: String
    let rows: Int
    /// The same cells for a preview, and for pasting into an open spreadsheet.
    let table: [[String]]
    var id: String { name }

    init(name: String, header: [String], rows: [[String]]) {
        self.name = name
        self.rows = rows.count
        table = [header] + rows
        text = ([header] + rows).map { $0.map(Self.field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Tab-separated. Spreadsheet apps split this into cells on paste.
    var pasteboardText: String {
        table.map { $0.map { $0.replacing(/[\t\r\n]/, with: " ") }.joined(separator: "\t") }.joined(separator: "\n")
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName { $0.name }
    }

    /// RFC 4180 quoting.
    static func field(_ value: String) -> String {
        guard value.contains(where: { ",\"\r\n".contains($0) || $0.isNewline }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension AppEnvironment {
    /// Everything the app itself stores. Health records stay in Health, which has its own export.
    func exportFiles(now: Date = .now, calendar: Calendar = .current) throws -> [ExportFile] {
        let context = container.mainContext
        func stamp(_ date: Date?, _ zone: TimeZone) -> String {
            guard let date else { return "" }
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = zone
            return formatter.string(from: date)
        }
        func number(_ value: Double?) -> String { value.map { String($0) } ?? "" }
        func key(_ year: Int, _ month: Int, _ day: Int) -> String {
            String(format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"), year, month, day)
        }
        func key(_ date: Date, _ calendar: Calendar) -> String {
            let night = NightKey(date, calendar: calendar)
            return key(night.year, night.month, night.day)
        }

        // Keep recorded intervals as stored. The fall-asleep allowance is a setting, not an edit to them.
        let local = calendar.timeZone
        let entries = try context.fetch(FetchDescriptor<SleepEntry>(sortBy: [SortDescriptor(\.start)])).map { entry in
            (entry.end ?? entry.start, ["interval", key(entry.end ?? entry.start, calendar), stamp(entry.start, local),
                                        stamp(entry.end, local), entry.origin.rawValue, entry.status.rawValue])
        }
        let marks = try context.fetch(FetchDescriptor<NoSleepMark>()).map { mark in
            (mark.day(in: calendar) ?? .distantPast, ["noSleep", key(mark.year, mark.month, mark.day), "", "",
                                                     mark.isDetected ? "motionDetected" : "typed", "complete"])
        }
        let sleep = ExportFile(name: "sleep-log.csv", header: ["kind", "wake_date", "start", "end", "origin", "status"],
                               rows: (entries + marks).sorted { $0.0 < $1.0 }.map(\.1))

        let ratings = try context.fetch(FetchDescriptor<AlertnessCheck>(sortBy: [SortDescriptor(\.recordedAt)])).map { check in
            let zone = TimeZone(identifier: check.zone) ?? local
            var waking = calendar
            waking.timeZone = zone
            return [stamp(check.recordedAt, zone), check.zone, String(check.rating), check.modelVersion,
                    check.wakingDay.map { key($0, waking) } ?? "", number(check.rawAlertness), number(check.clockOnly),
                    number(check.restedFraction), check.rawAlertness == nil ? "" : String(check.limitedHistory),
                    number(check.targetHours), check.allowanceMinutes.map(String.init) ?? "", number(check.midpointPrediction),
                    number(check.sleepOnlyPrediction)]
        }
        let checkIns = ExportFile(name: "alertness-check-ins.csv",
            header: ["recorded_at", "time_zone", "sleepiness_1_to_9", "model_version", "waking_date", "predicted_alertness",
                     "clock_only", "fraction_of_rested_peak", "limited_history", "target_hours", "allowance_minutes", "midpoint_alertness", "sleep_only_alertness"],
            rows: ratings)

        let nights = try context.fetch(FetchDescriptor<TrackingCheck>(sortBy: [SortDescriptor(\.day)])).map { check in
            let zone = check.calendar.timeZone
            func result(_ start: Date?, _ zero: Bool?) -> String {
                guard let zero else { return "" }
                return start != nil ? "interval" : zero ? "noSleep" : "missing"
            }
            return [key(check.day, check.calendar), check.zone, check.diaryStart == nil ? "noSleep" : "interval",
                    stamp(check.diaryStart, zone), stamp(check.diaryEnd, zone),
                    result(check.phoneStart, check.detectedZero), stamp(check.phoneStart, zone), stamp(check.phoneEnd, zone),
                    result(check.under60Start, check.under60Zero), stamp(check.under60Start, zone), stamp(check.under60End, zone)]
        }
        let comparisons = ExportFile(name: "phone-comparisons.csv",
            header: ["wake_date", "time_zone", "diary", "diary_start", "diary_end", "under_15_min", "under_15_min_start",
                     "under_15_min_end", "under_60_min", "under_60_min_start", "under_60_min_end"], rows: nights)
        // A nap with no time is a reported length only. Its date is the one the user gave, wherever they are now.
        let notes = try context.fetch(FetchDescriptor<JournalRecord>()).map { note in
            let stored = key(note.year, note.month, note.day)
            let row: [String] = switch note.content {
            case .nap(let minutes): [stored, "nap", String(minutes), ""]
            case .activity(let kind, let time): [key(time, calendar), kind.rawValue, "", stamp(time, local)]
            case nil: [stored, "unreadable", "", ""]
            }
            return (row + [note.caffeineMG.map(String.init) ?? ""], note.time ?? .distantFuture, note.id.uuidString)
        }
        let journal = ExportFile(name: "day-log.csv", header: ["date", "kind", "minutes_asleep", "time", "caffeine_mg"],
                                 rows: notes.sorted { ($0.0[0], $0.1, $0.2) < ($1.0[0], $1.1, $1.2) }.map(\.0))
        // At most one rest is kept, so a file for it appears only while there is one.
        let rests = try context.fetch(FetchDescriptor<RestSession>()).map(\.value).map { rest in
            [stamp(rest.start, local), stamp(rest.plannedEnd, local), stamp(rest.endedAt, local), rest.alert.rawValue,
             rest.isRunning(at: now) ? "running" : "finished"]
        }
        guard !rests.isEmpty else { return [sleep, checkIns, comparisons, journal] }
        return [sleep, checkIns, comparisons, journal,
                ExportFile(name: "planned-rest.csv", header: ["started", "planned_end", "ended_early", "alert", "status"], rows: rests)]
    }

    /// Removes every record and setting stored by the app. Health is never touched.
    /// iOS keeps about a week of motion history, so recent nights are also closed to detection. Otherwise the
    /// next launch would rebuild what the user just deleted.
    func eraseAll(now: Date = .now, calendar: Calendar = .current) async throws {
        guard !isErasing else { return }
        // Set before waiting, so a nap still being checked can't be saved after its deletion.
        isErasing = true
        eraseCount += 1
        defer { isErasing = false }
        // A sensor pass that has already started could write after the deletion.
        await settleDetection()
        await rests.settle()
        // Without its row nobody could find the alarm again, so a rest whose alarm can't be stopped stays for a retry.
        let alarmRemains = !rests.clearForErase()
        let context = container.mainContext
        if context.hasChanges { try context.save() }
        do {
            func clear<T: PersistentModel>(_ type: T.Type) throws {
                for row in try context.fetch(FetchDescriptor<T>()) { context.delete(row) }
            }
            try clear(SleepEntry.self)
            try clear(NoSleepMark.self)
            try clear(DetectionSuppression.self)
            try clear(AppSettings.self)
            try clear(AppUse.self)
            try clear(TrackingCheck.self)
            try clear(WakePreference.self)
            try clear(AlertnessCheck.self)
            try clear(JournalRecord.self)
            if !alarmRemains { try clear(RestSession.self) }
            for offset in 0..<NightDetectionService.historyDays {
                context.insert(DetectionSuppression(day: calendar.startOfDay(offsetBy: -offset, from: now), calendar: calendar))
            }
            try saveContext(context)
        } catch {
            context.rollback()
            throw error
        }
        effects.reset()
        manual.noteHandChange()
        rests.load()
        NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        if reminders.usesSystemCenter {
            for key in ["openOnInsights", "nightsView", "exportEveryColumn", "checkInsConfigured", "knittedThrough", CatCoat.key, Self.setupOfferedKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        workouts.disable()
        try await reminders.save(.init())
        if alarmRemains { throw RestError.alarmOutlivedErase }
    }
}
