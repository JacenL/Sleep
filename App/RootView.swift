import SwiftUI
import SleepScience

@MainActor @Observable
final class Dashboard {
    let environment: AppEnvironment
    var showSetup = false
    private(set) var snapshot: Snapshot?
    private(set) var error: String?
    private(set) var planError: String?
    private var revision = 0
    /// Days read for every screen. Day detail reads the same span before a past date.
    static let historyDays = 64

    struct Snapshot: Sendable {
        let createdAt: Date
        let zone: TimeZone
        let plan: SleepPlan
        let preferences: SleepPlan.Preferences
        let days: [SleepDay]
        let forecast: DayForecast?
        let ledger: DebtLedger
        let regularity: SleepRegularity.Result?
        var recent: [SleepDay] { Array(days.suffix(DisplayConventions.debtWindowDays)) }
        var recorded: [SleepDay] { recent.filter(\.hasNightData) }

        init(_ history: SleepHistoryView, need: Double, now: Date, calendar: Calendar,
             allowanceMinutes: Int = 0, preferences: SleepPlan.Preferences = .init()) {
            createdAt = now
            zone = calendar.timeZone
            self.preferences = preferences
            plan = SleepPlan(days: history.days, now: now, calendar: calendar, targetHours: need,
                             allowanceMinutes: allowanceMinutes)
            days = history.days
            ledger = DebtLedger.compute(days: days, today: now, sleepNeedHours: need, calendar: calendar)
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
            regularity = SleepRegularity.index(days: days, through: yesterday, calendar: calendar)
            guard days.suffix(DisplayConventions.debtWindowDays).contains(where: \.hasNightData) else {
                forecast = nil
                return
            }
            let model = EnergyForecaster(sleepNeedHours: need, calendar: calendar)
            func predict(_ day: Date) -> DayForecast {
                model.forecast(episodes: history.episodes, noSleepDays: history.noSleepDays,
                               detectedNoSleepDays: history.detectedNoSleepDays, for: day, now: now)
            }
            let today = predict(now)
            // A late sleeper’s waking day may still be in progress after midnight.
            if now < today.wake && days.last?.hasNightData == false {
                let previous = predict(yesterday)
                forecast = now < previous.bedtime ? previous : today
            } else {
                forecast = today
            }
        }
    }

    init(environment: AppEnvironment = .shared) { self.environment = environment }

    func refresh(now: Date = .now) async {
        revision += 1
        let request = revision
        let reminderRead = environment.reminders.beginRead()
        let calendar = Calendar.current
        let settings = environment.settings()
        let need = settings.sleepNeedHours
        do {
            // Losing access to optional planning settings must not hide the sleep log.
            let preferenceResult = Result { try environment.wakePreferences() }
            let preferences = (try? preferenceResult.get()) ?? SleepPlan.Preferences()
            let allowance = settings.fallAsleepMinutes
            let history = try await environment.combined.history(days: Self.historyDays, endingAt: now, calendar: calendar,
                fallAsleepAllowance: Double(allowance) * 60)
            let result = await Task.detached(priority: .userInitiated) {
                Snapshot(history, need: need, now: now, calendar: calendar,
                         allowanceMinutes: allowance, preferences: preferences)
            }.value
            guard request == revision else { return }
            if case .failure(let failure) = preferenceResult { planError = failure.localizedDescription }
            else { planError = nil }
            snapshot = result
            error = nil
            let paused = try environment.manual.openEntry() != nil
            await environment.reminders.refresh(planError == nil ? result : nil, paused: paused,
                                                calendar: calendar, read: reminderRead)
        } catch {
            guard request == revision else { return }
            self.error = error.localizedDescription
            await environment.reminders.refresh(nil, paused: false, calendar: calendar, read: reminderRead)
        }
    }
}

struct RootView: View {
    private enum Screen { case energy, sleep, insights }
    @State private var selection: Screen = UserDefaults.standard.bool(forKey: "openOnInsights") ? .insights : .energy
    @State private var dashboard = Dashboard()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $selection) {
            Tab("Energy", systemImage: "sun.max", value: .energy) {
                NavigationStack { TodayView() }
            }
            Tab("Sleep", systemImage: "bed.double", value: .sleep) {
                NavigationStack { SleepView() }
            }
            Tab("Insights", systemImage: "chart.line.uptrend.xyaxis", value: .insights) {
                NavigationStack { InsightsView() }
            }
        }
        .sheet(isPresented: Bindable(dashboard).showSetup, onDismiss: {
            Task { await dashboard.refresh() }
        }) {
            if let data = dashboard.snapshot {
                SleepSetupView(data: data, environment: dashboard.environment)
            }
        }
        .environment(dashboard)
        .tint(Palette.accent)
        .labeledContentStyle(ReadableValueStyle())
        #if DEBUG
        .preferredColorScheme(UserDefaults.standard.bool(forKey: "previewDark") ? .dark : nil)
        #endif
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await dashboard.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in
            Task { await dashboard.refresh() }
        }
    }
}

struct DataLink: View {
    @Environment(Dashboard.self) private var dashboard
    var title = "Sleep data"
    var symbol = "list.bullet"
    /// Outside a list or toolbar the label alone is shorter than a 44 pt target.
    var minHeight: CGFloat?
    var body: some View {
        NavigationLink {
            SleepDataView(model: SleepDataViewModel(env: dashboard.environment))
                .onDisappear { Task { await dashboard.refresh() } }
        } label: { Label(title, systemImage: symbol).frame(minHeight: minHeight).contentShape(Rectangle()) }
    }
}

struct EmptyHistory: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        if let error = dashboard.error {
            ContentUnavailableView("Couldn’t load sleep", systemImage: "exclamationmark.circle", description: Text(error))
            Button("Try again") { Task { await dashboard.refresh() } }
        } else if dashboard.snapshot == nil {
            ProgressView()
        } else {
            Card {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "moon.stars.fill").font(.largeTitle).foregroundStyle(Palette.sleep)
                    Text("Start with last night").font(.title2.bold())
                    Text("Allow Motion & Fitness for automatic estimates, connect Health, or enter your sleep by hand. Your history stays on this iPhone.")
                        .foregroundStyle(Palette.secondaryText)
                    SetupButton().buttonStyle(.borderedProminent)
                    DataLink(title: "Set up sleep data", symbol: "plus.circle")
                }
            }
        }
    }
}

#Preview("Energy") { RootView().preferredColorScheme(.dark) }
