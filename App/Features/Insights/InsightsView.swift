import SleepScience
import SwiftUI

struct InsightsView: View {
    @Environment(Dashboard.self) private var dashboard

    @AppStorage("openOnInsights") private var checkInFirst = false

    var body: some View {
        TabScreen(title: "Patterns") {
            if let data = dashboard.snapshot, !data.recorded.isEmpty {
                if checkInFirst { CheckInLink().padding(.bottom, Spacing.block) }
                averages(data)
                if let schedule = data.forecast?.schedule, !schedule.isDefault { UsualNight(schedule: schedule) }
                Regularity(regularity: data.regularity)
                WeekdayBlock(days: data.days)
                DebtBlock(ledger: data.ledger, showsChanges: true)
                if let trend = data.shortNights { ShortNightBlock(trend: trend) }
                if !checkInFirst { CheckInLink().padding(.bottom, Spacing.block) }
            } else {
                EmptyHistory()
                CheckInLink().padding(.bottom, Spacing.block)
            }
            RowLinks {
                HistoryLink()
                MethodLink()
            }
        }
    }

    private func averages(_ data: Dashboard.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Average sleep").font(.title3)
            DurationText(data.recorded.reduce(0) { $0 + $1.totalSleep } / Double(data.recorded.count), size: 60)
            Text("a day over \(data.recorded.count) of the last 14 days, naps included")
                .font(.subheadline).foregroundStyle(Palette.secondaryText)
            NightBars(nights: data.recent.map(NightSummary.init), includesNaps: true)
                .padding(.vertical, Spacing.m)
            Text(caption(data)).font(.footnote).foregroundStyle(Palette.secondaryText)
        }
        .padding(.bottom, Spacing.block)
    }

    private func caption(_ data: Dashboard.Snapshot) -> String {
        let estimated = data.recorded.count { $0.containsEstimatedSleep || $0.noSleepDetected }
        return ["Tap a bar for that day, or hold and slide along them.",
                estimated == data.recorded.count ? "All of these are estimates of time in bed." : estimated > 0 ? "Flecked bars include estimates." : nil,
                data.recorded.contains(where: \.noSleepDetected) ? "Includes nights the phone estimated as zero sleep." : nil]
            .compactMap(\.self).joined(separator: " ")
    }
}

private struct UsualNight: View {
    let schedule: HabitualSchedule

    var body: some View {
        Block {
            VStack(alignment: .leading, spacing: Spacing.s) {
                BlockTitle("Your usual night")
                Text(schedule.onset.description + " to " + schedule.wake.description)
                    .font(Typography.largeNumeral).minimumScaleFactor(0.7)
                Text("The middle bedtime and wake time of your latest \(schedule.daysUsed) recorded nights.")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
            }
        }
    }
}

private struct Regularity: View {
    let regularity: SleepRegularity.Result?

    var body: some View {
        Block {
            VStack(alignment: .leading, spacing: Spacing.s) {
                BlockTitle("Sleep regularity")
                if let regularity {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(regularity.index.formatted(.number.precision(.fractionLength(0)))).font(Typography.largeNumeral)
                        Text("of 100").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }.accessibilityElement(children: .combine)
                    TapeMeasure(value: regularity.index).padding(.vertical, Spacing.xs)
                    Text("100 would mean you slept and woke at the same times every day. Worked out minute by minute across \(regularity.daysUsed) days, counting time in bed as sleep.")
                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                } else {
                    Text("Shows up once seven complete days have data, some of them back to back.")
                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}

/// A tailor’s tape from 0 to 100, pulled out as far as the value. No zones or colours, because no cutoff for this index is established.
private struct TapeMeasure: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulled = false
    let value: Double

    var body: some View {
        let fraction = min(1, max(0, value / 100))
        VStack(alignment: .leading, spacing: 0) {
            Canvas { context, size in
                for step in 0...50 {
                    let x = 1 + (size.width - 2) * CGFloat(step) / 50
                    let height: CGFloat = step % 25 == 0 ? 24 : step % 5 == 0 ? 16 : 8
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 0))
                    tick.addLine(to: CGPoint(x: x, y: height))
                    context.stroke(tick, with: .color(Palette.secondaryText), lineWidth: step % 5 == 0 ? 1.5 : 1)
                }
            }
            .frame(height: 24)
            .background(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().fill(Palette.sleep.opacity(0.32)).frame(width: geo.size.width * (pulled || reduceMotion ? fraction : 0))
                        .overlay(alignment: .trailing) { Rectangle().fill(Palette.sleep).frame(width: 4) }
                }
            }
            HStack {
                Text("0")
                Spacer()
                Text("50")
                Spacer()
                Text("100")
            }
            .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.xs)
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.12)) { pulled = true } }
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

private struct WeekdayBlock: View {
    @Environment(\.dynamicTypeSize) private var size
    let days: [SleepDay]

    var body: some View {
        let calendar = Calendar.current
        if let week = WeekdayAverages(days: days, calendar: calendar) {
            let most = week.entries.map(\.average).max() ?? 1
            Block {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        BlockTitle("By day of the week")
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
                                        SleepBar(stitch: 7).frame(width: max(8, geo.size.width * entry.average / max(most, 1)))
                                    }.frame(height: 14)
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
private struct CheckInLink: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        NavigationLink {
            AlertnessCheckView(model: AlertnessChecks(environment: dashboard.environment))
        } label: {
            Patch {
                HStack(spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("How alert do you feel?").font(Typography.rowNumeral)
                        Text("Alertness check-in. It takes a few seconds.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Chevron()
                }
                .multilineTextAlignment(.leading).foregroundStyle(Color.primary)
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
                Section(titled: "What these numbers are") {
                    Text("The aim is the most accurate number we can give you, not only the ones a single study spells out. Each one is of three kinds, and this screen says which: a published model, our own best estimate from study results, or a way of presenting something that isn’t a measurement at all.")
                    Text("A best estimate is named wherever it appears, with how sure we are about it. Nothing here is a measurement of how alert you are, and none of it is medical or safety advice.")
                    Text("Two numbers below are our own best estimate: how much of your time in bed you were asleep, and what happened on a night your phone missed. Both are marked. Everything else is a published model or a presentation choice. Sleep stages and alarms timed to sleep cycles stay out: a phone on a nightstand can’t see them, so guessing would make the app less accurate, not more.")
                }
                Section(titled: "Phone estimates") {
                    Text("Stillness and steps suggest when your phone was put down. This method estimates time in bed and hasn’t been validated against a sleep study. Quiet time awake can look like sleep. If there’s enough history but no long still stretch, the app may count zero sleep. Open that night in Nights to clear an incorrect estimate or add an entry.")
                    Text("Nudges lasting a few seconds are ignored. Sometimes your phone reports movement it can’t name. We treat 15 minutes or more of that without steps as still, because a phone lying in bed often looks that way. That’s our assumption, based on only a few nights.")
                    Text("Having Sleep open in the evening counts as being up, so a night can’t start before you last had it open. Evening means until an hour after your usual bedtime, or within an hour of when the night seemed to start. Opening it later in the night changes nothing. The app keeps these times for a few days, only on this iPhone.")
                    Text("If your phone reports one step but stays still for the full five minutes, we count that stretch as still. This can keep a quiet night together, but it may miss a brief waking.")
                    Text("An unknown motion interval can connect two still periods if no steps intervene. Leaving your phone behind can make a night look longer. Using it in bed or sleeping in a moving vehicle can shorten the estimate.")
                    Text("With fewer than five recorded nights we use 11 PM to 7 AM as the default schedule.")
                }
                Section(titled: "Time asleep — our best estimate") {
                    Text("Your phone can tell when it stopped moving. It can’t tell whether you were asleep. Everything automatic here measures time in bed, while your nightly target, your sleep debt and the energy forecast are all about sleep.")
                    Text("So we estimate: we count 86% of an estimated night as sleep, and keep the waking time, which the phone sees most clearly. The figure comes from a 2019 review of 169 sleep-laboratory studies of 5,273 healthy adults, where sleep efficiency averaged 85.7%, somewhere between 84.8% and 86.6%. Under 35 it was nearer 89%, and we don’t ask your age.")
                    Text("Eight hours in bed comes to about 6 h 50 min asleep, which raises your sleep debt. Hours you type in yourself count in full. It is an average of other people, not a measurement of you: on any given night you may have slept more or less of the time you were in bed. Any time you allow for falling asleep is credited back first, so it is never counted twice.")
                }
                Section(titled: "A night your phone missed — our best estimate") {
                    Text("When a night between two recorded ones has no data at all, we assume you slept your usual night: the middle time asleep of up to 14 recorded nights, at your usual times. The debt moves with it. We used to assume you hit your target, which invented sleep for anyone who habitually sleeps less than they aim for.")
                    Text("This needs seven recorded nights out of the last 14. With fewer, the forecast assumes your target and the debt skips the night. The same goes for days before your first recorded night, when the app wasn’t watching.")
                    Text("The forecast also assumes your usual night when the latest one isn’t recorded yet. The debt waits until a later night is known.")
                    Text("Nothing can check a night nobody recorded, so these days stay marked as unknown and the figures they feed stay low confidence. Adding the night yourself replaces the guess.")
                }
                Section(titled: "Sleep plan") {
                    Text("The planner uses your median wake time from the last 14 calendar days once at least five have a main sleep interval. Until then, it can use your usual wake time from setup. You can choose a fixed time or make exceptions by weekday.")
                    Text("We count back from waking by your nightly target and any time you allow for falling asleep. This leaves time for sleep. It can’t tell when your body will be ready to sleep. Wake preferences leave recorded sleep and predicted energy unchanged. Editing your nightly target changes the forecast and debt.")
                    Text("When you try a different night, we run the same forecast as Today as if that night had happened, counting it as an estimated night in bed. It shows what the model expects from one night, so a run of short nights is worse than it looks here. Trying a night changes nothing you have recorded or planned.")
                }
                Section(titled: "Predicted energy") {
                    Text("The three-process model estimates alertness from sleep history and daily rhythms. It may miss an afternoon dip or evening peak. Avoid using this forecast for safety decisions.")
                    Text("If you say whether you’re a morning or evening person, the model uses the daily rhythm published for that group. In the study behind the model, this fitted people’s own ratings a little better. It’s still a group average.")
                    Text("Without an answer, the model shifts your daily rhythm using your typical sleep midpoint. This is an approximation.")
                    Text("The model can understate the effects of repeated short nights, which Patterns estimates separately. Illness and light exposure aren’t modeled.")
                    Text("A nap counts once it has a wake time. Length-only naps, planned rests and meals don’t adjust energy.")
                    Text("Forecast inputs lets you turn off waking and caffeine estimates separately. Both convert study changes in sleepiness to the alertness scale. That conversion is uncertain and the effects may interact.")
                    Text("A waking study found around 1–3.3 points of extra sleepiness on a nine-point scale. We use one point, fading with a 20-minute time constant. It may be absent after naps.")
                    Text("A simulated driving study found 1.25–1.92 points less sleepiness with 80 mg of coffee. We use the smaller change at one hour, shaped by the unified performance model and capped at 1.92 points across doses. Your benefit could be zero. We don’t estimate tolerance or disrupted sleep.")
                    Text("The percentage compares predicted alertness above the model’s minimum with a simulated rested peak on the same scale. We cap it at 105%. This is a display choice. It can’t measure performance.")
                    Text("The cat on Today sits up, settles or sleeps by that same prediction. It adds no information, and you can change it or send it away in Settings.")
                    Text("Times are estimates sampled every five minutes. Wind down is a reminder 90 minutes before planned bedtime, or usual bedtime when there’s no plan for that night. It doesn’t predict hormone levels.")
                }
                Section(titled: "Estimated debt") {
                    Text("Over 14 days, each shortfall adds to the balance. Extra sleep reduces it. The balance starts at zero, stays above or at zero and is capped at seven nights of your target. A zero balance doesn’t guarantee recovery.")
                }
                Section(titled: "Repeated short nights") {
                    Text("The predicted energy curve levels off after a few short nights. In lab studies people kept getting slower for two weeks. The figure in Patterns uses a second published model, built from studies like those. The two use different scales, so it changes neither your energy nor your debt.")
                    Text("A slow reaction takes more than half a second on a 10-minute reaction test. We average the prediction from 2 to 14 hours after waking and show the difference from eight hours in bed every night. The authors advise against using the model as an absolute level.")
                    Text("It counts time in bed over the last \(Dashboard.historyDays) days and assumes eight hours a night before that. Missing nights also count as eight hours, so the figure can come out too low. It leaves out your nightly target, whether you’re a morning or evening person, travel and caffeine.")
                }
                Section(titled: "Further reading") {
                    Link("CDC · Sleep duration by age", destination: URL(string: "https://www.cdc.gov/sleep/about/index.html")!)
                    Link("Sleep timing and regularity", destination: URL(string: "https://pubmed.ncbi.nlm.nih.gov/37684151/")!)
                    Link("Sleepiness after waking", destination: URL(string: "https://www.mdpi.com/2624-5175/3/2/19")!)
                    Link("Coffee and sleepiness", destination: URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC3382640/")!)
                    Link("Caffeine dose and timing", destination: URL(string: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5020365/")!)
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

#Preview("Typical data") { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview())) }
#Preview("No data") { NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview(.empty))) }
#Preview("Permission denied") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    return NavigationStack { InsightsView() }.environment(Dashboard(environment: .preview(.empty, motion: motion)))
}
