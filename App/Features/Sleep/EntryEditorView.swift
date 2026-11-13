import SwiftUI

/// Add or edit one sleep entry. Whatever the user saves here is their own statement (SCIENCE.md rule 5).
struct EntryEditorView: View {
    let target: EditorTarget
    let onSave: (Date, Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date

    init(target: EditorTarget, onSave: @escaping (Date, Date) -> Void) {
        self.target = target
        self.onSave = onSave
        switch target {
        case .new:
            let sevenAM = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: .now) ?? .now
            let wake = min(sevenAM, .now)
            _start = State(initialValue: wake.addingTimeInterval(-8 * 3600))
            _end = State(initialValue: wake)
        case .entry(let entry):
            _start = State(initialValue: entry.start)
            _end = State(initialValue: entry.end ?? entry.start.addingTimeInterval(8 * 3600))
        case .suggestion(let suggestion):
            _start = State(initialValue: suggestion.start)
            _end = State(initialValue: suggestion.end)
        }
    }

    private var isValid: Bool { end > start && end <= .now.addingTimeInterval(60) }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Fell asleep", selection: $start, in: ...Date.now)
                DatePicker("Woke up", selection: $end, in: ...Date.now)
                if end > start {
                    LabeledContent("Duration", value: Formatting.duration(end.timeIntervalSince(start)))
                } else {
                    Text("Wake-up must be after falling asleep.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(start, end)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    private var title: String {
        switch target {
        case .new: "Add sleep"
        case .entry: "Edit sleep"
        case .suggestion: "Adjust times"
        }
    }
}

#Preview("New") {
    EntryEditorView(target: .new) { _, _ in }
}
