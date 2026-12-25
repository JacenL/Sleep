import SleepScience
import SwiftUI

/// Shortened anchors adapted from Miley, Kecklund & Åkerstedt (2016), Methods.
/// Keep the response ordered and the forecast hidden while choosing.
func sleepinessLabel(_ rating: Int) -> String {
    switch rating {
    case 1: "Completely alert"
    case 2: "Very alert"
    case 3: "Alert"
    case 4: "Somewhat alert"
    case 5: "Neutral"
    case 6: "Starting to feel sleepy"
    case 7: "Sleepy, easy to stay awake"
    case 8: "Staying awake takes effort"
    case 9: "Struggling to stay awake"
    default: "Unknown rating"
    }
}

struct AlertnessCheckView: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.scenePhase) private var phase
    @AppStorage("openOnInsights") private var openOnInsights = false
    @State var model: AlertnessChecks
    @State private var selection: Int?
    @State private var saved = false
    @State private var problem: String?

    var body: some View {
        CozyList {
            if saved {
                Section {
                    HStack(spacing: Spacing.m) {
                        RowSymbol("checkmark.circle.fill", tint: Palette.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Check-in saved").font(.headline)
                            Text("Your rating stays separate from your sleep log and energy forecast.")
                                .font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    .padding(.vertical, Spacing.xs)
                    Button("New check-in") { withAnimation(.smooth) { saved = false } }
                }
            } else {
                Section {
                    ForEach(SleepinessScale.range, id: \.self) { level in
                        let isSelected = selection == level
                        Button {
                            withAnimation(.snappy(duration: 0.22)) { selection = level }
                        } label: {
                            HStack(spacing: 14) {
                                // One colour for every level, so the form doesn't favour an answer.
                                Text("\(level)")
                                    .font(Typography.rowNumeral)
                                    .foregroundStyle(isSelected ? Color.primary : Palette.secondaryText)
                                    .frame(minWidth: 24, alignment: .leading)
                                Text(sleepinessLabel(level))
                                    .fontWeight(isSelected ? .semibold : .regular)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark").fontWeight(.semibold)
                                        .foregroundStyle(Palette.accent)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .frame(minHeight: 38)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(level), \(sleepinessLabel(level))")
                        .accessibilityIdentifier("sleepiness-\(level)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                } header: { ListCaption {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("How sleepy did you feel?").font(Typography.heading).foregroundStyle(Color.primary)
                        Text("Think about the last five minutes.").font(.subheadline)
                    }.textCase(nil).padding(.bottom, 6)
                } } footer: { ListCaption {
                    Text("Optional. Save how you feel before looking at Today. Your rating and any available forecast stay on this iPhone.")
                } }
                .sensoryFeedback(.selection, trigger: selection)
            }
            Section {
                NavigationLink {
                    AlertnessHistoryView(model: model)
                } label: {
                    Label("Check-in history", systemImage: "clock.arrow.circlepath")
                }
                Toggle("Open on Patterns", isOn: $openOnInsights)
            } footer: { ListCaption {
                Text("Start here on the next launch so you can check in before seeing your forecast.")
            } }
            Section(titled: "About this scale") {
                Text("Shortened labels adapted from the Karolinska Sleepiness Scale. Your rating describes how you feel. It can’t determine whether it’s safe to drive.")
                Link("Miley, Kecklund & Åkerstedt (2016)", destination: URL(string: "https://doi.org/10.1007/s41105-016-0048-8")!)
                Link("Creative Commons Attribution 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            }.font(.footnote)
        }
        .navigationTitle("Alertness check-in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !saved {
                Button("Save") {
                    guard let selection else { return }
                    do {
                        try model.save(rating: selection, snapshot: dashboard.error == nil ? dashboard.snapshot : nil)
                        self.selection = nil
                        withAnimation(.smooth) { saved = true }
                    } catch { problem = error.localizedDescription }
                }.disabled(selection == nil)
            }
        }
        .onChange(of: phase) { if phase == .background { selection = nil } }
        .onDisappear { selection = nil }
        .alert("Couldn’t save check-in", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

struct AlertnessHistoryView: View {
    let model: AlertnessChecks
    @State private var removing: AlertnessCheck?
    @State private var problem: String?

    var body: some View {
        CozyList {
            if model.entries.isEmpty {
                ContentUnavailableView("No check-ins yet", systemImage: "sun.haze",
                    description: Text("Rate your sleepiness at different times in the same waking day to compare changes."))
            } else {
                ComparisonSection(summary: model.summary)
                if model.journalUnavailable {
                    Text("Day log couldn’t load. Your saved predictions are still available.")
                } else if !model.journalPairs.isEmpty {
                    Section {
                        DisclosureGroup("Between check-ins") {
                            Text("Events reflect the current Day log. They can’t tell us what caused a change. Forecasts stay as saved.")
                                .font(.subheadline).foregroundStyle(Palette.secondaryText)
                            ForEach(model.journalPairs, id: \.pair.start) { item in
                                JournalComparisonRow(item: item)
                            }
                        }
                    }
                }
                Section {
                    ForEach(model.entries, id: \.persistentModelID) { entry in
                        CheckInRow(entry: entry)
                            .accessibilityIdentifier("saved-alertness")
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { removing = entry }
                            }
                    }
                } header: { ListCaption { Text("Saved check-ins · \(model.entries.count)") } }
                footer: { ListCaption {
                    Text("Each estimate stays as it was when you saved the rating. Swipe to delete an entry.")
                } }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayLogChanged)) { _ in model.refreshJournal() }
        .navigationTitle("Check-in history")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { try model.load() } catch { problem = error.localizedDescription }
        }
        .alert("Delete check-in?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { entry in
            Button("Delete check-in", role: .destructive) {
                do { try model.remove(entry) } catch { problem = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("This removes the rating and saved forecast. Your sleep log stays the same.") }
        .alert("Couldn’t update history", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

private struct CheckInRow: View {
    let entry: AlertnessCheck

    var body: some View {
        let zone = TimeZone(identifier: entry.zone) ?? .current
        let format = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: zone)
        HStack(alignment: .top, spacing: Spacing.m) {
            Text("\(entry.rating)")
                .font(Typography.statNumeral)
                .frame(minWidth: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.recordedAt.formatted(format) + (zone == .current ? "" : " · " + entry.zone))
                    .font(.caption).foregroundStyle(Palette.secondaryText)
                Text("\(entry.rating) · \(sleepinessLabel(entry.rating))").font(.headline)
                if let fraction = entry.restedFraction {
                    Text("Predicted energy · \(fraction.formatted(.percent.precision(.fractionLength(0)))) of rested peak")
                    if entry.limitedHistory { Text("Limited sleep history").font(.caption).foregroundStyle(Palette.secondaryText) }
                } else {
                    Text("No waking forecast available").foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

private struct ComparisonSection: View {
    let summary: AlertnessComparison

    var body: some View {
        Section {
            if summary.pairs == 0 {
                Text("Save two different ratings at least five minutes apart during the same waking forecast to compare changes.")
            } else {
                Text("Which estimate followed how you felt?").font(.headline)
                LabeledContent("Pairs compared", value: "\(summary.pairs)")
                LabeledContent("Waking days", value: "\(summary.daysCompared)")
                outcome("Energy forecast", summary.forecast)
                outcome("Time of day alone", summary.clock)
                if summary.limitedPairs > 0 {
                    Text("Pairs with limited sleep history · \(summary.limitedPairs)")
                }
            }
            if summary.missing > 0 { Text("Check-ins without a forecast · \(summary.missing)") }
            if summary.overlapping > 0 { Text("Overlapping check-ins skipped · \(summary.overlapping)") }
            if summary.sameRating > 0 { Text("Unchanged ratings skipped · \(summary.sameRating)") }
            if summary.settingsChanges > 0 { Text("Skipped after a settings change · \(summary.settingsChanges)") }
            if summary.estimatePairs > 0 {
                Text("Did short-term estimates help?").font(.headline)
                Text("\(summary.estimatePairs) pairs across \(summary.estimateDays) waking days · \(summary.estimateLimited) with limited history")
                outcome("With short-term estimates", summary.withEstimates)
                outcome("Sleep and rhythm alone", summary.sleepOnly)
                Text("Only pairs where the two forecasts disagreed about direction, including ties. Other pairs can’t tell them apart.")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
            if summary.pairedClocks > 0 {
                Text("Which timing fit your ratings?").font(.headline)
                Text("\(summary.pairedClocks) pairs across \(summary.pairedClockDays) waking days · \(summary.pairedClockLimited) with limited history")
                outcome("Morning or evening answer", summary.ratedType)
                outcome("Usual sleep midpoint", summary.midpoint)
                Text("Both forecasts use the same sleep history. These counts describe changes in how you felt. They can’t measure your body clock.")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            } else {
                Text("To compare timing, we need your morning or evening answer, recorded nights and a change in ratings with both predictions saved.")
            }
            DisclosureGroup("How we compare") {
                Text("We compare changes between consecutive ratings. If you felt sleepier, a lower alertness prediction counts as a match. Both estimates use the same pairs and unrounded values.")
                Text("The clock estimate uses a fixed daily rhythm without your sleep history. We compare only within the same waking day, time zone, model version, nightly target and fall-asleep allowance. A missing forecast breaks the sequence.")
                Text("A tie means the prediction was identical at both times. A small change can count even when rounded percentages look the same.")
                Text("The same check-in can appear in two pairs. Which times you choose and seeing a forecast first can influence the results. These counts can’t prove personal accuracy.")
            }
        } header: { ListCaption { Text("Changes in alertness") } }
    }

    private func outcome(_ title: String, _ counts: AlertnessComparison.Counts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text("\(counts.matched) matched · \(counts.reversed) opposite · \(counts.tied) tied")
                .font(.subheadline).monospacedDigit().foregroundStyle(Palette.secondaryText)
        }.accessibilityElement(children: .combine)
    }
}

#Preview("Alertness check-in") {
    let env = AppEnvironment.preview()
    NavigationStack { AlertnessCheckView(model: AlertnessChecks(environment: env)) }
        .environment(Dashboard(environment: env))
}

#if DEBUG
#Preview("History") {
    NavigationStack { AlertnessHistoryView(model: AlertnessChecks(environment: .previewWithCheckIns())) }
}

#Preview("No history or motion access") {
    let motion = FakeMotionHistoryProvider()
    let env = AppEnvironment.preview(.empty, motion: motion)
    NavigationStack { AlertnessHistoryView(model: AlertnessChecks(environment: env)) }
        .onAppear { motion.authorization = .denied }
}
#endif

private struct JournalComparisonRow: View {
    let item: AlertnessChecks.JournalPair

    var body: some View {
        let pair = item.pair
        let zone = TimeZone(identifier: pair.zone) ?? .current
        let format = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: zone)
        let time = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)
        VStack(alignment: .leading, spacing: 6) {
            Text(pair.start.formatted(format) + (zone == .current ? "" : " · " + pair.zone))
                .font(.caption).foregroundStyle(Palette.secondaryText)
            Text("Sleepiness · \(pair.before) → \(pair.after)").font(.headline)
            ForEach(item.events, id: \.id) { event in
                if case .activity(let kind, let date) = event.content {
                    let dose = event.caffeineMG.map { " · \($0) mg" } ?? ""
                    Label(date.formatted(time) + " · " + kind.title + dose, systemImage: kind.symbol)
                }
            }
            Text("Next rating · " + pair.end.formatted(format))
            switch pair.prediction {
            case .orderedAscending: Text("Forecast expected more sleepiness")
            case .orderedDescending: Text("Forecast expected less sleepiness")
            case .orderedSame: Text("Forecast expected no change")
            }
            if pair.limited { Text("Limited sleep history").foregroundStyle(Palette.secondaryText) }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
