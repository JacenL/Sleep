import XCTest

final class ReminderUITests: XCTestCase {
    @MainActor private func open(_ app: XCUIApplication) {
        app.launch()
        app.navigationBars.buttons["Settings"].firstMatch.tap()
        let link = app.buttons["Reminders"].firstMatch
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 6))
        link.tap()
        XCTAssertTrue(app.navigationBars["Reminders"].waitForExistence(timeout: 5))
    }

    @MainActor private func screenshot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func toggle(_ app: XCUIApplication, _ name: String) {
        let item = app.switches[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 4))
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    @MainActor func testConfigureAndDisableReminders() { checkSettings(dark: true) }
    @MainActor func testConfigureAndDisableLight() { checkSettings(dark: false) }

    @MainActor private func checkSettings(dark: Bool) {
        let app = XCUIApplication()
        let suffix = dark ? "-dark" : "-light"
        app.launchArguments = ["-fixture", "regular", "-previewDark", dark ? "YES" : "NO", "-openOnInsights", "YES"]
        open(app)
        screenshot(app, "reminders-off" + suffix)
        toggle(app, "remind-windDown")
        toggle(app, "remind-dailyPeak")
        toggle(app, "quiet-hours")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Reminders are on"].waitForExistence(timeout: 6))
        screenshot(app, "reminders-on" + suffix)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Scheduled · next 48 hours"].waitForExistence(timeout: 5))
        screenshot(app, "reminders-schedule" + suffix)
        app.buttons["Turn off all reminders"].tap()
        app.swipeDown()
        XCTAssertTrue(app.staticTexts["Reminders are off"].waitForExistence(timeout: 5))
    }

    /// Check-ins can be switched on and off in Settings, and say how many a day they are.
    /// On a real install they arrive switched on; that is a unit test, since a fixture run
    /// deliberately keeps away from the stored preferences.
    @MainActor func testCheckInsCanBeSwitchedOnAndOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "regular", "-openOnInsights", "YES"]
        open(app)
        let control = app.switches["checkins-on"].firstMatch
        for _ in 0..<4 where !control.isHittable { app.swipeUp() }
        XCTAssertTrue(control.waitForExistence(timeout: 6))
        toggle(app, "checkins-on")
        XCTAssertTrue(app.staticTexts["3 a day"].waitForExistence(timeout: 4))
        screenshot(app, "check-ins-on")
        toggle(app, "checkins-on")
        XCTAssertFalse(app.staticTexts["3 a day"].waitForExistence(timeout: 2))
    }

    #if targetEnvironment(simulator)
    /// The whole path with the real notification centre: switch check-ins on, let iOS ask,
    /// allow, and see the prompts listed. This is what the owner's phone does once permission
    /// is granted, so it is the only honest way to say the feature works.
    @MainActor func testCheckInsSchedulePromptsOncePermissionIsGranted() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "regular", "-openOnInsights", "YES", "-reminderDeliveryTest", "YES"]
        open(app)
        let control = app.switches["checkins-on"].firstMatch
        for _ in 0..<4 where !control.isHittable { app.swipeUp() }
        XCTAssertTrue(control.waitForExistence(timeout: 6))
        toggle(app, "checkins-on")

        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 6), permission.buttons["Allow"].exists {
            permission.buttons["Allow"].tap()
        }
        // The prompts appear in the schedule, which is the same list the owner sees.
        // The list can build its heading while it is still below the screen, so scroll to a row.
        let schedule = app.staticTexts["Scheduled · next 48 hours"]
        let prompts = app.staticTexts.matching(NSPredicate(format: "label == %@", "Check-in"))
        for _ in 0..<6 where !prompts.firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(schedule.waitForExistence(timeout: 10))
        XCTAssertTrue(prompts.firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(prompts.count, 1)
        screenshot(app, "check-ins-scheduled")
        let test = app.buttons["Send a test check-in"]
        for _ in 0..<6 where !test.isHittable { app.swipeDown() }
        XCTAssertTrue(test.waitForExistence(timeout: 5))
        test.tap()
        XCTAssertTrue(app.staticTexts["Check-in received"].waitForExistence(timeout: 15))
        screenshot(app, "check-in-delivered")
    }

    /// Uses the real simulator notification service with a single silent test message.
    /// The app records the foreground notification delegate callback, not just submission.
    @MainActor func testSimulatorNotificationArrives() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "empty", "-openOnInsights", "YES", "-reminderDeliveryTest", "YES"]
        open(app)
        let send = app.buttons["Test simulator delivery"]
        if !send.isHittable { app.swipeUp() }
        send.tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 4), permission.label.contains("Sleep"),
           permission.label.localizedCaseInsensitiveContains("notification"), permission.buttons["Allow"].exists {
            permission.buttons["Allow"].tap()
        }
        XCTAssertTrue(app.staticTexts["Simulator received reminder"].waitForExistence(timeout: 15))
        screenshot(app, "reminder-delivered")
    }
    #endif
}
