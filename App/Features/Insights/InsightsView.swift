import SwiftUI
import SleepScience

struct InsightsView: View {
    @Environment(Dashboard.self) private var dashboard

    @AppStorage("openOnInsights") private var checkInFirst = false

    var body: some View {
        ScreenScaffold(title: "Insights") {
            if let data = dashboard.snapshot, !data.recorded.isEmpty {
                if checkInFirst { CheckInCard() }
                averages(data)
                if !checkInFirst { CheckInCard() }
                DebtCard(ledger: data.ledger, showsChanges: true)
                regularity(data.regularity)
            } else {
                EmptyHistory()
                CheckInCard()
            }
            if let data = dashboard.snapshot { SleepPlanLink(data: data) }
            RowLinks {
                if let data = dashboard.snapshot, !data.recorded.isEmpty { SetupButton() }
                ReminderLink(environment: dashboard.environment)
                NavigationLink {
                    TrackingChecksView(model: TrackingChecks(environment: dashboard.environment))
                } label: {
                    Label("Check phone estimates", systemImage: "iphone.gen3")
                }
                MethodLink()
            }
        }
    }

    private func averages(_ data: Dashboard.Snapshot) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Average sleep")
                let mean = data.recorded.reduce(0) { $0 + $1.totalSleep } / Double(data.recorded.count)
                Text(Formatting.duration(mean)).font(Typography.largeNumeral)
                Text("Including naps · \(data.recorded.count) of the last 14 days")
                    .foregroundStyle(Palette.secondaryText).font(.subheadline)
                NightBars(nights: data.recent.map(NightSummary.init), includesNaps: true)
                    .padding(.vertical, 12)
                if let schedule = data.forecast?.schedule, !schedule.isDefault {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Spacing.m) { typical(schedule) }
                        VStack(spacing: Spacing.m) { typical(schedule) }
                    }.padding(.top, Spacing.m)
                    Text("Medians of your latest \(schedule.daysUsed) recorded nights.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.xs)
                }
                if data.recorded.contains(where: \.noSleepDetected) {
                    Text("Includes nights the phone estimated as zero sleep.").font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                if data.recorded.contains(where: \.containsEstimatedSleep) {
                    Text("Striped bars include estimated time in bed.").font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                Divider().padding(.top, Spacing.m)
                NightlyHistoryLink().padding(.top, Spacing.s)
            }
        }
    }

    @ViewBuilder private func typical(_ schedule: HabitualSchedule) -> some View {
        tile("moon.fill", Palette.sleep, "Typical bedtime", schedule.onset.description)
        tile("sun.max.fill", Palette.energyHigh, "Typical wake", schedule.wake.description)
    }

    private func tile(_ symbol: String, _ tint: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.headline.monospacedDigit())
                Text(title).font(.caption).foregroundStyle(Palette.secondaryText)
            }.fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .padding(10).background(tint.opacity(0.08), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func regularity(_ result: SleepRegularity.Result?) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Sleep regularity")
                if let result {
                    Text(result.index.formatted(.number.precision(.fractionLength(0)))).font(Typography.largeNumeral)
                    Text("100 would mean you slept and woke at the same times every day.")
                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    Text("Compared minute by minute, 24 hours apart, across \(result.daysUsed) days. Time in bed counts as sleep.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.xs)
                } else {
                    Text("Shows up once seven complete days have data, some of them back to back.")
                        .foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}

/// An invitation, not a prompt: rating is always optional.
private struct CheckInCard: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        NavigationLink {
            AlertnessCheckView(model: AlertnessChecks(environment: dashboard.environment))
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sun.haze.fill").font(.title2).foregroundStyle(SkyMoment.dusk.glow)
                    .frame(width: 46, height: 46).background(.white.opacity(0.12), in: .circle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("How alert do you feel?").font(.headline)
                    Text("Alertness check-in · takes a few seconds").font(.subheadline)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).foregroundStyle(.white)
            .padding(Spacing.card)
            .background(SkyBackground(moment: .dusk))
            .clipShape(.rect(cornerRadius: Spacing.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("Alertness check-in")
    }
}

struct MethodLink: View {
    var body: some View {
        NavigationLink {
            CozyList {
                Section("Phone estimates") {
                    Text("Stillness and steps suggest when your phone was put down. This method estimates time in bed and hasn’t been validated against a sleep study. Quiet time awake can look like sleep. If there’s enough history but no long still stretch, the app may count zero sleep. Open the night in Sleep to clear an incorrect estimate or add an entry.")
                    Text("Nudges lasting a few seconds are ignored. Sometimes your phone reports movement it can’t name. We treat 15 minutes or more of that without steps as still, because a phone lying in bed often looks that way. That’s our assumption, based on only a few nights.")
                    Text("An unknown motion interval can connect two still periods if no steps intervene. Leaving your phone behind can make a night look longer. Using it in bed or sleeping in a moving vehicle can shorten the estimate.")
                    Text("Missing nights use your target duration ending at your usual wake time for the forecast. With fewer than five recorded nights we use 11 PM to 7 AM as the default schedule.")
                }
                Section("Sleep plan") {
                    Text("The planner uses your median wake time from the last 14 calendar days once at least five have a main sleep interval. Until then, it can use your usual wake time from setup. You can choose a fixed time or make exceptions by weekday.")
                    Text("We count back from waking by your nightly target and any time you allow for falling asleep. This leaves time for sleep. It can’t tell when your body will be ready to sleep. Wake preferences leave recorded sleep and predicted energy unchanged. Editing your nightly target changes the forecast and debt.")
                }
                Section("Predicted energy") {
                    Text("The three-process model estimates alertness from sleep history and daily rhythms. It leaves out grogginess just after waking and may miss an afternoon dip or evening peak. Avoid using this forecast for safety decisions.")
                    Text("If you say whether you’re a morning or evening person, the model uses the daily rhythm published for that group. In the study behind the model, this fitted people’s own ratings a little better. It’s still a group average.")
                    Text("Without an answer, the model shifts your daily rhythm using your typical sleep midpoint. This is an approximation.")
                    Text("The model can understate the effects of repeated short nights and doesn’t account for caffeine, illness or light exposure.")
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
            }
            .navigationTitle("How it works").navigationBarTitleDisplayMode(.inline)
        } label: { Label("How this is calculated", systemImage: "info.circle") }
    }
}

#Preview { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview())) }
