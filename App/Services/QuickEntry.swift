import AppIntents
import Observation

/// A control can launch a cold app. Keep only its destination until the root is ready.
@MainActor @Observable
final class QuickEntry {
    enum Form { case caffeine, nap, rating }
    static let shared = QuickEntry()
    var pending: Form?
}

struct OpenCaffeineForm: AppIntent {
    static let title: LocalizedStringResource = "Enter caffeine"
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @MainActor func perform() async throws -> some IntentResult {
        QuickEntry.shared.pending = .caffeine
        return .result()
    }
}

struct OpenNapForm: AppIntent {
    static let title: LocalizedStringResource = "Log a nap"
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @MainActor func perform() async throws -> some IntentResult {
        QuickEntry.shared.pending = .nap
        return .result()
    }
}

struct OpenRatingForm: AppIntent {
    static let title: LocalizedStringResource = "Rate alertness"
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @MainActor func perform() async throws -> some IntentResult {
        QuickEntry.shared.pending = .rating
        return .result()
    }
}
