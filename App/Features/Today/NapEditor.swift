import SleepScience
import SwiftUI

extension NapDraft: Identifiable { var id: UUID { newID } }

/// A nap from its length alone, or from its length and one time.
struct NapEditor: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State var draft: NapDraft
    var onSaved: (NapReceipt) -> Void = { _ in }
    @State private var saving: Task<Void, Never>?
    @State private var deleting = false
    /// What a finished check found. Cleared when the answer changes.
    @State private var refusal: JournalError?
    @State private var failure: String?

    private var problem: JournalError? { refusal ?? draft.problem(now: .shownNow) }

    var body: some View {
        NavigationStack {
            CozyList {
                Section {
                    MinuteChoice(minutes: $draft.minutes)
                    if let rest = draft.rest {
                        LabeledContent("Planned rest", value: Formatting.moment(rest.start) + " – " + Formatting.moment(rest.end))
                    }
                } header: { ListCaption { Text("About how long did you sleep?") } } footer: { ListCaption {
                    if draft.rest != nil { Text("The plan is only a reminder. Your sleep may have been shorter or longer.") }
                } }
                when
                if draft.minutes > 0, let problem { trouble(problem) }
                if let id = draft.noteID {
                    Button("Delete note", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete this nap note?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) {
                                do { try dashboard.environment.deleteNote(id); dismiss() }
                                catch { failure = error.localizedDescription }
                            }
                        }
                }
            }
            .navigationTitle(draft.noteID == nil ? "Log a nap" : "Edit nap note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving != nil { ProgressView() } else {
                        Button(draft.timing == .unknown ? "Save note" : "Save sleep", action: save).disabled(problem != nil && problem != .unreadable)
                    }
                }
            }
            .disabled(saving != nil)
            .onChange(of: draft.minutes) { refusal = nil }
            .onChange(of: draft.timing) { refusal = nil }
            .onChange(of: draft.wake) { refusal = nil }
            .onDisappear { saving?.cancel() }
            .alert("Couldn’t save", isPresented: .constant(failure != nil)) {
                Button("OK") { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private var when: some View {
        Section {
            WordPicker(title: "Wake time", options: draft.timings(), selection: $draft.timing)
            switch draft.timing {
            case .unknown:
                DatePicker("Day", selection: Binding(get: { draft.day.date(in: .current) ?? draft.openedAt },
                                                     set: { draft.day = NightKey($0, calendar: .current) }),
                           in: ...Date.shownNow, displayedComponents: .date)
            case .now: EmptyView()
            case .earlier: ChosenTimePicker(title: "Woke up", choice: $draft.wake, suggestion: suggestion)
            }
            if let span = draft.interval {
                LabeledContent("Asleep", value: Formatting.moment(span.start) + " – " + Formatting.moment(span.end))
                if let original = draft.originalDay, original != NightKey(span.end, calendar: .current), let old = original.date(in: .current) {
                    LabeledContent("Moves to", value: Formatting.day(span.end) + ", from " + Formatting.day(old))
                }
            }
        } header: { ListCaption { Text("When did you wake up?") } } footer: { ListCaption {
            Text(draft.timing == .unknown
                 ? "Saved in Day log. Add a wake time to include this in your sleep log and the prediction."
                 : "This assumes you slept straight through until the time shown. The prediction leaves out grogginess after waking.")
        } }
    }

    /// Somewhere for the picker to open. The nap isn't placed until a time is picked.
    private var suggestion: Date {
        let day = draft.day.date(in: .current) ?? draft.openedAt
        guard !Calendar.current.isDate(day, inSameDayAs: draft.openedAt) else { return draft.openedAt }
        return Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    @ViewBuilder private func trouble(_ problem: JournalError) -> some View {
        Section {
            Label(problem.localizedDescription, systemImage: problem == .chooseTime ? "clock" : "exclamationmark.circle")
                .foregroundStyle(.primary).accessibilityIdentifier("nap-problem")
            if draft.timing != .unknown, problem != .chooseTime {
                Button("Keep length only") { draft.timing = .unknown }
            }
            if problem.needsReview, let end = draft.interval?.end {
                NavigationLink("Review this day in Nights") {
                    DayDetailView(model: DayDetailModel(record: SleepDay(day: Calendar.current.startOfDay(for: end)), environment: dashboard.environment))
                }
            }
        }
    }

    private func save() {
        guard saving == nil else { return }
        saving = Task {
            defer { saving = nil }
            do {
                let receipt = try await dashboard.environment.saveNap(draft, now: .shownNow)
                onSaved(receipt)
                dismiss()
            } catch is CancellationError {
            } catch let error as JournalError where error.needsReview || error == .unreadable {
                refusal = error
                UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
            } catch { failure = error.localizedDescription }
        }
    }
}

struct MinuteChoice: View {
    @Binding var minutes: Int
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        layout {
            // Common lengths to save scrolling. None is a recommendation.
            ForEach([10, 20, 30, 60], id: \.self) { value in
                Button { minutes = value } label: {
                    Text(Formatting.duration(Double(value) * 60))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(minutes == value ? Palette.onInk : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(minutes == value ? Palette.ink : Palette.inset, in: .rect(cornerRadius: Spacing.patchCornerRadius))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(minutes == value ? .isSelected : [])
            }
        }
        Picker("Another length", selection: $minutes) {
            if minutes == 0 { Text("Choose").tag(0) }
            ForEach(NapDraft.lengths, id: \.self) { Text(Formatting.duration(Double($0) * 60)).tag($0) }
        }
        .pickerStyle(.navigationLink)
    }
}

#Preview("Typical") {
    NapEditor(draft: NapDraft()).environment(Dashboard(environment: .preview()))
}
#Preview("Empty") {
    NapEditor(draft: NapDraft()).environment(Dashboard(environment: .preview(.empty)))
}
#Preview("No permission") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    return NapEditor(draft: NapDraft()).environment(Dashboard(environment: .preview(.empty, motion: motion)))
}
