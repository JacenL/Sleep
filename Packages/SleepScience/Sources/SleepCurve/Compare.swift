import Foundation
import SleepScience

struct TimestampParser {
    private let parser = ISO8601DateFormatter()

    func instant(_ value: String) -> Date? {
        // Require an explicit offset and reject dates silently normalized by Foundation.
        guard value.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})/) != nil,
              let date = parser.date(from: value) else { return nil }
        let suffix = value.hasSuffix("Z") ? "+00:00" : String(value.suffix(6))
        guard let hours = Int(suffix.dropFirst().prefix(2)), let minutes = Int(suffix.suffix(2)),
              minutes < 60, hours <= 14, hours < 14 || minutes == 0 else { return nil }
        let offset = (hours * 60 + minutes) * 60 * (suffix.hasPrefix("-") ? -1 : 1)
        let local = date.addingTimeInterval(Double(offset))
        return parser.string(from: local).prefix(19) == value.prefix(19) ? date : nil
    }
}

/// Read only standard input. Never echo dates, IDs or malformed fields.
@MainActor func compareDiary() {
    let header = "id,diary,diary_bed,diary_rise,phone,phone_bed,phone_rise"
    guard readLine() == header else { fail("Expected header " + header) }
    let parser = TimestampParser()
    var seen = Set<String>()
    var report = NightComparison()
    var line = 1
    while let row = readLine() {
        line += 1
        let fields = row.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 7, !fields[0].isEmpty, seen.insert(fields[0]).inserted else {
            fail("Line \(line) needs seven fields and a unique, nonempty ID.")
        }
        func interval(_ i: Int) -> DateInterval? {
            if fields[i + 1].isEmpty && fields[i + 2].isEmpty { return nil }
            guard let start = parser.instant(fields[i + 1]), let end = parser.instant(fields[i + 2]), start < end else {
                fail("Line \(line) needs two increasing ISO 8601 timestamps with offsets.")
            }
            return DateInterval(start: start, end: end)
        }
        let diary = interval(1)
        guard fields[1] == (diary == nil ? "zero" : "interval") else {
            fail("Line \(line) needs an independent diary interval or explicit zero.")
        }
        switch (fields[4], interval(4)) {
        case ("interval", .some(let span)): report.add(diary: diary, phone: .interval(span))
        case ("zero", nil): report.add(diary: diary, phone: .zero)
        case ("missing", nil): report.add(diary: diary, phone: .missing)
        default: fail("Line \(line) has inconsistent phone status and timestamps.")
        }
    }
    guard report.nights > 0 else { fail("No reference nights supplied.") }
    print("Diary nights: \(report.nights). Phone outcomes: \(report.nights - report.missing). Missing: \(report.missing).")
    print("Diary intervals: \(report.nights - report.diaryZeros). Matched intervals: \(report.pairs). False zeros: \(report.falseZeros). Missing: \(report.missing - report.missingOnDiaryZeros).")
    print("Diary zeros: \(report.diaryZeros). Matched zeros: \(report.matchingZeros). False intervals: \(report.falseIntervals). Missing: \(report.missingOnDiaryZeros).")
    guard report.pairs > 0 else { print("No matched intervals. Timing errors unavailable."); return }
    print("Minutes, phone minus diary. Matched intervals only.")
    print("measure,mean_signed,mean_absolute,median_absolute")
    for (name, result) in [("bedtime", report.bedtime), ("rise", report.riseTime), ("duration", report.duration)] {
        if let result {
            print(name + String(format: ",%.2f,%.2f,%.2f", result.meanSignedMinutes, result.meanAbsoluteMinutes, result.medianAbsoluteMinutes))
        }
    }
}
