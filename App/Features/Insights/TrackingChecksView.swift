import SwiftUI
import SleepScience

struct TrackingChecksView: View {
    @State var model: TrackingChecks
    @State private var editor: DiaryTarget?
    @State private var removing: TrackingCheck?
    @State private var problem: String?

    var body: some View {
        CozyList {
            Section {
                Button("Compare a night", systemImage: "plus.circle.fill") {
                    let dates = model.availableNights(now: .now)
                    if dates.isEmpty {
                        problem = "All recent completed nights have a comparison. A new night becomes available after its search window closes at 2 PM."
                    } else { editor = DiaryTarget(dates: dates) }
                }
                NavigationLink {
                    InterruptionReport(report: model.interruptions)
                } label: {
                    Label("Compare interruptions", systemImage: "timeline.selection")
                }.accessibilityIdentifier("compare-interruptions")
            } footer: { ListCaption {
                Text("Compare your notes with recent phone motion. Each new comparison saves the usual estimate and one that allows longer interruptions. Both stay on this iPhone and never change your sleep log or forecast.")
            } }
            if model.checks.isEmpty {
                Section(titled: "Before you start") {
                    HStack(alignment: .top, spacing: Spacing.m) {
                        RowSymbol("note.text", tint: Palette.accent)
                        Text("Note when you got into bed and got up before looking at the phone estimate.")
                    }
                    HStack(alignment: .top, spacing: Spacing.m) {
                        RowSymbol("clock", tint: Palette.sleep)
                        Text("Choose a date after its 2 PM detection cutoff. Only recent nights have motion history.")
                    }
                    HStack(alignment: .top, spacing: Spacing.m) {
                        RowSymbol("calendar", tint: Palette.secondaryText)
                        Text("Include ordinary nights and nights when your phone missed sleep.")
                    }
                }
            } else {
                ComparisonSummary(report: model.comparison)
                Section {
                    ForEach(model.checks, id: \.nightID) { check in
                        Button { editor = DiaryTarget(dates: [check.day], check: check) } label: {
                            ComparisonRow(check: check)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("saved-comparison")
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { removing = check }
                        }
                    }
                } header: { ListCaption { Text("Saved comparisons") } }
                footer: { ListCaption { Text("Tap to change your diary times. Swipe to delete. The phone estimate stays fixed when you edit.") } }
            }
        }
        .navigationTitle("Phone estimates")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { try model.load() }
            catch { problem = error.localizedDescription }
        }
        .sheet(item: $editor) { target in
            DiaryEditor(model: model, target: target)
        }
        .alert("Comparison unavailable", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
        .confirmationDialog("Delete this comparison?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { check in
            Button("Delete comparison", role: .destructive) {
                do { try model.remove(check) } catch { problem = error.localizedDescription }
            }
        } message: { _ in Text("Your sleep log stays unchanged.") }
    }
}

private struct InterruptionReport: View {
    let report: InterruptionComparison

    var body: some View {
        CozyList {
            Section {
                Text("Sleep joins long still periods when the gap is under 15 minutes. The second estimate allows gaps under 60 minutes on the same nights.")
                Text("A longer gap can keep a night together or include time away from your phone. This check never changes tracking.")
                    .foregroundStyle(Palette.secondaryText)
            }
            if report.nights == 0 {
                Section {
                    ContentUnavailableView("No paired estimates yet", systemImage: "bed.double",
                        description: Text("Use Compare a night to try both rules on the same motion history."))
                }
            } else {
                Section {
                    LabeledContent("Nights checked", value: "\(report.nights)")
                    LabeledContent("Different results", value: "\(report.differingResults)")
                    ReplayColumns {
                        ReplayValues("Missing estimates", report.standard.missing, report.longerGap.missing)
                        ReplayValues("False zeros", report.standard.falseZeros, report.longerGap.falseZeros)
                        ReplayValues("Missed all-nighters", report.standard.falseIntervals, report.longerGap.falseIntervals)
                    }
                } header: { ListCaption { Text("Both rules") } }
                footer: { ListCaption { Text("A false zero means the phone found no sleep when you recorded time in bed. A missed all-nighter means it found an interval when you reported no sleep.") } }
                Section {
                    let usual = report.matchedStandard
                    let longer = report.matchedLongerGap
                    if report.pairs > 0 {
                        ReplayColumns {
                            ReplayValues("Bedtime", usual.bedtime, longer.bedtime)
                            ReplayValues("Rise time", usual.riseTime, longer.riseTime)
                            ReplayValues("Time in bed", usual.duration, longer.duration)
                        }
                    } else {
                        Text("Timing differences need a diary interval and times from both rules on the same night.")
                    }
                } header: { ListCaption { Text("Mean absolute difference · \(report.pairs) matched") } }
                footer: { ListCaption { Text("Smaller differences mean closer agreement with your notes. Only the same matched nights count for both rules. This cannot verify time asleep.") } }
            }
            if report.singleReplays > 0 {
                Section {
                    LabeledContent("Earlier comparisons", value: "\(report.singleReplays)")
                } footer: { ListCaption { Text("Earlier comparisons only used the usual rule. They remain in the main report.") } }
            }
            Section {
                Link("van Hees et al. · Wrist movement study", destination: URL(string: "https://doi.org/10.1038/s41598-018-31266-z")!)
            } footer: { ListCaption { Text("The 60-minute rule comes from a wrist study. Its accuracy on a phone is unknown.") } }
        }
        .navigationTitle("Interruptions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReplayColumns<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 14) {
            if size <= .large {
                GridRow {
                    Color.clear.frame(height: 0)
                    Text("Under 15 min")
                    Text("Under 60 min")
                }.font(.caption.bold()).foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
            }
            content
        }.font(.subheadline).monospacedDigit().padding(.vertical, 4)
    }
}

private struct ReplayValues: View {
    @Environment(\.dynamicTypeSize) private var size
    let name: String
    let standard: String
    let longer: String

    init(_ name: String, _ a: Int, _ b: Int) {
        self.name = name
        standard = a.formatted()
        longer = b.formatted()
    }

    init(_ name: String, _ a: NightComparison.Errors?, _ b: NightComparison.Errors?) {
        func minutes(_ value: NightComparison.Errors?) -> String {
            guard let value else { return "—" }
            return value.meanAbsoluteMinutes.formatted(.number.precision(.fractionLength(0...1))) + " min"
        }
        self.name = name
        standard = minutes(a)
        longer = minutes(b)
    }

    var body: some View {
        if size > .large {
            VStack(alignment: .leading, spacing: 6) {
                Text(name).bold()
                LabeledContent("Under 15 min", value: standard)
                LabeledContent("Under 60 min", value: longer)
            }
        } else {
            GridRow {
                Text(name).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(standard).fixedSize()
                Text(longer).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name). Under 15 minutes, \(standard). Under 60 minutes, \(longer).")
        }
    }
}

private struct ComparisonSummary: View {
    let report: NightComparison

    var body: some View {
        Section(titled: "Tracking coverage") {
            LabeledContent("Phone results", value: "\(report.nights - report.missing) of \(report.nights)")
            LabeledContent("Missing estimates", value: "\(report.missing)")
            LabeledContent("False no-sleep estimates", value: "\(report.falseZeros)")
            LabeledContent("Missed all-nighters", value: "\(report.falseIntervals)")
            if report.diaryZeros > 0 {
                LabeledContent("Both indicated no sleep", value: "\(report.matchingZeros)")
            }
        }
        Section {
            if let bed = report.bedtime, let rise = report.riseTime, let length = report.duration {
                ErrorRow(title: "Bedtime", errors: bed, direction: ("earlier", "later"))
                ErrorRow(title: "Rise time", errors: rise, direction: ("earlier", "later"))
                ErrorRow(title: "Time in bed", errors: length, direction: ("shorter", "longer"))
            } else {
                Text("Timing differences need at least one night with times from both sources.")
            }
        } header: { ListCaption {
            Text("Timing differences · \(report.pairs) matched").accessibilityIdentifier("comparison-pairs")
        } } footer: { ListCaption {
            Text("Only nights with both intervals count here. Absolute differences ignore direction. Offsets show the average direction. These results describe your selected nights and can’t verify actual time asleep.")
        } }
    }
}

private struct ErrorRow: View {
    let title: String
    let errors: NightComparison.Errors
    let direction: (String, String)

    private func minutes(_ value: Double) -> String {
        abs(value).formatted(.number.precision(.fractionLength(0...1))) + " min"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            LabeledContent("Mean absolute difference", value: minutes(errors.meanAbsoluteMinutes))
            LabeledContent("Median absolute difference", value: minutes(errors.medianAbsoluteMinutes))
            let signed = errors.meanSignedMinutes
            LabeledContent("Average phone offset", value: abs(signed) < 0.05 ? "≈ 0 min" :
                            minutes(signed) + " " + (signed < 0 ? direction.0 : direction.1))
        }.font(.subheadline).monospacedDigit().padding(.vertical, 4)
    }
}

private struct ComparisonRow: View {
    let check: TrackingCheck

    private func times(_ span: DateInterval) -> String {
        var format = Date.FormatStyle(date: .omitted, time: .shortened)
        format.timeZone = check.calendar.timeZone
        return span.start.formatted(format) + " – " + span.end.formatted(format)
    }

    private func estimate(_ outcome: NightComparison.Outcome) -> String {
        switch outcome {
        case .missing: "Missing"
        case .zero: "No sleep detected"
        case .interval(let span): times(span)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(check.nightID).font(.headline)
                Spacer()
                Image(systemName: "pencil").foregroundStyle(Palette.secondaryText)
            }
            LabeledContent("Diary", value: check.diary.map(times) ?? "No sleep")
            LabeledContent("Phone", value: estimate(check.phone))
            if let alternate = check.longerGap, alternate != check.phone {
                LabeledContent("Under 60 min", value: estimate(alternate))
            }
            if check.zone != TimeZone.current.identifier { Text(check.zone).font(.caption) }
        }.font(.subheadline).monospacedDigit().contentShape(Rectangle())
    }
}

private struct DiaryTarget: Identifiable {
    let id = UUID()
    let dates: [Date]
    var check: TrackingCheck?
}

private struct DiaryEditor: View {
    let model: TrackingChecks
    let target: DiaryTarget
    private let calendar: Calendar
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var bed: Date
    @State private var rise: Date
    @State private var zero: Bool
    @State private var saving = false
    @State private var problem: String?

    init(model: TrackingChecks, target: DiaryTarget) {
        self.model = model
        self.target = target
        let cal = target.check?.calendar ?? model.calendar
        calendar = cal
        let date = target.dates[0]
        _day = State(initialValue: date)
        let suggested = SleepHistory.habitualNight(on: date, schedule: .default,
                            sleepNeedHours: DisplayConventions.defaultSleepNeedHours, calendar: cal)
        _bed = State(initialValue: target.check?.diaryStart ?? suggested?.start ?? date)
        _rise = State(initialValue: target.check?.diaryEnd ?? suggested?.end ?? date)
        _zero = State(initialValue: target.check != nil && target.check?.diary == nil)
    }

    private var valid: Bool { zero || (rise > bed && calendar.isDate(rise, inSameDayAs: day)) }

    var body: some View {
        NavigationStack {
            CozyList {
                Section {
                    Picker("Morning of", selection: $day) {
                        ForEach(target.dates, id: \.self) { date in
                            Text(date, format: .dateTime.weekday().month().day()).tag(date)
                        }
                    }.disabled(target.check != nil)
                    Toggle("I didn’t sleep", isOn: $zero)
                    if !zero {
                        let previous = calendar.startOfDay(offsetBy: -1, from: day)
                        let end = calendar.startOfDay(offsetBy: 1, from: day).addingTimeInterval(-1)
                        DatePicker("Got into bed", selection: $bed, in: previous...min(end, Date.now))
                        DatePicker("Got up", selection: $rise, in: day...min(end, Date.now))
                        if !valid { Text("Rise time must follow bedtime on the selected morning.").foregroundStyle(Palette.secondaryText) }
                    }
                } footer: { ListCaption {
                    Text(target.check == nil
                         ? "Replace the starting times with your own notes. We’ll save two estimates using different interruption lengths. Both exclude naps and the fall-asleep allowance."
                         : "Editing changes only your diary. Saved phone estimates stay the same.")
                } }
                if let problem { Text(problem).foregroundStyle(.red) }
                if saving { ProgressView("Comparing motion history…") }
            }
            .disabled(saving)
            .navigationTitle(target.check == nil ? "Compare a night" : "Edit comparison")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        problem = nil
                        Task {
                            defer { saving = false }
                            do {
                                try await model.save(day: day, diary: zero ? nil : DateInterval(start: bed, end: rise),
                                                     editing: target.check)
                                dismiss()
                            } catch { problem = error.localizedDescription }
                        }
                    }.disabled(!valid || saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .onChange(of: day) { old, new in
                let offset = calendar.dateComponents([.day], from: old, to: new).day ?? 0
                bed = calendar.date(byAdding: .day, value: offset, to: bed) ?? bed
                rise = calendar.date(byAdding: .day, value: offset, to: rise) ?? rise
            }
        }.environment(\.timeZone, calendar.timeZone)
    }
}
