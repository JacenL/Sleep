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
                NightHero(day: latest, isToday: latest.day == data.days.last?.day, need: data.ledger.sleepNeedHours)
            }
        } content: {
            if let data = dashboard.snapshot, latest != nil {
                NightsCard(data: data)
                HistoryCard(data: data)
                if !data.recorded.isEmpty { DebtCard(ledger: data.ledger) }
            } else {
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

/// The latest night: the moon crosses from bedtime to waking, over how long you slept.
private struct NightHero: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false
    let day: SleepDay
    let isToday: Bool
    let need: Double

    private let sky = Sky(.night)

    var body: some View {
        let night = NightSummary(day: day)
        NavigationLink {
            DayDetailView(model: DayDetailModel(record: day, environment: dashboard.environment))
        } label: {
            VStack(spacing: 0) {
                if !type.isAccessibilitySize, night.firstBed != nil {
                    // The arc carries no data of its own. Its ends are the two times printed under them.
                    OnArc(progress: risen || reduceMotion ? 0.5 : 0) { Moon(date: day.day, size: 46) }
                        .frame(height: 118).padding(.horizontal, 44)
                        .padding(.top, 34)
                }
                figures(night)
                    .padding(.top, type.isAccessibilitySize ? Spacing.xl : -44)
                if let bed = night.firstBed, let wake = night.lastWake {
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m)) : AnyLayout(HStackLayout())
                    layout {
                        end("Bedtime", bed, .leading)
                        if !type.isAccessibilitySize { Spacer() }
                        end("Wake-up", wake, type.isAccessibilitySize ? .leading : .trailing)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.xl).padding(.top, Spacing.xl)
                }
                Text(source(night))
                    .font(.footnote).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.xl).padding(.top, Spacing.l).padding(.bottom, 22)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .background { HeroSky(sky: sky, starDepth: 0.7) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("last-night")
        .accessibilityHint("Review or edit this night")
        .onAppear { withAnimation(.smooth(duration: 1.3)) { risen = true } }
    }

    private func figures(_ night: NightSummary) -> some View {
        VStack(spacing: 2) {
            Text(isToday ? "Last night" : "Latest night · " + Formatting.day(day.day))
                .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            if let duration = night.duration, !(duration == 0 && night.firstBed == nil) {
                DurationText(duration, size: 54)
                Text("of your " + Formatting.duration(need * 3600) + " target").font(.subheadline).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
            } else {
                Text(day.nightStatus).font(.title2.weight(.semibold)).multilineTextAlignment(.center).padding(.vertical, Spacing.s)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .accessibilityElement(children: .combine)
    }

    private func end(_ title: String, _ date: Date, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            Text(Formatting.time(date)).font(Typography.statNumeral)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
        }.accessibilityElement(children: .combine)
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
    var starDepth = 0.6

    var body: some View {
        SkyBackground(sky: sky, starDepth: starDepth)
            .clipShape(.rect(bottomLeadingRadius: Spacing.heroCornerRadius, bottomTrailingRadius: Spacing.heroCornerRadius, style: .continuous))
            .padding(.top, -Self.overscan)
    }
}

/// Carries its content along a low arc, the way the moon crosses a window.
private struct OnArc<Content: View>: View, Animatable {
    var progress: Double
    @ViewBuilder let content: Content

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let angle = Double.pi * (1 - progress)
            ZStack {
                Arc().stroke(LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.4), .white.opacity(0.05)], startPoint: .leading, endPoint: .trailing),
                             style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 7]))
                content.position(x: geo.size.width * (1 + cos(angle)) / 2, y: geo.size.height * (1 - sin(angle)))
            }
        }
        .accessibilityHidden(true)
    }

    private struct Arc: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.addLines((0...60).map { step in
                    let angle = Double.pi * (1 - Double(step) / 60)
                    return CGPoint(x: rect.width * (1 + cos(angle)) / 2, y: rect.height * (1 - sin(angle)))
                })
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
