import SwiftUI
import SleepScience

extension Date {
    /// `-previewHour 14.5` shows the app as it looks at that time today. Debug builds only.
    var previewed: Date {
        #if DEBUG
        let hour = UserDefaults.standard.double(forKey: "previewHour")
        if hour > 0 { return Calendar.current.startOfDay(for: self).addingTimeInterval(hour * 3600) }
        #endif
        return self
    }

    /// Now, for screens that record something at the current time.
    static var shownNow: Date { Date.now.previewed }
}

@MainActor @Observable
final class Dashboard {
    let environment: AppEnvironment
    var showSetup = false
    private(set) var snapshot: Snapshot?
    private(set) var error: String?
    private(set) var planError: String?
    /// A logged bedtime that motion hasn't closed yet.
    private(set) var openBedtime: Date?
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
        /// Nil until enough nights are known.
        let shortNights: ShortNightTrend?
        let circadianType: IngreCircadianType?
        /// `ManualSleepStore.handChanges` when the log was read. Nil for a snapshot made outside the dashboard.
        var handChanges: Int?
        /// Time allowed for falling asleep, already off the episodes. Carried so reminders rest
        /// on the same assumptions as the dashboard.
        let allowance: TimeInterval
        var recent: [SleepDay] { Array(days.suffix(DisplayConventions.debtWindowDays)) }
        var recorded: [SleepDay] { recent.filter(\.hasNightData) }

        init(_ history: SleepHistoryView, need: Double, now: Date, calendar: Calendar,
             allowanceMinutes: Int = 0, preferences: SleepPlan.Preferences = .init(),
             circadianType: IngreCircadianType? = nil) {
            createdAt = now
            zone = calendar.timeZone
            self.preferences = preferences
            self.circadianType = circadianType
            plan = SleepPlan(days: history.days, now: now, calendar: calendar, targetHours: need,
                             allowanceMinutes: allowanceMinutes)
            days = history.days
            // The estimates the owner chose (SCIENCE.md 3.2, 3.3). The allowance they already set
            // is credited back, so falling asleep is never charged for twice.
            allowance = TimeInterval(allowanceMinutes * 60)
            let habitual = HabitualSchedule.from(days: days, through: now, calendar: calendar,
                                                 estimates: .live, fallAsleepAllowance: allowance)
            ledger = DebtLedger.compute(days: days, today: now, sleepNeedHours: need, calendar: calendar,
                                        estimates: .live, fallAsleepAllowance: allowance,
                                        observedHours: habitual.observedHours)
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
            regularity = SleepRegularity.index(days: days, through: yesterday, calendar: calendar)
            shortNights = ShortNightTrend.compute(days: history.bedDays, now: now, calendar: calendar)
            guard days.suffix(DisplayConventions.debtWindowDays).contains(where: \.hasNightData) else {
                forecast = nil
                return
            }
            let model = EnergyForecaster(circadianType: circadianType, sleepNeedHours: need, calendar: calendar,
                                         estimates: .live, fallAsleepAllowance: allowance)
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

    /// Ask the setup questions once, the first time the app has something to show. Never on invented data.
    func offerSetup() {
        let key = AppEnvironment.setupOfferedKey
        guard environment.reminders.usesSystemCenter, snapshot != nil, planError == nil,
              !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        showSetup = true
    }

    /// Says the owner was still up until now. Motion finds the rest of the night (SCIENCE.md 3.1).
    func logBedtime() async {
        do { try environment.manual.logBedtime(at: .now) } catch { self.error = error.localizedDescription }
        await refresh()
    }

    func undoBedtime() async {
        do { if let open = try environment.manual.openEntry() { try environment.manual.delete(open) } }
        catch { self.error = error.localizedDescription }
        await refresh()
    }

    func refresh(now: Date = .now) async {
        let now = now.previewed
        revision += 1
        let request = revision
        let reminderRead = environment.reminders.beginRead()
        let calendar = Calendar.current
        let settings = environment.settings()
        let need = settings.sleepNeedHours
        let handChanges = environment.manual.handChanges
        do {
            // Losing access to optional planning settings must not hide the sleep log.
            let preferenceResult = Result { try environment.wakePreferences() }
            let preferences = (try? preferenceResult.get()) ?? SleepPlan.Preferences()
            let allowance = settings.fallAsleepMinutes
            let type = settings.circadianType
            let history = try await environment.combined.history(days: Self.historyDays, endingAt: now, calendar: calendar,
                fallAsleepAllowance: Double(allowance) * 60)
            var result = await Task.detached(priority: .userInitiated) {
                Snapshot(history, need: need, now: now, calendar: calendar,
                         allowanceMinutes: allowance, preferences: preferences, circadianType: type)
            }.value
            guard request == revision else { return }
            result.handChanges = handChanges
            if case .failure(let failure) = preferenceResult { planError = failure.localizedDescription }
            else { planError = nil }
            snapshot = result
            error = nil
            openBedtime = try environment.manual.openEntry()?.start
            let paused = openBedtime != nil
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
    private enum Screen: String {
        case energy, sleep, insights

        static var first: Screen {
            #if DEBUG
            // `-tab sleep` opens a screen directly, for looking at it in the simulator.
            if let name = UserDefaults.standard.string(forKey: "tab"), let screen = Screen(rawValue: name) { return screen }
            #endif
            return UserDefaults.standard.bool(forKey: "openOnInsights") ? .insights : .energy
        }
    }
    @State private var selection = Screen.first
    @State private var dashboard = Dashboard()
    @State private var route = CheckInRoute.shared
    @State private var showCheckIn = false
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
        // A tapped check-in prompt opens the rating form itself, not the tab it lives on.
        .sheet(isPresented: $showCheckIn, onDismiss: { Task { await dashboard.refresh() } }) {
            NavigationStack {
                AlertnessCheckView(model: AlertnessChecks(environment: dashboard.environment))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showCheckIn = false }
                        }
                    }
            }
        }
        // The prompt can be tapped while the app is closed, so check on appearing as well.
        .onChange(of: route.requested, initial: true) { _, requested in
            guard requested else { return }
            route.requested = false
            showCheckIn = true
        }
        .environment(dashboard)
        .tint(Palette.accent)
        .labeledContentStyle(ReadableValueStyle())
        #if DEBUG
        // NO means light, not "whatever the simulator is set to", or a light check can quietly run in dark.
        .preferredColorScheme(UserDefaults.standard.object(forKey: "previewDark") == nil ? nil
            : UserDefaults.standard.bool(forKey: "previewDark") ? .dark : .light)
        #endif
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await dashboard.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        // Launch starts several refreshes and only the last one lands, so wait for the data itself.
        .onChange(of: dashboard.snapshot == nil, initial: true) { _, missing in
            if !missing { dashboard.offerSetup() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in
            Task { await dashboard.refresh() }
        }
    }
}

struct SettingsLink: View {
    @Environment(Dashboard.self) private var dashboard
    var body: some View {
        NavigationLink {
            SettingsView(model: SleepDataViewModel(env: dashboard.environment))
                .onDisappear { Task { await dashboard.refresh() } }
        } label: { Label("Settings", systemImage: "gearshape") }
    }
}

struct EmptyHistory: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let error = dashboard.error {
            ContentUnavailableView("Couldn’t load sleep", systemImage: "exclamationmark.circle", description: Text(error))
            Button("Try again") { Task { await dashboard.refresh() } }
        } else if dashboard.snapshot == nil {
            ProgressView().padding(.top, 120)
        } else {
            let sky = Sky(.night)
            VStack(alignment: .leading, spacing: Spacing.l) {
                ZStack {
                    SkyBackground(sky: sky, starDepth: 0.95)
                    // Gentle rolling horizon hill matching the app's signature silhouette.
                    EmptyHorizon()
                        .fill(LinearGradient(colors: [sky.hill.opacity(0.65), sky.hill], startPoint: .top, endPoint: .bottom))
                        .overlay {
                            EmptyHorizonStroke()
                                .stroke(
                                    LinearGradient(colors: [Color(hex: 0xFFD99D), Color(hex: 0x9BB2F0)], startPoint: .leading, endPoint: .trailing),
                                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                                )
                                .opacity(0.45)
                        }
                    Moon(date: .now, size: 68)
                        .offset(y: -14)
                }
                .frame(height: 204)
                .clipShape(.rect(cornerRadius: Spacing.cardCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Spacing.cardCornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(scheme == .dark ? 0.10 : 0.15), lineWidth: 1)
                }
                .shadow(color: Color(hex: 0x090C15).opacity(scheme == .dark ? 0.35 : 0.12), radius: 16, y: 8)

                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Start with last night").font(.title2.weight(.semibold))
                    Text("Your phone can work out when you were in bed from when it lay still. You can also connect Health or add nights yourself. Everything stays on this iPhone.")
                        .foregroundStyle(Palette.secondaryText)
                }.padding(.horizontal, Spacing.xs)
                SetupButton().buttonStyle(PrimaryButtonStyle())
            }.padding(.bottom, Spacing.s)
        }
    }
}

private struct EmptyHorizon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: rect.height * 0.78))
            path.addCurve(
                to: CGPoint(x: rect.width * 0.62, y: rect.height * 0.64),
                control1: CGPoint(x: rect.width * 0.22, y: rect.height * 0.76),
                control2: CGPoint(x: rect.width * 0.42, y: rect.height * 0.64)
            )
            path.addCurve(
                to: CGPoint(x: rect.width, y: rect.height * 0.86),
                control1: CGPoint(x: rect.width * 0.80, y: rect.height * 0.64),
                control2: CGPoint(x: rect.width * 0.90, y: rect.height * 0.76)
            )
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
    }
}

private struct EmptyHorizonStroke: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: rect.height * 0.78))
            path.addCurve(
                to: CGPoint(x: rect.width * 0.62, y: rect.height * 0.64),
                control1: CGPoint(x: rect.width * 0.22, y: rect.height * 0.76),
                control2: CGPoint(x: rect.width * 0.42, y: rect.height * 0.64)
            )
            path.addCurve(
                to: CGPoint(x: rect.width, y: rect.height * 0.86),
                control1: CGPoint(x: rect.width * 0.80, y: rect.height * 0.64),
                control2: CGPoint(x: rect.width * 0.90, y: rect.height * 0.76)
            )
        }
    }
}

#Preview("Energy") { RootView().preferredColorScheme(.dark) }
