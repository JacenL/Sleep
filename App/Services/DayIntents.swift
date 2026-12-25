import AppIntents
import Foundation

enum DayEventKind: String, AppEnum, CaseIterable {
    case meal, lightMeal, usualMeal, largeMeal, caffeine, exercise

    case daylight, brightLight, alcohol, awake

    static let context: [Self] = [.daylight, .brightLight, .alcohol, .awake]

    var title: String {
        switch self {
        case .daylight: "Outdoor daylight"
        case .brightLight: "Bright light"
        case .alcohol: "Alcohol"
        case .awake: "Awake during the night"
        case .meal: "Meal"
        case .lightMeal: "Light meal"
        case .usualMeal: "Usual meal"
        case .largeMeal: "Large meal"
        case .caffeine: "Caffeine"
        case .exercise: "Exercise"
        }
    }

    var symbol: String {
        switch self {
        case .daylight: "sun.max"
        case .brightLight: "lightbulb"
        case .alcohol: "wineglass"
        case .awake: "moon.stars"
        case .caffeine: "cup.and.saucer"
        case .exercise: "figure.run"
        default: "fork.knife"
        }
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .meal: "Meal", .lightMeal: "Light meal", .usualMeal: "Usual meal",
        .largeMeal: "Large meal", .caffeine: "Caffeine", .exercise: "Exercise",
        .daylight: "Outdoor daylight", .brightLight: "Bright light", .alcohol: "Alcohol", .awake: "Awake during the night"
    ]
}

struct LogCaffeineIntent: AppIntent {
    static let title: LocalizedStringResource = "Log caffeine"
    static let description = IntentDescription("Save caffeine now with an optional amount in milligrams.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "Caffeine (mg)") var milligrams: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppEnvironment.shared.logEvent(.caffeine, caffeineMG: milligrams)
        if milligrams != nil { await AppEnvironment.shared.refreshReminders() }
        return .result(dialog: "Saved in Day log.")
    }
}

struct LogDayEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Log activity"
    static let description = IntentDescription("Add an activity or a note about light, alcohol or waking to Day log now.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "Activity") var event: DayEventKind

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try AppEnvironment.shared.logEvent(event)
        return .result(dialog: "\(event.title) saved in Day log.")
    }
}

enum RestAlertChoice: String, AppEnum {
    case none, clock, alarm

    var alert: Rest.Alert {
        switch self {
        case .none: .none
        case .clock: .clock
        case .alarm: .alarm
        }
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Alert"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .none: "No alarm", .clock: "Clock timer in this shortcut", .alarm: "Wake alarm"
    ]
}

/// Answers true only when a new rest began, so a shortcut can start a Clock timer just for that case.
struct StartRestIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a nap"
    static let description = IntentDescription("Plans a rest from now and answers whether a new one started. It records no sleep.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "Minutes", inclusiveRange: (1, 179)) var minutes: Int
    @Parameter(title: "Alert", default: RestAlertChoice.none) var alert: RestAlertChoice

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
        let rests = AppEnvironment.shared.rests
        // iOS can only ask about alarms from inside the app.
        if alert == .alarm, rests.alarmAccess == .undecided { throw RestError.alarmsUndecided }
        switch try await rests.start(.minutes(minutes), alert: alert.alert) {
        case .started(let rest):
            let end = Formatting.moment(rest.plannedEnd)
            return .result(value: true, dialog: "Rest until \(end). \(rest.alarm == .scheduled ? "Alarm set." : "No alarm from Sleep.")")
        case .already(let rest):
            return .result(value: false, dialog: "Already resting until \(Formatting.moment(rest.plannedEnd)).")
        }
    }
}

struct EndRestIntent: AppIntent {
    static let title: LocalizedStringResource = "End nap"
    static let description = IntentDescription("Ends the planned rest and its alarm from Sleep. It records no sleep.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let rests = AppEnvironment.shared.rests
        rests.reconcile()
        guard let rest = rests.current, rest.isRunning(at: .now) || rest.mayHaveAlarm else { return .result(dialog: "No rest is running.") }
        try rests.end(rest.id)
        return .result(dialog: "Rest ended.")
    }
}
