import SwiftUI
import SleepScience

struct TrackingChecksView: View {
    @State var model: TrackingChecks
    @State private var editor: DiaryTarget?
    @State private var removing: TrackingCheck?
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                Button("Compare a night", systemImage: "plus.circle.fill") {
                    let dates = model.availableNights(now: .now)
                    if dates.isEmpty {
                        problem = "All recent completed nights have a comparison. A new night becomes available after its search window closes at 2 PM."
                    } else { editor = DiaryTarget(dates: dates) }
                }
            } footer: {
                Text("Optional. Compare independent notes about time in bed with a fresh estimate from recent phone motion. Comparisons stay on this iPhone and never change your sleep log or forecast.")
            }
            if model.checks.isEmpty {
                Section("Before you start") {
                    Label("Note when you got into bed and got up before looking at the phone estimate.", systemImage: "note.text")
                    Label("Choose a date after its 2 PM detection cutoff. Only recent nights have motion history.", systemImage: "clock")
                    Label("Include ordinary nights and nights when your phone missed sleep.", systemImage: "calendar")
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
                } header: { Text("Saved comparisons") }
                footer: { Text("Tap to change your diary times. Swipe to delete. The phone estimate stays fixed when you edit.") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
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

private struct ComparisonSummary: View {
    let report: NightComparison

    var body: some View {
        Section("Tracking coverage") {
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
        } header: {
            Text("Timing differences · \(report.pairs) matched").accessibilityIdentifier("comparison-pairs")
        } footer: {
            Text("Only nights with both intervals count here. Absolute differences ignore direction. Offsets show the average direction. These results describe your selected nights and can’t verify actual time asleep.")
        }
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

    private var phone: String {
        switch check.phone {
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
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
            LabeledContent("Diary", value: check.diary.map(times) ?? "No sleep")
            LabeledContent("Phone", value: phone)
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
            Form {
                Section {
                    Picker("Morning of", selection: $day) {
                        ForEach(target.dates, id: \.self) { date in
                            Text(date, format: .dateTime.weekday().month().day()).tag(date)
                        }
                    }.disabled(target.check != nil)
                    Toggle("I didn’t sleep", isOn: $zero)
                    if !zero {
                        let previous = calendar.date(byAdding: .day, value: -1, to: day)!
                        let end = calendar.date(byAdding: .day, value: 1, to: day)!.addingTimeInterval(-1)
                        DatePicker("Got into bed", selection: $bed, in: previous...min(end, Date.now))
                        DatePicker("Got up", selection: $rise, in: day...min(end, Date.now))
                        if !valid { Text("Rise time must follow bedtime on the selected morning.").foregroundStyle(.secondary) }
                    }
                } footer: {
                    Text(target.check == nil
                         ? "Enter your own notes. The starting times are placeholders. We’ll compare the main night only, without naps or a fall-asleep allowance."
                         : "Editing changes only this diary reference. The saved phone result stays the same.")
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if saving { ProgressView("Comparing motion history…") }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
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
