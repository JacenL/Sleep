import SleepScience
import SwiftUI

struct InsightsView: View {
    @Environment(Dashboard.self) private var dashboard

    @AppStorage("openOnInsights") private var checkInFirst = false

    var body: some View {
        TabScreen(title: "Insights") {
            if let data = dashboard.snapshot, !data.recorded.isEmpty {
                if checkInFirst { CheckInCard() }
                averages(data)
                TimingCard(schedule: data.forecast?.schedule, regularity: data.regularity)
                WeekdayCard(days: data.days)
                DebtCard(ledger: data.ledger, showsChanges: true)
                if let trend = data.shortNights { ShortNightCard(trend: trend) }
                if !checkInFirst { CheckInCard() }
            } else {
                EmptyHistory()
                CheckInCard()
            }
            RowLinks {
                HistoryLink()
                MethodLink()
            }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsLink() } }
    }

    private func averages(_ data: Dashboard.Snapshot) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle("Average sleep")
                DurationText(data.recorded.reduce(0) { $0 + $1.totalSleep } / Double(data.recorded.count), size: 44)
                Text("a day over \(data.recorded.count) of the last 14 days, naps included")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                NightBars(nights: data.recent.map(NightSummary.init), includesNaps: true)
                    .padding(.vertical, Spacing.m)
                Text(caption(data)).font(.caption).foregroundStyle(Palette.secondaryText)
            }
        }
    }

    private func caption(_ data: Dashboard.Snapshot) -> String {
        let estimated = data.recorded.count { $0.containsEstimatedSleep || $0.noSleepDetected }
        return ["Tap a bar for that day.",
                estimated == data.recorded.count ? "All of these are estimates of time in bed." : estimated > 0 ? "Striped bars include estimates." : nil,
                data.recorded.contains(where: \.noSleepDetected) ? "Includes nights the phone estimated as zero sleep." : nil]
            .compactMap(\.self).joined(separator: " ")
    }
}

/// When you usually sleep, and how steady that is.
private struct TimingCard: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let schedule: HabitualSchedule?
    let regularity: SleepRegularity.Result?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let schedule, !schedule.isDefault {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        CardTitle("Your usual night")
                        let layout = size.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
                            : AnyLayout(HStackLayout(spacing: Spacing.m))
                        layout {
                            figure("Typical bedtime", schedule.onset.description, icon: "moon.stars.fill", tint: Palette.sleep)
                            figure("Typical wake", schedule.wake.description, icon: "sunrise.fill", tint: Palette.energyHigh)
                        }
                        Text("The middle value of your latest \(schedule.daysUsed) recorded nights.")
                            .font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                    Divider()
                }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    CardTitle("Sleep regularity")
                    if let regularity {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(regularity.index.formatted(.number.precision(.fractionLength(0)))).font(Typography.largeNumeral)
                            Text("of 100").font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }.accessibilityElement(children: .combine)
                        RegularityScale(value: regularity.index)
                        Text("100 would mean you slept and woke at the same times every day. Worked out minute by minute across \(regularity.daysUsed) days, counting time in bed as sleep.")
                            .font(.footnote).foregroundStyle(Palette.secondaryText)
                    } else {
                        Text("Shows up once seven complete days have data, some of them back to back.")
                            .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                }
            }
        }
    }

    private func figure(_ title: String, _ value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !size.isAccessibilitySize {
                IconBadge(systemName: icon, tint: tint, size: 28, symbolSize: 13)
            }
            Text(value).font(Typography.statNumeral)
            Text(title).font(.caption).foregroundStyle(Palette.secondaryText)
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.inset, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A plain calibrated ruler from 0 to 100. No zones or colours, because no cutoff for this index is established.
private struct RegularityScale: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    let value: Double

    var body: some View {
        let fraction = min(1, max(0, value / 100))
        VStack(spacing: 4) {
            GeometryReader { geo in
                let x = geo.size.width * (shown || reduceMotion ? fraction : 0)
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.inset).frame(height: 10)
                    // Calibrated quarter ticks.
                    ForEach([0.25, 0.5, 0.75], id: \.self) { mark in
                        Rectangle()
                            .fill(Palette.secondaryText.opacity(0.24))
                            .frame(width: 1, height: 10)
                            .offset(x: geo.size.width * mark)
                    }
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Palette.sleep.opacity(0.65), Palette.sleep],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: max(10, x), height: 10)
                    Circle()
                        .fill(Palette.surface)
                        .overlay(Circle().strokeBorder(Palette.sleep, lineWidth: 2.5))
                        .frame(width: 14, height: 14)
                        .offset(x: min(max(0, x - 7), max(0, geo.size.width - 14)))
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.75), value: shown)
            }
            .frame(height: 14)
            HStack {
                Text("0")
                Spacer()
                Text("50")
                Spacer()
                Text("100")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Palette.secondaryText.opacity(0.75))
        }
        .padding(.vertical, Spacing.xs)
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

/// The mean night for each day you woke up on. Plain averages, shown only once every weekday has been seen twice.
struct WeekdayAverages: Equatable {
    struct Entry: Equatable { let weekday: Int; let average: TimeInterval }
    let entries: [Entry]
    let nights: Int

    init?(days: [SleepDay], calendar: Calendar) {
        let nights = days.map(NightSummary.init).filter { $0.duration != nil }
        let groups = Dictionary(grouping: nights) { calendar.component(.weekday, from: $0.id) }
        guard groups.count == 7, groups.values.allSatisfy({ $0.count >= DisplayConventions.minimumNightsPerWeekday }) else { return nil }
        self.nights = nights.count
        entries = (0..<7).map { offset in
            let weekday = (calendar.firstWeekday - 1 + offset) % 7 + 1
            let group = groups[weekday]!
            return Entry(weekday: weekday, average: group.reduce(0) { $0 + $1.duration! } / Double(group.count))
        }
    }
}

private struct WeekdayCard: View {
    @Environment(\.dynamicTypeSize) private var size
    let days: [SleepDay]

    var body: some View {
        let calendar = Calendar.current
        if let week = WeekdayAverages(days: days, calendar: calendar) {
            let most = week.entries.map(\.average).max() ?? 1
            Card {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        CardTitle("By day of the week")
                        Text("Average night before each day, over \(week.nights) nights")
                            .font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                    VStack(spacing: Spacing.s) {
                        ForEach(week.entries, id: \.weekday) { entry in
                            HStack(spacing: Spacing.m) {
                                Text(calendar.shortStandaloneWeekdaySymbols[entry.weekday - 1])
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Palette.secondaryText)
                                    .frame(minWidth: 38, alignment: .leading)
                                if !size.isAccessibilitySize {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Palette.inset).frame(height: 9)
                                            Capsule()
                                                .fill(LinearGradient(
                                                    colors: [Palette.sleep.opacity(0.75), Palette.sleep],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                ))
                                                .frame(width: max(9, geo.size.width * entry.average / max(most, 1)), height: 9)
                                        }
                                        .frame(maxHeight: .infinity)
                                    }.frame(height: 12)
                                } else { Spacer() }
                                Text(Formatting.duration(entry.average))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .frame(minWidth: 74, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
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
                SkyMarker(sky: Sky(.dusk), date: .now, isEmphasized: true)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("How alert do you feel?").font(.headline)
                    Text("Alertness check-in · takes a few seconds")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white)
            .padding(Spacing.card)
            .background(SkyBackground(sky: Sky(.dusk), starDepth: 0.85))
            .clipShape(.rect(cornerRadius: Spacing.cardCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Spacing.cardCornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("Alertness check-in")
    }
}

struct MethodLink: View {
    var body: some View {
        NavigationLink {
            CozyList {
                Section("What these numbers are") {
                    Text("The aim is the most accurate number we can give you, not only the ones a single study spells out. Each one is of three kinds, and this screen says which: a published model, our own best estimate from study results, or a way of presenting something that isn’t a measurement at all.")
                    Text("A best estimate is named wherever it appears, with how sure we are about it. Nothing here is a measurement of how alert you are, and none of it is medical or safety advice.")
                    Text("Two numbers below are our own best estimate: how much of your time in bed you were asleep, and what happened on a night your phone missed. Both are marked. Everything else is a published model or a presentation choice. Sleep stages and alarms timed to sleep cycles stay out: a phone on a nightstand can’t see them, so guessing would make the app less accurate, not more.")
                }
                Section("Phone estimates") {
                    Text("Stillness and steps suggest when your phone was put down. This method estimates time in bed and hasn’t been validated against a sleep study. Quiet time awake can look like sleep. If there’s enough history but no long still stretch, the app may count zero sleep. Open the night in Sleep to clear an incorrect estimate or add an entry.")
                    Text("Nudges lasting a few seconds are ignored. Sometimes your phone reports movement it can’t name. We treat 15 minutes or more of that without steps as still, because a phone lying in bed often looks that way. That’s our assumption, based on only a few nights.")
                    Text("Having Sleep open in the evening counts as being up, so a night can’t start before you last had it open. Evening means until an hour after your usual bedtime, or within an hour of when the night seemed to start. Opening it later in the night changes nothing. The app keeps these times for a few days, only on this iPhone.")
                    Text("An unknown motion interval can connect two still periods if no steps intervene. Leaving your phone behind can make a night look longer. Using it in bed or sleeping in a moving vehicle can shorten the estimate.")
                    Text("With fewer than five recorded nights we use 11 PM to 7 AM as the default schedule.")
                }
                Section("Time asleep — our best estimate") {
                    Text("Your phone can tell when it stopped moving. It can’t tell whether you were asleep. Everything automatic here measures time in bed, while your nightly target, your sleep debt and the energy forecast are all about sleep.")
                    Text("So we estimate: we count 86% of an estimated night as sleep, and keep the waking time, which the phone sees most clearly. The figure comes from a 2019 review of 169 sleep-laboratory studies of 5,273 healthy adults, where sleep efficiency averaged 85.7%, somewhere between 84.8% and 86.6%. Under 35 it was nearer 89%, and we don’t ask your age.")
                    Text("Eight hours in bed comes to about 6 h 50 min asleep, which raises your sleep debt. Hours you type in yourself count in full. It is an average of other people, not a measurement of you: on any given night you may have slept more or less of the time you were in bed. Any time you allow for falling asleep is credited back first, so it is never counted twice.")
                }
                Section("A night your phone missed — our best estimate") {
                    Text("When a night between two recorded ones has no data at all, we assume you slept your usual night: the middle time asleep of up to 14 recorded nights, at your usual times. The debt moves with it. We used to assume you hit your target, which invented sleep for anyone who habitually sleeps less than they aim for.")
                    Text("This needs seven recorded nights out of the last 14. With fewer, the forecast assumes your target and the debt skips the night. The same goes for days before your first recorded night, when the app wasn’t watching.")
                    Text("The forecast also assumes your usual night when the latest one isn’t recorded yet. The debt waits until a later night is known.")
                    Text("Nothing can check a night nobody recorded, so these days stay marked as unknown and the figures they feed stay low confidence. Adding the night yourself replaces the guess.")
                }
                Section("Sleep plan") {
                    Text("The planner uses your median wake time from the last 14 calendar days once at least five have a main sleep interval. Until then, it can use your usual wake time from setup. You can choose a fixed time or make exceptions by weekday.")
                    Text("We count back from waking by your nightly target and any time you allow for falling asleep. This leaves time for sleep. It can’t tell when your body will be ready to sleep. Wake preferences leave recorded sleep and predicted energy unchanged. Editing your nightly target changes the forecast and debt.")
                }
                Section("Predicted energy") {
                    Text("The three-process model estimates alertness from sleep history and daily rhythms. It leaves out grogginess just after waking and may miss an afternoon dip or evening peak. Avoid using this forecast for safety decisions.")
                    Text("If you say whether you’re a morning or evening person, the model uses the daily rhythm published for that group. In the study behind the model, this fitted people’s own ratings a little better. It’s still a group average.")
                    Text("Without an answer, the model shifts your daily rhythm using your typical sleep midpoint. This is an approximation.")
                    Text("The model can understate the effects of repeated short nights, which Insights estimates separately. It doesn’t account for caffeine, illness or light exposure.")
                    Text("A nap counts once it has a wake time. Naps logged by length alone, meals, caffeine, exercise and planned rests stay in Day log and change no numbers.")
                    Text("The percentage compares predicted alertness above the model’s minimum with a simulated rested peak on the same scale. We cap it at 105%. This is a display choice. It can’t measure performance.")
                    Text("Times are estimates sampled every five minutes. Wind down is a reminder 90 minutes before planned bedtime, or usual bedtime when there’s no plan for that night. It doesn’t predict hormone levels.")
                }
                Section("Estimated debt") {
                    Text("Over 14 days, each shortfall adds to the balance. Extra sleep reduces it. The balance starts at zero, stays above or at zero and is capped at seven nights of your target. A zero balance doesn’t guarantee recovery.")
                }
                Section("Repeated short nights") {
                    Text("The predicted energy curve levels off after a few short nights. In lab studies people kept getting slower for two weeks. This card uses a second published model, built from studies like those. The two use different scales, so it changes neither your energy nor your debt.")
                    Text("A slow reaction takes more than half a second on a 10-minute reaction test. We average the prediction from 2 to 14 hours after waking and show the difference from eight hours in bed every night. The authors advise against using the model as an absolute level.")
                    Text("It counts time in bed over the last \(Dashboard.historyDays) days and assumes eight hours a night before that. Missing nights also count as eight hours, so the figure can come out too low. It leaves out your nightly target, whether you’re a morning or evening person, travel and caffeine.")
                }
                Section("Further reading") {
                    Link("CDC · Sleep duration by age", destination: URL(string: "https://www.cdc.gov/sleep/about/index.html")!)
                    Link("Sleep timing and regularity", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/37684151/")!)
                    Link("Ingre et al. · Alertness modeling", destination: URL(string: "https://doi.org/10.1371/journal.pone.0108679")!)
                    Link("Phillips et al. · Sleep regularity", destination: URL(string: "https://doi.org/10.1038/s41598-017-03171-4")!)
                    Link("McCauley et al. · Model of repeated short nights", destination: URL(string: "https://doi.org/10.5665/sleep.3246")!)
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
