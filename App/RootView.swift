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
    let journal: Journal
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
        var effectsRevision: Int?
        var logUnavailable = false
        var shortTerm: ShortTermEstimates { energy.shortTerm }
        /// Time allowed for falling asleep, already off the episodes. Carried so reminders rest
        /// on the same assumptions as the dashboard.
        let allowance: TimeInterval
        private let history: SleepHistoryView
        private let energy: EnergyForecaster
        /// Tomorrow, had tonight been spent in bed at these times. Runs the whole forecast, so call it off the main thread.
        func forecast(trying night: DateInterval) -> DayForecast {
            energy.forecast(trying: night, episodes: history.episodes, noSleepDays: history.noSleepDays, detectedNoSleepDays: history.detectedNoSleepDays)
        }
        var recent: [SleepDay] { Array(days.suffix(DisplayConventions.debtWindowDays)) }
        var recorded: [SleepDay] { recent.filter(\.hasNightData) }

        init(_ history: SleepHistoryView, need: Double, now: Date, calendar: Calendar,
             allowanceMinutes: Int = 0, preferences: SleepPlan.Preferences = .init(),
             circadianType: IngreCircadianType? = nil, shortTerm: ShortTermEstimates = .off) {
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
            let model = EnergyForecaster(circadianType: circadianType, sleepNeedHours: need, calendar: calendar,
                                         estimates: .live, fallAsleepAllowance: allowance, shortTerm: shortTerm)
            self.history = history
            energy = model
            guard days.suffix(DisplayConventions.debtWindowDays).contains(where: \.hasNightData) else {
                forecast = nil
                return
            }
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

    init(environment: AppEnvironment = .shared) {
        self.environment = environment
        journal = Journal(environment: environment)
    }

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

    /// The sensor pass or a Shortcut can resolve or replace a bedtime while the picker is open.
    func finishBedtime(_ expected: Date, at wake: Date, now: Date = .now) async throws {
        guard wake > expected, wake <= now,
              wake.timeIntervalSince(expected) <= DisplayConventions.openEpisodeDiscardThreshold,
              try environment.manual.openEntry()?.start == expected else { throw JournalError.changed }
        guard try await environment.logWakeUp(at: wake) == .logged else { throw JournalError.changed }
        await refresh(now: now)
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
            let revisionAtRead = environment.effects.revision
            let effects = environment.forecastEffects(through: now)
            var result = await Task.detached(priority: .userInitiated) {
                Snapshot(history, need: need, now: now, calendar: calendar,
                         allowanceMinutes: allowance, preferences: preferences, circadianType: type, shortTerm: effects.values)
            }.value
            guard request == revision else { return }
            result.handChanges = handChanges
            result.effectsRevision = revisionAtRead
            result.logUnavailable = effects.unavailable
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
    @State private var quickEntry = QuickEntry.shared
    @State private var showCheckIn = false
    @Environment(\.scenePhase) private var phase

    private var canOpenQuickEntry: Bool {
        quickEntry.pending != nil && !dashboard.showSetup && !showCheckIn && dashboard.journal.sheet == nil
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "sun.max", value: .energy) {
                page { TodayView() }
            }
            Tab("Nights", systemImage: "bed.double", value: .sleep) {
                page { SleepView() }
            }
            Tab("Patterns", systemImage: "square.grid.3x3", value: .insights) {
                page { InsightsView() }
            }
        }
        .modifier(QuickRowPlacement())
        .modifier(JournalSheets(journal: dashboard.journal, dashboard: dashboard))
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
        // Leave any in-progress edit intact. A queued control opens when its sheet closes.
        .onChange(of: canOpenQuickEntry, initial: true) { _, ready in
            guard ready, let form = quickEntry.pending else { return }
            quickEntry.pending = nil
            switch form {
            case .rating: showCheckIn = true
            case .nap: dashboard.journal.sheet = .nap(NapDraft(now: .shownNow))
            case .caffeine: dashboard.journal.sheet = .caffeine
            }
        }
        // The prompt can be tapped while the app is closed, so check on appearing as well.
        .onChange(of: route.requested && !dashboard.showSetup && dashboard.journal.sheet == nil
                  && quickEntry.pending == nil && !showCheckIn, initial: true) { _, ready in
            guard ready else { return }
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
            var minutes = 0
            while !Task.isCancelled {
                // Opening the app already looked for last night. Left open, look again now and then, so a night shown so
                // far settles, or grows if its owner went back to sleep (SCIENCE.md 3.1).
                if minutes > 0, minutes.isMultiple(of: 5) { try? await dashboard.environment.runDetection() }
                await dashboard.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                minutes += 1
            }
        }
        // Launch starts several refreshes and only the last one lands, so wait for the data itself.
        .onChange(of: dashboard.snapshot == nil, initial: true) { _, missing in
            if !missing { dashboard.offerSetup() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayLogChanged)) { _ in
            Task { await dashboard.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in
            Task { await dashboard.refresh() }
        }
    }
}

/// What was just saved, or a rest in progress, stays in sight when a page is opened from a tab.
@MainActor private func page(@ViewBuilder _ root: () -> some View) -> some View {
    NavigationStack(root: root).safeAreaInset(edge: .bottom, spacing: 0) { JournalNotice() }
}

/// The quick row sits above the tab bar on the three tabs. On the pages under them it would only cover what is being
/// read or set. At the largest text sizes `TabScreen` puts it on the page instead.
private struct QuickRowPlacement: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(Dashboard.self) private var dashboard

    @ViewBuilder func body(content: Content) -> some View {
        if size.isAccessibilitySize {
            content
        } else if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: dashboard.journal.isOnTab) { QuickRow() }
        } else {
            // 26.0 can only take it away by rebuilding the tabs, which would lose the open page.
            content.tabViewBottomAccessory { QuickRow() }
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
    @Environment(\.dynamicTypeSize) private var size
    var hasCat = false

    var body: some View {
        if let error = dashboard.error {
            ContentUnavailableView("Couldn’t load sleep", systemImage: "exclamationmark.circle", description: Text(error))
            Button("Try again") { Task { await dashboard.refresh() } }.frame(maxWidth: .infinity, minHeight: 44)
        } else if dashboard.snapshot == nil {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
        } else {
            VStack(alignment: .leading, spacing: Spacing.l) {
                CastOn().padding(.horizontal, -Spacing.screenMargin).padding(.bottom, Spacing.s)
                Text("Start with last night").font(Typography.statement).accessibilityAddTraits(.isHeader)
                Text("Your phone can work out when you were in bed from when it lay still. You can also connect Health or add nights yourself. Everything stays on this iPhone.")
                    .foregroundStyle(Palette.secondaryText)
                SetupButton().buttonStyle(PrimaryButtonStyle())
                    .padding(.top, hasCat && !size.isAccessibilitySize ? 88 : 0)
                    .overlay(alignment: .bottomTrailing) {
                        // Waiting on the button for the first night.
                        if hasCat && !size.isAccessibilitySize {
                            TodayCat(rest: 0.12, watching: nil, hop: 0.9).offset(x: -8, y: TodayCat.hang - 48)
                        }
                    }
            }.padding(.bottom, Spacing.block)
        }
    }
}

/// A needle with its first stitches cast on and nothing knitted yet.
private struct CastOn: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cast = false

    var body: some View {
        ZStack(alignment: .top) {
            Canvas { context, size in
                let step: CGFloat = 15, wool = Wool.Dye(Palette.sleep, in: context.environment)
                var loops = Path()
                for x in stride(from: 26, to: size.width - 30, by: step) {
                    loops.addEllipse(in: CGRect(x: x - 5.5, y: 6, width: 11, height: 24))
                    loops.move(to: CGPoint(x: x + 5, y: 26))
                    loops.addQuadCurve(to: CGPoint(x: x + step - 5, y: 26), control: CGPoint(x: x + step / 2, y: 33))
                }
                context.stroke(loops, with: .color(wool.darker(0.4).color), style: StrokeStyle(lineWidth: 4.6, lineCap: .round))
                context.stroke(loops, with: .color(wool.color), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
                context.stroke(loops.offsetBy(dx: -0.6, dy: -0.5), with: .color(wool.lighter(0.45).color.opacity(0.7)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                // The working yarn, still loose.
                let first = Wool.curve(from: CGPoint(x: size.width - 36, y: 27), CGPoint(x: size.width + 6, y: 84), CGPoint(x: size.width * 0.72, y: 112), to: CGPoint(x: size.width * 0.52, y: 92))
                let second = Wool.curve(from: CGPoint(x: size.width * 0.52, y: 92), CGPoint(x: size.width * 0.34, y: 72), CGPoint(x: size.width * 0.2, y: 112), to: CGPoint(x: -4, y: 86))
                Wool.yarn(first + second.dropFirst(), dye: Wool.Dye(Palette.thread, in: context.environment), in: context)
            }
            .mask(alignment: .leading) { Rectangle().scaleEffect(x: cast || reduceMotion ? 1 : 0, anchor: .leading) }
            KnittingNeedle().padding(.leading, -10).padding(.trailing, 14).offset(y: 6)
        }
        .frame(height: 112)
        .onAppear { withAnimation(.easeInOut(duration: 1.1)) { cast = true } }
        .accessibilityHidden(true)
    }
}
