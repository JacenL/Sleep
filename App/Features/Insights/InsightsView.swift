import SwiftUI
import SleepScience

struct InsightsView: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        ScreenScaffold(title: "Insights") {
            NavigationLink {
                AlertnessCheckView(model: AlertnessChecks(environment: dashboard.environment))
            } label: {
                Card {
                    HStack {
                        Label("Alertness check-in", systemImage: "sun.haze")
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            if let data = dashboard.snapshot, !data.recorded.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Last 14 days").font(.headline)
                        let mean = data.recorded.reduce(0) { $0 + $1.totalSleep } / Double(data.recorded.count)
                        Text(Formatting.duration(mean)).font(Typography.largeNumeral)
                        Text("Daily average including naps · \(data.recorded.count) days with night data")
                            .foregroundStyle(Palette.secondaryText).font(.subheadline)
                        if data.recorded.contains(where: \.containsEstimatedSleep) {
                            Text("Includes estimated time in bed.").font(.footnote)
                        }
                        if data.recorded.contains(where: \.noSleepDetected) {
                            Text("Includes nights the phone estimated as zero sleep.").font(.footnote)
                        }
                        if let schedule = data.forecast?.schedule, !schedule.isDefault {
                            Divider()
                            LabeledContent("Typical bedtime", value: schedule.onset.description)
                            LabeledContent("Typical wake", value: schedule.wake.description)
                            Text("Median times from the latest \(schedule.daysUsed) nights with a main sleep interval. These can span more than 14 days.").font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sleep regularity").font(.headline)
                        if let result = data.regularity {
                            Text(result.index.formatted(.number.precision(.fractionLength(0)))).font(Typography.largeNumeral)
                            Text("Compared \(result.minutePairs) minute pairs across \(result.daysUsed) days. A value of 100 means every compared pair matched.")
                        } else {
                            Text("Available once at least seven complete days have data, including consecutive days.")
                        }
                        Text("We compare the recorded sleep or wake state 24 hours apart. Time in bed counts as sleep. Gaps limit how much we can compare.").font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
                DebtCard(ledger: data.ledger, showsChanges: true)
            } else { EmptyHistory() }
            NavigationLink {
                TrackingChecksView(model: TrackingChecks(environment: dashboard.environment))
            } label: {
                Label("Check phone estimates", systemImage: "iphone.gen3")
            }.padding(.vertical, 8)
            if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            if let data = dashboard.snapshot, !data.recorded.isEmpty { SetupButton() }
            ReminderLink(environment: dashboard.environment).padding(.vertical, 8)
            MethodLink()
        }
    }
}

struct MethodLink: View {
    var body: some View {
        NavigationLink {
            List {
                Section("Phone estimates") {
                    Text("Stillness and steps suggest when your phone was put down. This method estimates time in bed and hasn’t been validated against a sleep study. Quiet time awake can look like sleep. If there’s enough history but no long still stretch, the app may count zero sleep. Open the night in Sleep to clear an incorrect estimate or add an entry.")
                    Text("An unknown motion interval can connect two still periods if no steps intervene. Leaving your phone behind can make a night look longer. Using it in bed or sleeping in a moving vehicle can shorten the estimate.")
                    Text("Missing nights use your target duration ending at your usual wake time for the forecast. With fewer than five recorded nights we use 11 PM to 7 AM as the default schedule.")
                }
                Section("Sleep plan") {
                    Text("The planner uses your median wake time from the last 14 calendar days once at least five have a main sleep interval. Until then, it can use your usual wake time from setup. You can choose a fixed time or make exceptions by weekday.")
                    Text("We count back from waking by your nightly target and any time you allow for falling asleep. This leaves time for sleep. It can’t tell when your body will be ready to sleep. Wake preferences leave recorded sleep and predicted energy unchanged. Editing your nightly target changes the forecast and debt.")
                }
                Section("Predicted energy") {
                    Text("The three-process model estimates alertness from sleep history and daily rhythms. It leaves out grogginess just after waking and may miss an afternoon dip or evening peak. Avoid using this forecast for safety decisions.")
                    Text("The model shifts your daily rhythm using your typical sleep midpoint. This is an approximation. It can understate the effects of repeated short nights and doesn’t account for caffeine, illness or light exposure.")
                    Text("The percentage compares predicted alertness above the model’s minimum with a simulated rested peak on the same scale. We cap it at 105%. This is a display choice. It can’t measure performance.")
                    Text("Times are estimates sampled every five minutes. Wind down is a reminder 90 minutes before planned bedtime, or usual bedtime when there’s no plan for that night. It doesn’t predict hormone levels.")
                }
                Section("Estimated debt") {
                    Text("Over 14 days, each shortfall adds to the balance. Extra sleep reduces it. The balance starts at zero, stays above or at zero and is capped at seven nights of your target. A zero balance doesn’t guarantee recovery.")
                }
                Section("Further reading") {
                    Link("CDC · Sleep duration by age", destination: URL(string: "https://www.cdc.gov/sleep/about/index.html")!)
                    Link("Sleep timing and regularity", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/37684151/")!)
                    Link("Ingre et al. · Alertness modeling", destination: URL(string: "https://doi.org/10.1371/journal.pone.0108679")!)
                    Link("Phillips et al. · Sleep regularity", destination: URL(string: "https://doi.org/10.1038/s41598-017-03171-4")!)
                    Link("Van Dongen et al. · Repeated short nights", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/12683469/")!)
                    Link("Rupp et al. · Sleep history and recovery", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/19294951/")!)
                    Link("Phone tracking and its limitations", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/40811800/")!)
                }
            }.navigationTitle("How it works")
        } label: { Label("How this is calculated", systemImage: "info.circle") }
        .padding(.vertical, 8)
    }
}

#Preview { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview())) }
