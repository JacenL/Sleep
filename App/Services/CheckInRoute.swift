import Observation

/// One flag: a check-in prompt was tapped, so open the rating form.
///
/// A notification can arrive before any view exists, so the flag is set on this shared object and
/// read by `RootView` when it appears as well as when it changes. Nothing else routes this way;
/// if a second deep link is ever needed, this becomes a proper route enum.
@MainActor @Observable
final class CheckInRoute {
    static let shared = CheckInRoute()
    /// Set when the prompt is tapped, cleared once the form is on screen.
    var requested = false
    private init() {}

    /// Decide whether a notification response should open the form, and record it if so.
    /// Separate from the delegate so the rule can be tested without a system notification.
    @discardableResult
    func handle(category: String, action: String) -> Bool {
        guard category == CheckInNotification.category, action == CheckInNotification.openAction else { return false }
        requested = true
        return true
    }
}
