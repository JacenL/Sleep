import SleepScience
import SwiftUI

struct SleepView: View {
    @Environment(Dashboard.self) private var dashboard
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        let latest = dashboard.snapshot.flatMap { data in data.days.last(where: \.hasNightData) ?? data.days.last(where: \.hasData) }
        TabScreen(title: "Sleep", ceiling: latest == nil ? nil : Sky(.night).top) {
            if let data = dashboard.snapshot, let latest {
                NightHero(day: latest, isToday: latest.day == data.days.last?.day, need: data.ledger.sleepNeedHours,
                          allowance: data.allowance)
            }
        } content: {
            if let data = dashboard.snapshot, latest != nil {
                JournalBar()
                NightsCard(data: data)
                HistoryCard(data: data)
                if !data.recorded.isEmpty { DebtCard(ledger: data.ledger) }
            } else {
                JournalBar()
                EmptyHistory()
                if dashboard.snapshot != nil { RowLinks { HistoryLink() } }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Add", systemImage: "plus") { adding = true }
                SettingsLink()
            }
        }
        .sheet(isPresented: $adding) {
            EntryEditorView(target: .new) { start, end in
                do {
                    try dashboard.environment.manual.add(start: start, end: end)
                    Task {
                        do { try await dashboard.environment.runDetection() }
                        catch { self.error = error.localizedDescription }
                        await dashboard.refresh()
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
        .alert("Couldn’t save", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

/// The latest night: the moon arcs cleanly above the night's duration and bed/wake span.
private struct NightHero: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false
    let day: SleepDay
    let isToday: Bool
    let need: Double
    /// Time allowed for falling asleep, already off the recorded night.
    var allowance: TimeInterval = 0

    private let sky = Sky(.night)

    var body: some View {
        let night = NightSummary(day: day)
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: {
            VStack(spacing: Spacing.m) {
                if !type.isAccessibilitySize, night.firstBed != nil {
                    // The arc sits cleanly above the numbers so text and moon never collide.
                    OnArc(progress: risen || reduceMotion ? 0.5 : 0.08) {
                        Moon(date: day.day, size: 42)
                    }
                    .frame(height: 100)
                    .padding(.horizontal, 48)
                    .padding(.top, 24)
                }
                figures(night)
                if let bed = night.firstBed, let wake = night.lastWake {
                    let layout = type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
                    layout {
                        end("Bedtime", bed, .leading)
                        if !type.isAccessibilitySize {
                            Capsule()
                                .fill(LinearGradient(
                                    colors: [.white.opacity(0.08), .white.opacity(0.28), .white.opacity(0.08)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(height: 1)
                                .accessibilityHidden(true)
                        }
                        end("Wake-up", wake, type.isAccessibilitySize ? .leading : .trailing)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.top, Spacing.xs)
                }
                Text(source(night))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.84))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.top, Spacing.xs)
                    .padding(.bottom, 26)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .background { HeroSky(sky: sky, starDepth: 0.68) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("last-night")
        .accessibilityHint("Review or edit this night")
        .onAppear { withAnimation(.smooth(duration: 1.25)) { risen = true } }
    }

    private func figures(_ night: NightSummary) -> some View {
        VStack(spacing: 6) {
            Text(isToday ? "Last night" : "Latest night · " + Formatting.day(day.day))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.82))
            if let duration = night.duration, !(duration == 0 && night.firstBed == nil) {
                // The big figure is the night as recorded, so it agrees with the times below it.
                // The bar and the caption compare sleep with a target that means sleep (3.2).
                let asleep = night.asleep(allowance: allowance) ?? duration
                let progress = need > 0 ? min(1, max(0, asleep / (need * 3600))) : 0
                DurationText(duration, size: 54)
                VStack(spacing: 6) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                        .frame(width: 144, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(LinearGradient(
                                    colors: [Color(hex: 0x8FA8FF), Color(hex: 0xFFE3AD)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(width: max(4, 144 * (risen || reduceMotion ? progress : 0)))
                                .animation(.smooth(duration: 0.9), value: risen)
                        }
                        .accessibilityHidden(true)
                    Text(asleep < duration
                         ? "about " + Formatting.duration(asleep) + " asleep, of your "
                            + Formatting.duration(need * 3600) + " target"
                         : "of your " + Formatting.duration(need * 3600) + " target")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                        .multilineTextAlignment(.center)
                }
            } else {
                Text(day.nightStatus)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, Spacing.s)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .accessibilityElement(children: .combine)
    }

    private func end(_ title: String, _ date: Date, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(Formatting.time(date)).font(Typography.statNumeral)
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.88))
        }
        .accessibilityElement(children: .combine)
    }

    private func source(_ night: NightSummary) -> String {
        if day.mainSleep.isEmpty { return day.noSleepMarked ? "Tap to change this night" : "Tap to add your sleep" }
        return night.estimated ? "Estimated time in bed · " + night.source : night.source
    }
}

/// The sky behind a hero. It reaches up behind the bar so the stars don't stop at its edge.
struct HeroSky: View {
    static let overscan: CGFloat = 130
    let sky: Sky
    var starDepth = 0.65
    var focusX: Double? = nil

    var body: some View {
        SkyBackground(sky: sky, starDepth: starDepth, focusX: focusX)
            .clipShape(.rect(bottomLeadingRadius: Spacing.heroCornerRadius, bottomTrailingRadius: Spacing.heroCornerRadius, style: .continuous))
            .padding(.top, -Self.overscan)
    }
}

/// Carries its content along a shallow celestial arc above the hero numbers.
private struct OnArc<Content: View>: View, Animatable {
    var progress: Double
    @ViewBuilder let content: Content

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let point = position(at: progress, in: geo.size)
            ZStack {
                ArcPath()
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.06), .white.opacity(0.36), .white.opacity(0.06)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1, 6])
                    )
                content.position(point)
            }
        }
        .accessibilityHidden(true)
    }

    private func position(at t: Double, in size: CGSize) -> CGPoint {
        let clamped = min(1, max(0, t))
        let angle = Double.pi * (1 - clamped)
        let x = size.width * (0.06 + 0.88 * (1 + cos(angle)) / 2)
        let y = size.height * (0.90 - 0.62 * sin(angle))
        return CGPoint(x: x, y: y)
    }

    private struct ArcPath: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                let points = (0...60).map { step -> CGPoint in
                    let angle = Double.pi * (1 - Double(step) / 60)
                    return CGPoint(
                        x: rect.width * (0.06 + 0.88 * (1 + cos(angle)) / 2),
                        y: rect.height * (0.90 - 0.62 * sin(angle))
                    )
                }
                path.addLines(points)
            }
        }
    }
}

struct DayLink<Label: View>: View {
    @Environment(Dashboard.self) private var dashboard
    let day: SleepDay
    @ViewBuilder let label: Label
    var body: some View {
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: { label }
        .accessibilityIdentifier("day-" + day.day.formatted(.iso8601.year().month().day()))
    }
}

#Preview { NavigationStack { SleepView() }.environment(Dashboard(environment: .preview())) }
