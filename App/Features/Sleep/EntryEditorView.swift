import SwiftUI

/// Add or edit one sleep entry. Whatever the user saves here is their own statement (SCIENCE.md rule 5).
struct EntryEditorView: View {
    let target: EditorTarget
    let onDelete: (() -> Void)?
    let onSave: (Date, Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date
    @State private var confirmDelete = false

    init(target: EditorTarget, onDelete: (() -> Void)? = nil, onSave: @escaping (Date, Date) -> Void) {
        self.target = target
        self.onDelete = onDelete
        self.onSave = onSave
        switch target {
        case .new, .night:
            let day = if case .night(let day) = target { day } else { Date.now }
            let wake = min(Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? .now, .now)
            _start = State(initialValue: wake.addingTimeInterval(-8 * 3600))
            _end = State(initialValue: wake)
        case .entry(let entry):
            _start = State(initialValue: entry.start)
            _end = State(initialValue: entry.end ?? entry.start.addingTimeInterval(8 * 3600))
        }
    }

    private var isValid: Bool { end > start && end <= .now.addingTimeInterval(60) }

    var body: some View {
        NavigationStack {
            CozyList {
                Section {
                    DatePicker("Fell asleep", selection: $start, in: ...Date.now)
                    DatePicker("Woke up", selection: $end, in: ...Date.now)
                    if Calendar.current.isDateInToday(end) {
                        Button("Just woke up", systemImage: "sun.horizon") { end = .now }
                    }
                }
                if end > start {
                    LabeledContent("Duration") {
                        Text(Formatting.duration(end.timeIntervalSince(start)))
                            .font(.headline).monospacedDigit()
                    }
                } else {
                    Text("Wake-up must be after falling asleep.").foregroundStyle(Palette.secondaryText)
                }
                if let onDelete {
                    Section {
                        Button("Delete entry", role: .destructive) { confirmDelete = true }
                            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    onDelete()
                                    dismiss()
                                }
                            }
                    }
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
        case .new, .night: "Add sleep"
        case .entry: "Edit sleep"
        }
    }
}

#Preview("New") {
    EntryEditorView(target: .new) { _, _ in }
}
