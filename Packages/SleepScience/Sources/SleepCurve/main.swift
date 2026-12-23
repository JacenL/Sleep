import Foundation
import SleepScience

// Prints one day of the predicted alertness curve as CSV, for eyeballing against the papers' figures.
// Sleep is used exactly as given: nights with no data are NOT filled, so a skipped night is a night awake.

let usage = """
usage: sleep-curve [--preset NAME | --history FILE.csv] [--day YYYY-MM-DD]
                   [--need HOURS] [--tz IDENTIFIER] [--step MINUTES] [--inertia] [--no-brake]

  --compare      read paired diary and phone nights from standard input (see docs/RESEARCH.md)
  --sensitivity  run the fixed dashboard sensitivity report by itself
  --interruptions  replay invented phone histories through the debt ledger and forecast
  --variants     compare forecast timing across all four synthetic histories by itself
  --lapses       the same histories beside McCauley 2013, a second published model, by itself
  --ump          the same histories through the unified model of performance (Ramakrishnan 2016),
                 with and without caffeine, by itself
  --safte        the same histories through the original SAFTE model (Hursh 2004), with its zone
                 times and what its best estimates are worth, by itself
  --preset    built-in 21-night history ending on --day (default: regular)
                regular   8 hours from 23:00 every night
                short     14 nights of 6 hours from 01:00 after 7 regular nights
                deprived  regular, but no sleep the night before --day
                shifted   7 regular nights, then 14 nights of 8 hours from 01:00
  --history   CSV of intervals (instead of --preset), optional header start,end[,kind[,origin]]
              ISO 8601 timestamps with seconds and offset, e.g. 2026-04-21T07:00:00-04:00
              kind inBed|asleep|awake (default asleep), origin manual|healthKit (default healthKit)
              manual requires asleep. Missing nights stay awake in this raw model export.
  --day       the day to print, in --tz (default: 2026-04-21)
  --need      sleep need N in hours (default: 8)
  --tz        time zone identifier (default: the machine's)
  --step      minutes between rows, in whole seconds (default: 5)
  --type      rated circadian type: morning|intermediate|evening|extremeEvening (Ingre model 6d,
              which drops the 12 h term). Without it the mid-sleep heuristic sets the phase
  --phase     circadian acrophase in local decimal hours, overriding --type and the heuristic.
              For comparing phase choices on one history; the app never takes a phase this way
  --inertia   add sleep inertia W (off in v1)
  --no-brake  use the original exponential sleep recovery
"""

@MainActor func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n\n" + usage + "\n").utf8))
    exit(2)
}

if CommandLine.arguments.dropFirst().elementsEqual(["--compare"]) {
    compareDiary()
    exit(0)
}

if CommandLine.arguments.dropFirst().elementsEqual(["--sensitivity"]) {
    printSensitivityReport()
    exit(0)
}

if CommandLine.arguments.dropFirst().elementsEqual(["--interruptions"]) {
    printInterruptionReport()
    exit(0)
}

var options: [String: String] = [:]
var flags: Set<String> = []
var arguments = CommandLine.arguments.dropFirst()
let comparingVariants = arguments.elementsEqual(["--variants"])
let comparingLapses = arguments.elementsEqual(["--lapses"])
let comparingUnified = arguments.elementsEqual(["--ump"])
let comparingSAFTE = arguments.elementsEqual(["--safte"])
if comparingVariants || comparingLapses || comparingUnified || comparingSAFTE {
    arguments = arguments.dropFirst()
    options["--tz"] = "America/New_York"
}
while let argument = arguments.popFirst() {
    switch argument {
    case "--inertia", "--no-brake": flags.insert(argument)
    case "-h", "--help": print(usage); exit(0)
    case "--preset", "--history", "--day", "--need", "--tz", "--step", "--type", "--phase":
        guard let value = arguments.popFirst() else { fail("missing value for \(argument)") }
        guard options[argument] == nil else { fail("duplicate option \(argument)") }
        options[argument] = value
    default: fail("unknown argument \(argument)")
    }
}

var calendar = Calendar(identifier: .gregorian)
if let identifier = options["--tz"] {
    guard let zone = TimeZone(identifier: identifier) else { fail("unknown time zone \(identifier)") }
    calendar.timeZone = zone
}

guard options["--history"] == nil || options["--preset"] == nil else {
    fail("choose one of --history or --preset")
}
let dayText = options["--day"] ?? "2026-04-21"
guard let parts = dayText.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/),
      let year = Int(parts.1), let month = Int(parts.2), let day = Int(parts.3),
      year > 0,
      let target = calendar.date(from: DateComponents(year: year, month: month, day: day)),
      calendar.dateComponents([.year, .month, .day], from: target) == DateComponents(year: year, month: month, day: day)
else { fail("--day must be an existing day in YYYY-MM-DD format in the selected time zone") }
guard let need = Double(options["--need"] ?? "8"), DisplayConventions.sleepNeedRangeHours.contains(need)
else { fail("--need must be between 6 and 10") }
let seconds = (Double(options["--step"] ?? "5") ?? .nan) * 60
let step = seconds.rounded()
guard step.isFinite, step >= 1, abs(step - seconds) <= seconds.ulp else {
    fail("--step must represent a positive whole number of seconds")
}

@MainActor func presetSamples(_ name: String, target: Date, calendar: Calendar) -> [SleepSample] {
    func night(endingOn day: Date, onset: ClockTime, hours: Double) -> SleepSample {
        let previous = calendar.date(byAdding: .day, value: -1, to: day)!
        let start = onset.on(day: onset.hour >= 12 ? previous : day, in: calendar)!
        return SleepSample(start: start, end: start.addingTimeInterval(hours * 3600), kind: .asleep, source: "preset")
    }
    let regular = ClockTime(hour: 23, minute: 0)
    let late = ClockTime(hour: 1, minute: 0)
    return (0..<21).compactMap { index -> SleepSample? in
        let day = calendar.date(byAdding: .day, value: index - 20, to: target)!
        switch name {
        case "regular": return night(endingOn: day, onset: regular, hours: 8)
        case "short": return index < 7 ? night(endingOn: day, onset: regular, hours: 8)
                                       : night(endingOn: day, onset: late, hours: 6)
        case "deprived": return index == 20 ? nil : night(endingOn: day, onset: regular, hours: 8)
        case "shifted": return index < 7 ? night(endingOn: day, onset: regular, hours: 8)
                                         : night(endingOn: day, onset: late, hours: 8)
        default: fail("unknown preset \(name)")
        }
    }
}

@MainActor func historySamples(_ path: String) -> [SleepSample] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("cannot read history file") }
    let parser = TimestampParser()
    let columns = ["start", "end", "kind", "origin"]
    var expectedWidth: Int?
    var samples: [SleepSample] = []
    for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
        if line.allSatisfy(\.isWhitespace) { continue }
        let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let number = index + 1
        guard (2...4).contains(fields.count), expectedWidth == nil || expectedWidth == fields.count else {
            fail("Line \(number) needs start,end[,kind[,origin]] matching the header.")
        }
        if samples.isEmpty, expectedWidth == nil, fields.elementsEqual(columns.prefix(fields.count)) {
            expectedWidth = fields.count
            continue
        }
        guard let start = parser.instant(fields[0]), let end = parser.instant(fields[1]), start < end else {
            fail("Line \(number) needs two increasing ISO 8601 timestamps with offsets.")
        }
        let kind: SleepSample.Kind = switch fields.count > 2 ? fields[2] : "asleep" {
        case "inBed": .inBed
        case "awake": .awake
        case "asleep": .asleep
        default: fail("Line \(number) needs kind inBed, asleep or awake.")
        }
        let origin = fields.count > 3 ? fields[3] : "healthKit"
        guard origin == "manual" || origin == "healthKit" else {
            fail("Line \(number) needs origin manual or healthKit.")
        }
        guard origin != "manual" || kind == .asleep else {
            fail("Line \(number) needs asleep for a manual entry.")
        }
        samples.append(SleepSample(start: start, end: end, kind: kind, source: "csv",
                                   origin: origin == "manual" ? .typed : .healthKit))
    }
    guard !samples.isEmpty else { fail("No history intervals supplied.") }
    return samples
}

if comparingVariants {
    printVariantReport(day: target, calendar: calendar)
    exit(0)
}

if comparingLapses {
    printLapseReport(day: target, calendar: calendar)
    exit(0)
}

if comparingUnified {
    printUnifiedReport(day: target, calendar: calendar)
    exit(0)
}

if comparingSAFTE {
    printSAFTEReport(day: target, calendar: calendar)
    exit(0)
}

let samples = options["--history"].map(historySamples) ?? presetSamples(options["--preset"] ?? "regular", target: target, calendar: calendar)
let episodes = EpisodeMerger.episodes(from: samples)
let firstDay = episodes.map { calendar.startOfDay(for: $0.end) }.min() ?? target
let days = DayAssigner.days(from: episodes, firstDay: min(firstDay, target), lastDay: target, calendar: calendar)
let schedule = HabitualSchedule.from(days: days, through: target, calendar: calendar)

let ratedType = options["--type"].map { name -> IngreCircadianType in
    guard let type = IngreCircadianType(rawValue: name) else { fail("Unknown --type \(name).") }
    return type
}
var parameters = ratedType == nil ? ThreeProcessParameters.published : .typeAdjusted
parameters.includeSleepInertia = flags.contains("--inertia")
parameters.brakeEnabled = !flags.contains("--no-brake")
let model = ThreeProcessModel(parameters: parameters)
let acrophase = options["--phase"].map { text -> Double in
    guard let hours = Double(text), hours >= 0, hours < 24 else { fail("--phase must be 0 to 24.") }
    return hours
} ?? ratedType?.phaseHours ?? schedule.acrophaseHours(parameters: parameters)
let input = AlertnessInput(sleep: episodes.flatMap(\.fragments), sleepNeedHours: need, acrophaseHours: acrophase,
                           calendar: calendar)

let dayStart = calendar.startOfDay(for: target)
let dayEnd = calendar.dateInterval(of: .day, for: target)!.end
let curve = model.predict(input, from: dayStart, to: dayEnd.addingTimeInterval(-1), step: step)

let wake = days.last?.mainSleep.map(\.end).max() ?? schedule.wake.on(day: dayStart, in: calendar)!
let bedtime = schedule.onset.nextOccurrence(atOrAfter: wake.addingTimeInterval(60), in: calendar)!
let waking = model.predict(input, from: wake, to: bedtime, step: DisplayConventions.sampleInterval)
let events = EventDetector.events(waking: waking, bedtime: bedtime, calendar: calendar, parameters: parameters)

let timeFormatter = ISO8601DateFormatter()
timeFormatter.timeZone = calendar.timeZone
timeFormatter.formatOptions = [.withInternetDateTime]

print("# schedule: onset \(schedule.onset) wake \(schedule.wake) mid-sleep \(schedule.midSleep)"
      + (schedule.isDefault ? " (default)" : " (\(schedule.daysUsed) days)")
      + String(format: "; acrophase %.2f h; N \(need) h; brake %@; inertia %@", acrophase,
               parameters.brakeEnabled ? "on" : "off", parameters.includeSleepInertia ? "on" : "off"))
for event in events {
    let value = event.alertness.map { String(format: " A=%.2f", $0) } ?? ""
    print("# event: \(event.kind) \(timeFormatter.string(from: event.time))\(value)")
}
print("time,S,C,U,W,A,asleep")
for sample in curve {
    print(String(format: "%@,%.3f,%.3f,%.3f,%.3f,%.3f,%d", timeFormatter.string(from: sample.time),
                 sample.homeostatic, sample.circadian, sample.ultradian, sample.inertia, sample.alertness,
                 sample.isAsleep ? 1 : 0))
}
