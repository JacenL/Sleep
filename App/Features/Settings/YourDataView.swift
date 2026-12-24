import SwiftUI

/// Deletion and raw files cover local records. Sleep history can also include available Health data.
struct YourDataView: View {
    let environment: AppEnvironment
    @State private var files: [ExportFile] = []
    @State private var confirming = false
    @State private var erasing = false
    @State private var erased = false
    @State private var problem: String?

    var body: some View {
        CozyList {
            Section {
                NavigationLink {
                    NightlyHistoryView(model: NightlyHistory(environment: environment))
                } label: {
                    HStack(spacing: Spacing.m) {
                        RowSymbol("tablecells", tint: Palette.sleep)
                        Text("Sleep history")
                    }
                }
            } footer: { ListCaption {
                Text("The easiest export. One row per night for any dates, including available Health data.")
            } }
            Section {
                ForEach(files) { file in
                    ShareLink(item: file, preview: SharePreview(file.name)) {
                        LabeledContent { Text("^[\(file.rows) row](inflect: true)") } label: {
                            HStack(spacing: Spacing.m) {
                                RowSymbol("square.and.arrow.up", tint: Palette.accent)
                                Text(title(file))
                            }
                        }
                    }.disabled(file.rows == 0)
                }
            } header: { ListCaption { Text("Raw records as CSV") } } footer: { ListCaption {
                Text("You choose where each file goes. Times include their offset from UTC. Sleep recorded in Health isn’t included. You can export that from the Health app.")
            } }
            Section {
                Button("Delete all data", role: .destructive) { confirming = true }
                    .disabled(erasing)
                    .confirmationDialog("Delete everything Sleep has stored?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Delete everything", role: .destructive) { Task { await erase() } }
                    } message: {
                        Text("This removes your sleep and day logs, check-ins, comparisons, plan, reminders and settings from this iPhone. You can’t undo it.")
                    }
                if erased { Label("All data deleted", systemImage: "checkmark.circle") }
            } footer: { ListCaption {
                Text("Past nights won’t be filled in again from phone motion. Tracking continues with your next night if Motion & Fitness is on. Records in Health stay there.")
            } }
        }
        .navigationTitle("Your data")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .dayLogChanged)) { _ in if !erasing { load() } }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in if !erasing { load() } }
        .alert("Something went wrong", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func title(_ file: ExportFile) -> String {
        switch file.name {
        case "sleep-log.csv": "Sleep log"
        case "alertness-check-ins.csv": "Alertness check-ins"
        case "day-log.csv": "Day log"
        case "planned-rest.csv": "Planned rest"
        default: "Phone comparisons"
        }
    }

    /// Cleared first, so a file from before a change can't still be shared if reading fails.
    private func load() {
        files = []
        do { files = try environment.exportFiles() } catch { problem = error.localizedDescription }
    }

    private func erase() async {
        erasing = true
        defer { erasing = false }
        files = []
        erased = false
        do {
            try await environment.eraseAll()
            load()
            erased = true
        } catch {
            load()
            problem = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview("Typical") {
    let environment = AppEnvironment.previewWithCheckIns()
    NavigationStack { YourDataView(environment: environment) }.environment(Dashboard(environment: environment))
}
#endif
#Preview("No data") {
    let environment = AppEnvironment.preview(.empty)
    NavigationStack { YourDataView(environment: environment) }.environment(Dashboard(environment: environment))
}
