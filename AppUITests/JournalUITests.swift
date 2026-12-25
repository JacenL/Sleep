import XCTest

/// Naps and activities, from the quick row to Day log and back out again.
final class JournalUITests: XCTestCase {
    @MainActor
    private func launch(_ fixture: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Mid-afternoon whatever the time is now, so "Just woke" is a nap.
        app.launchArguments = ["-setupOffered", "YES", "-fixture", fixture, "-previewHour", "15"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        // Sheets and pushes are still moving when their contents first exist.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element) is missing", file: file, line: line)
        for _ in 0..<6 where !element.isHittable { app.swipeUp(velocity: .slow) }
        element.tap()
    }

    @MainActor
    private func containing(_ text: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func openNapForm(_ app: XCUIApplication) {
        tap(app.buttons["Nap"].firstMatch, app)
        tap(app.buttons["Log a nap"], app)
    }

    @MainActor
    func testCustomNapDuration() {
        let app = launch("regular")
        openNapForm(app)
        tap(app.buttons["Custom duration"], app)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertFalse(done.isEnabled)
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "1")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "17")
        XCTAssertTrue(app.staticTexts["1 h 17 min"].waitForExistence(timeout: 4))
        shot(app, "custom-nap")
        done.tap()
        XCTAssertTrue(app.buttons["Save note"].isEnabled)
        tap(app.buttons["Custom duration"], app)
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "2")
        app.navigationBars["Duration"].buttons["Cancel"].tap()
        tap(app.buttons["Just woke"], app)
        shot(app, "selected-duration")
        app.buttons["Save sleep"].tap()
        XCTAssertTrue(containing("Nap added", app).waitForExistence(timeout: 6))
        tap(app.buttons["Day log"], app)
        XCTAssertTrue(containing("1 h 17 min", app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testDurationSettings() {
        let app = launch("empty", ["-previewDark", "YES"])
        tap(app.navigationBars.buttons["Settings"].firstMatch, app)
        shot(app, "duration-settings")
        tap(app.buttons["Nightly target"], app)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "15")
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "10")
        shot(app, "target-upper-limit")
        XCTAssertTrue(app.staticTexts["10 h"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        tap(app.buttons["Time to fall asleep"], app)
        app.pickerWheels.firstMatch.adjust(toPickerWheelValue: "25")
        app.buttons["Done"].tap()
        XCTAssertEqual(app.buttons["Time to fall asleep"].value as? String, "25 min")
    }

    @MainActor
    func testQuickEditAndRestDuration() {
        let app = launch("empty", ["-previewDark", "YES"])
        tap(app.buttons["Log activity"], app)
        shot(app, "log-menu")
        tap(app.buttons["Caffeine"], app)
        tap(app.buttons["Edit"], app)
        let field = app.textFields.firstMatch
        tap(field, app)
        field.typeText("85")
        app.buttons["Save"].tap()
        tap(app.buttons["Day log"], app)
        XCTAssertTrue(containing("85 mg", app).waitForExistence(timeout: 5))
        app.navigationBars["Day log"].buttons["Done"].tap()
        tap(app.buttons["Nap"].firstMatch, app)
        tap(app.buttons["Start a nap"], app)
        tap(app.buttons["Custom duration"], app)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Start"].isEnabled)
        shot(app, "one-minute-rest")
    }

    @MainActor
    func testCaffeineAmount() {
        let app = launch("empty")
        tap(app.buttons["Log activity"], app)
        tap(app.buttons["Caffeine with amount…"], app)
        let field = app.textFields.firstMatch
        tap(field, app)
        field.typeText("97")
        shot(app, "caffeine-empty")
        app.buttons["Save"].tap()
        tap(app.buttons["Day log"], app)
        let row = containing("97 mg", app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "97")
    }

    @MainActor
    func testANapBecomesSleepOnceItHasATime() {
        let app = launch("regular")
        openNapForm(app)
        XCTAssertTrue(app.navigationBars["Log a nap"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save note"].isEnabled)
        shot(app, "nap-form")
        tap(app.buttons["20 min"], app)
        app.buttons["Save note"].tap()
        XCTAssertTrue(containing("Nap saved in Day log", app).waitForExistence(timeout: 5))
        shot(app, "nap-receipt")

        tap(app.buttons["View this nap"], app)
        XCTAssertTrue(app.navigationBars["Day log"].waitForExistence(timeout: 5))
        shot(app, "day-log-note")
        tap(containing("Add wake time", app), app)
        tap(app.buttons["Just woke"], app)
        XCTAssertTrue(app.staticTexts["Asleep"].waitForExistence(timeout: 3))
        shot(app, "nap-just-woke")
        app.buttons["Save sleep"].tap()
        let nap = containing("Nap · 20 min", app)
        XCTAssertTrue(nap.waitForExistence(timeout: 8))
        XCTAssertFalse(containing("Add wake time", app).exists)
        shot(app, "day-log-nap")

        // The same nap again is refused, with the reason and a way on.
        app.navigationBars["Day log"].buttons["Add"].tap()
        // The quick row has a Nap of its own behind this sheet.
        tap(app.collectionViews.buttons["Nap"].firstMatch, app)
        tap(app.buttons["30 min"], app)
        tap(app.buttons["Just woke"], app)
        app.buttons["Save sleep"].tap()
        XCTAssertTrue(containing("already recorded", app).waitForExistence(timeout: 5))
        shot(app, "nap-conflict")
        tap(app.buttons["Review this day in Nights"], app)
        XCTAssertTrue(app.buttons["day-entry"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tap(app.buttons["Keep length only"], app)
        XCTAssertTrue(app.buttons["Save note"].isEnabled)
        app.buttons["Cancel"].tap()

        // Removing the sleep entry removes the nap from Day log too.
        tap(nap, app)
        tap(app.buttons["day-entry"].firstMatch, app)
        tap(app.buttons["Delete entry"], app)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.buttons["day-entry"].firstMatch.waitForNonExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Day log"].waitForExistence(timeout: 5))
        XCTAssertTrue(nap.waitForNonExistence(timeout: 8))
    }

    @MainActor
    func testActivitiesCanBeUndoneEditedAndBackdated() {
        let app = launch("regular", ["-previewDark", "YES"])
        tap(app.buttons["Log activity"], app)
        tap(app.buttons["Caffeine"], app)
        XCTAssertTrue(containing("Caffeine saved in Day log", app).waitForExistence(timeout: 5))
        shot(app, "activity-receipt-dark")
        app.buttons["Undo"].tap()
        XCTAssertTrue(containing("Removed.", app).waitForExistence(timeout: 5))
        tap(app.buttons["Log activity"], app)
        tap(app.buttons["Large meal"], app)
        tap(app.buttons["Day log"], app)
        let meal = containing("Large meal", app)
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        XCTAssertFalse(containing("Caffeine", app).exists)
        app.navigationBars["Day log"].buttons["Add"].tap()
        // The quick row has a Nap of its own behind this sheet.
        tap(app.collectionViews.buttons["Nap"].firstMatch, app)
        tap(app.buttons["30 min"], app)
        tap(app.buttons["Just woke"], app)
        app.buttons["Save sleep"].tap()
        XCTAssertTrue(containing("Nap · 30 min", app).waitForExistence(timeout: 8))
        shot(app, "day-log-mixed-dark")
        meal.tap()
        XCTAssertTrue(app.navigationBars["Edit activity"].waitForExistence(timeout: 5))
        shot(app, "activity-editor-dark")
        tap(app.buttons["Delete activity"], app)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(meal.waitForNonExistence(timeout: 5))

        // For an earlier day the app can't know the time, so it has to be chosen.
        app.buttons["Previous day"].tap()
        XCTAssertTrue(app.buttons["Back to today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Nothing logged for this day"].waitForExistence(timeout: 8))
        shot(app, "day-log-empty-dark")
        XCTAssertFalse(app.buttons["Check in now"].exists)
        app.navigationBars["Day log"].buttons["Add"].tap()
        tap(app.buttons["Meal"], app)
        XCTAssertTrue(app.navigationBars["Add activity"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.buttons["Cancel"].tap()
        tap(app.buttons["Back to today"], app)
        XCTAssertTrue(app.buttons["Check in now"].waitForExistence(timeout: 5))
    }

    /// The quick row is on the tabs only. On a page like Settings it would cover the rows, but what it just saved
    /// stays in sight there with its Undo.
    @MainActor
    func testTheQuickRowStaysOffOtherPages() {
        let app = launch("regular")
        tap(app.buttons["Log activity"], app)
        tap(app.buttons["Caffeine"], app)
        XCTAssertTrue(containing("Caffeine saved in Day log", app).waitForExistence(timeout: 5))
        app.navigationBars.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Log activity"].waitForNonExistence(timeout: 5))
        shot(app, "settings-without-quick-row")
        app.buttons["Undo"].tap()
        XCTAssertTrue(containing("Removed.", app).waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        for screen in ["Nights", "Patterns", "Today"] {
            app.tabBars.buttons[screen].tap()
            XCTAssertTrue(app.buttons["Log activity"].waitForExistence(timeout: 5), screen)
            XCTAssertTrue(app.buttons["Log activity"].isHittable, screen)
        }
    }

    @MainActor
    func testACheckInLeadsToItsHistory() {
        let app = launch("regular", ["-sampleCheckIns", "YES"])
        tap(app.buttons["Day log"], app)
        let checkIn = containing("Check-in ·", app)
        for _ in 0..<3 where !checkIn.waitForExistence(timeout: 4) { app.buttons["Previous day"].tap() }
        shot(app, "day-log-check-ins")
        tap(checkIn, app)
        XCTAssertTrue(app.navigationBars["Check-in history"].waitForExistence(timeout: 5))
        // The ratings come after the comparison, below the first screen on a small phone.
        let saved = app.descendants(matching: .any)["saved-alertness"].firstMatch
        for _ in 0..<6 where !saved.waitForExistence(timeout: 1) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(saved.exists)
    }

    /// The same actions with nothing recorded and no permissions, at a size where rows stack.
    @MainActor
    func testLoggingWithNoHistoryAndLargeText() {
        let app = launch("empty", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        shot(app, "energy-empty-large")
        openNapForm(app)
        shot(app, "nap-form-large")
        tap(app.buttons["30 min"], app)
        tap(app.buttons["Just woke"], app)
        shot(app, "nap-form-large-placed")
        app.buttons["Save sleep"].tap()
        XCTAssertTrue(containing("Debt skips this date", app).waitForExistence(timeout: 8))
        shot(app, "sleep-receipt-large")
        // A placed nap opens on its own day.
        tap(app.buttons["View this nap"], app)
        XCTAssertTrue(app.buttons["day-entry"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Done"].firstMatch.tap()
        tap(app.buttons["Day log"], app)
        XCTAssertTrue(containing("Nap · 30 min", app).waitForExistence(timeout: 8))
        shot(app, "day-log-large")
        app.buttons["Done"].firstMatch.tap()
        app.tabBars.buttons["Nights"].tap()
        XCTAssertTrue(app.buttons["Nap"].firstMatch.waitForExistence(timeout: 5))
        shot(app, "sleep-nap-only-large")
    }

    @MainActor
    func testARestEndsWithoutLoggingSleep() {
        let app = launch("regular")
        tap(app.buttons["Nap"].firstMatch, app)
        shot(app, "nap-menu")
        tap(app.buttons["Start a nap"], app)
        XCTAssertTrue(app.navigationBars["Start a nap"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Start"].isEnabled)
        // A finish time has to be picked. The one shown is only where the picker opens.
        app.buttons["Finish by"].tap()
        XCTAssertFalse(app.buttons["Start"].isEnabled)
        shot(app, "rest-form-finish-by")
        app.buttons["Length"].tap()
        tap(app.buttons["20 min"], app)
        shot(app, "rest-form")
        // An alarm needs its own switch, and the row says whether iOS has it.
        app.switches["Wake alarm"].switches.firstMatch.tap()
        shot(app, "rest-form-alarm")
        app.buttons["Start"].tap()
        XCTAssertTrue(containing("Alarm set for", app).waitForExistence(timeout: 5))
        shot(app, "rest-running")
        app.buttons["End rest"].tap()
        XCTAssertTrue(app.buttons["Log sleep"].waitForExistence(timeout: 5))
        shot(app, "rest-finished")
        app.buttons["Log sleep"].tap()
        XCTAssertTrue(app.staticTexts["Planned rest"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save note"].isEnabled)
        shot(app, "nap-form-after-rest")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Dismiss"].waitForExistence(timeout: 5))
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(app.buttons["Dismiss"].waitForNonExistence(timeout: 5))
        tap(app.buttons["Day log"], app)
        XCTAssertTrue(app.staticTexts["Nothing logged for this day"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testARestInLargeTextAndDark() {
        let app = launch("empty", ["-previewDark", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        tap(app.buttons["Nap"].firstMatch, app)
        tap(app.buttons["Start a nap"], app)
        tap(app.buttons["30 min"], app)
        shot(app, "rest-form-large")
        app.buttons["Start"].tap()
        XCTAssertTrue(containing("Rest until", app).waitForExistence(timeout: 5))
        shot(app, "rest-running-large")
        tap(app.buttons["End rest"], app)
        XCTAssertTrue(app.buttons["Log sleep"].waitForExistence(timeout: 5))
        shot(app, "rest-finished-large")
    }

    /// iOS's own alarm on the real store, through a relaunch, until it rings. Takes about a minute and a half.
    @MainActor
    func testSystemAlarmRings() {
        let app = XCUIApplication()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-setupOffered", "YES"]
        app.launch()
        // Left over from a run that failed.
        for title in ["End rest", "Stop alarm", "Dismiss"] where app.buttons[title].waitForExistence(timeout: 1) { app.buttons[title].tap() }
        tap(app.buttons["Nap"].firstMatch, app)
        tap(app.buttons["Start a nap"], app)
        tap(app.buttons["Custom duration"], app)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "1")
        app.buttons["Done"].tap()
        app.switches["Wake alarm"].switches.firstMatch.tap()
        app.buttons["Start"].tap()
        let allow = board.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        XCTAssertTrue(containing("Alarm set for", app).waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(containing("Alarm set for", app).waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        let ringing = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rest time is up")).firstMatch
        XCTAssertTrue(ringing.waitForExistence(timeout: 90))
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "alarm-ringing"
        screen.lifetime = .keepAlways
        add(screen)
        app.activate()
        // The app can stop it too, and only then offers to log sleep.
        let stop = app.buttons["Stop alarm"]
        if stop.waitForExistence(timeout: 5) { shot(app, "alarm-in-app"); stop.tap() }
        XCTAssertTrue(app.buttons["Log sleep"].waitForExistence(timeout: 10))
        XCTAssertFalse(ringing.exists)
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(app.buttons["Dismiss"].waitForNonExistence(timeout: 5))
    }

    /// On the real store: what was logged is there after the app is closed, and can be removed.
    @MainActor
    func testNotesSurviveRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-setupOffered", "YES", "-previewHour", "15"]
        app.launch()
        openNapForm(app)
        tap(app.buttons["10 min"], app)
        app.buttons["Save note"].tap()
        XCTAssertTrue(containing("Nap saved in Day log", app).waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tap(app.buttons["Day log"], app)
        let note = containing("Nap · 10 min", app)
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        tap(note, app)
        tap(app.buttons["Delete note"], app)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 8))
    }
}

extension JournalUITests {
    @MainActor
    func testForecastSwitches() {
        let app = launch("regular")
        tap(app.buttons["Forecast inputs"], app)
        let wake = app.switches["wake-estimate"].firstMatch
        let coffee = app.switches["caffeine-estimate"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 6))
        XCTAssertTrue(coffee.waitForExistence(timeout: 6))
        shot(app, "live-inputs")
        for toggle in [wake, coffee] {
            XCTAssertEqual(toggle.value as? String, "1")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, "0")
        }
        tap(app.buttons["About these estimates"], app)
        app.swipeUp()
        shot(app, "estimate-explanation")
    }
}
