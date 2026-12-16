import XCTest

/// M2 definition of done: a manual entry added through the UI survives terminating and relaunching the app.
final class DataLayerUITests: XCTestCase {
    /// The "Your entries · N" header. The list only builds rows on screen, so rows cannot be counted directly.
    @MainActor
    private func entryCount(_ app: XCUIApplication) -> Int {
        let header = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Your entries · ")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        return Int(header.label.components(separatedBy: "· ").last ?? "") ?? -1
    }

    @MainActor
    private func waitForEntryCount(_ app: XCUIApplication, _ expected: Int) {
        let header = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Your entries · \(expected)")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10), "expected \(expected) entries, saw \(entryCount(app))")
    }

    @MainActor
    private func openDataScreen(_ app: XCUIApplication) {
        app.tabBars.buttons["Sleep"].tap()
        app.navigationBars.buttons["Sleep data"].tap()
        XCTAssertTrue(app.navigationBars["Sleep data"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualEntryPersistsAcrossRelaunch() {
        let app = XCUIApplication()
        app.launch()
        openDataScreen(app)
        let before = entryCount(app)

        app.navigationBars.buttons["Add"].tap()
        app.navigationBars["Add sleep"].buttons["Save"].tap()
        waitForEntryCount(app, before + 1)
        keepScreenshot(app, named: "after-add")

        app.terminate()
        app.launch()
        openDataScreen(app)
        waitForEntryCount(app, before + 1)
        keepScreenshot(app, named: "after-relaunch")
    }

    /// M2 rework: a fresh install on an invented week of phone motion shows every night of the past week resolved,
    /// with nothing to confirm.
    @MainActor
    func testFreshInstallResolvesThePastWeek() {
        let app = XCUIApplication()
        app.launchArguments = ["-fakeMotion", "YES"]
        app.launch()
        openDataScreen(app)
        // Six detected nights and one detected all-nighter: the whole week resolved.
        waitForEntryCount(app, 6)
        XCTAssertFalse(app.staticTexts["To confirm"].exists)
        XCTAssertFalse(app.buttons["Yes"].exists)
        keepScreenshot(app, named: "fake-motion-top")
        let noSleep = app.staticTexts["No sleep detected"]
        for _ in 0..<8 where !noSleep.exists { app.swipeUp() }
        XCTAssertTrue(noSleep.exists)
        keepScreenshot(app, named: "fake-motion-days")
    }

    @MainActor
    func testSleepPlan() {
        let app = XCUIApplication()
        for history in ["empty", "regular"] {
            app.launchArguments = ["-fixture", history, "-previewDark", history == "regular" ? "YES" : "NO"]
            app.launch()
            let plan = app.buttons["sleep-plan"]
            XCTAssertTrue(plan.waitForExistence(timeout: 8))
            if !plan.isHittable { app.swipeUp() }
            plan.tap()
            XCTAssertTrue(app.navigationBars["Sleep plan"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "plan-" + history)
            if history == "empty" {
                app.buttons["Choose a wake time"].tap()
            } else {
                let follow = app.switches["follow-wake"]
                XCTAssertTrue(follow.waitForExistence(timeout: 4))
                follow.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
            XCTAssertTrue(app.staticTexts["Wake at"].waitForExistence(timeout: 4))
            keepScreenshot(app, named: "plan-fixed-" + history)
            if history == "regular" {
                app.staticTexts["Different times by day"].tap()
                app.swipeUp()
                let saturday = app.switches["Saturday"].firstMatch
                XCTAssertTrue(saturday.waitForExistence(timeout: 5))
                saturday.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
                XCTAssertTrue(app.staticTexts["Saturday wake"].waitForExistence(timeout: 4))
                keepScreenshot(app, named: "plan-weekdays")
            }
            app.navigationBars.buttons["Save"].tap()
            XCTAssertTrue(app.staticTexts["Based on your chosen wake time"].waitForExistence(timeout: 6)
                          || app.buttons["sleep-plan"].label.contains("chosen wake time"))
            app.terminate()
        }
    }

    @MainActor
    func testDashboard() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-previewDark", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today’s schedule"].waitForExistence(timeout: 8))
        keepScreenshot(app, named: "energy")
        app.buttons["Forecast inputs"].tap()
        XCTAssertTrue(app.navigationBars["Forecast inputs"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "forecast-inputs")
        app.tabBars.buttons["Sleep"].tap()
        XCTAssertTrue(app.staticTexts["Estimated sleep debt"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "sleep")
        app.buttons["Month"].tap()
        app.swipeUp()
        keepScreenshot(app, named: "month")
        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["Sleep regularity"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "insights")
        app.terminate()
        app.launchArguments = ["-fixture", "empty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Start with last night"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "empty")
    }

    @MainActor
    func testLargeTextShortHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "short", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Predicted peak"].waitForExistence(timeout: 8))
        keepScreenshot(app, named: "large")
        app.tabBars.buttons["Sleep"].tap()
        XCTAssertTrue(app.staticTexts["Estimated sleep debt"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "largeSleep")
    }

    @MainActor
    func testComparePhoneEstimates() {
        let app = XCUIApplication()
        app.launchArguments = ["-fakeMotion", "YES", "-previewDark", "YES"]
        app.launch()
        app.tabBars.buttons["Insights"].tap()
        let link = app.buttons["Check phone estimates"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        app.buttons["Compare a night"].tap()
        XCTAssertTrue(app.navigationBars["Compare a night"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "comparison-entry")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Bedtime"].waitForExistence(timeout: 10))
        keepScreenshot(app, named: "comparison-report")
        app.swipeUp()
        keepScreenshot(app, named: "comparison-history")
        let saved = app.buttons["saved-comparison"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(app.navigationBars["Edit comparison"].waitForExistence(timeout: 5))
        let toggle = app.switches["I didn’t sleep"].firstMatch
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForNonExistence(timeout: 3))
        app.navigationBars.buttons["Save"].tap()
        let noTimes = app.staticTexts["Timing differences need at least one night with times from both sources."]
        XCTAssertTrue(noTimes.waitForExistence(timeout: 5))
        saved.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        app.buttons["Delete comparison"].tap()
        XCTAssertTrue(app.staticTexts["Before you start"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func keepScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension DataLayerUITests {
    @MainActor
    func testPersonalizationWithOptionalTracking() {
        for choice in ["deny", "grant"] {
            let app = XCUIApplication()
            app.launchArguments = ["-fixture", "empty", "-motionChoice", choice,
                                   "-previewDark", choice == "grant" ? "YES" : "NO"]
            app.launch()
            let setup = app.buttons["Personalize sleep"]
            XCTAssertTrue(setup.waitForExistence(timeout: 8))
            setup.tap()
            XCTAssertTrue(app.staticTexts["When do you wake up?"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "morning-" + choice)
            app.navigationBars.buttons["Next"].tap()
            XCTAssertTrue(app.staticTexts["How much sleep do you want?"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "target-" + choice)
            if choice == "deny" {
                app.navigationBars.buttons["Back"].tap()
                app.navigationBars.buttons["Cancel"].tap()
                XCTAssertTrue(app.buttons["sleep-plan"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["sleep-plan"].label.contains("Choose a wake time"))
                setup.tap()
                app.navigationBars.buttons["Next"].tap()
            }
            app.navigationBars.buttons["Save"].tap()
            let motion = app.buttons["Set up Motion & Fitness"]
            XCTAssertTrue(motion.waitForExistence(timeout: 6))
            keepScreenshot(app, named: "sources-" + choice)
            motion.tap()
            if choice == "deny" {
                let off = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Motion & Fitness is off'")).firstMatch
                XCTAssertTrue(off.waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(app.staticTexts["Automatic tracking is on"].waitForExistence(timeout: 6))
            }
            app.navigationBars.buttons["Done"].tap()
            if choice == "deny" {
                XCTAssertTrue(app.buttons["sleep-plan"].waitForExistence(timeout: 6))
                XCTAssertTrue(app.buttons["sleep-plan"].label.contains("usual wake time from setup"))
                app.buttons["Set up sleep data"].tap()
                app.navigationBars.buttons["Add"].tap()
                app.navigationBars["Add sleep"].buttons["Save"].tap()
                waitForEntryCount(app, 1)
            } else {
                XCTAssertTrue(app.staticTexts["Today’s schedule"].waitForExistence(timeout: 8))
                keepScreenshot(app, named: "after-setup")
            }
            app.terminate()
        }
    }
}

extension DataLayerUITests {
    @MainActor
    func testAlertnessCheckIn() {
        for history in ["empty", "regular"] {
            let app = XCUIApplication()
            let rich = history == "regular" ? "YES" : "NO"
            app.launchArguments = ["-fixture", history, "-sampleCheckIns", rich, "-previewDark", rich,
                                   "-openOnInsights", "YES"]
            app.launch()
            let link = app.buttons["Alertness check-in"]
            XCTAssertTrue(link.waitForExistence(timeout: 8))
            link.tap()
            XCTAssertTrue(app.staticTexts["How sleepy did you feel?"].waitForExistence(timeout: 5))
            let save = app.navigationBars.buttons["Save"]
            XCTAssertFalse(save.isEnabled)
            app.buttons["sleepiness-4"].tap()
            XCTAssertTrue(save.isEnabled)
            keepScreenshot(app, named: "rating-" + history)
            save.tap()
            XCTAssertTrue(app.staticTexts["Check-in saved"].waitForExistence(timeout: 5))
            app.buttons["Check-in history"].tap()
            XCTAssertTrue(app.navigationBars["Check-in history"].waitForExistence(timeout: 5))
            let first = app.descendants(matching: .any)["saved-alertness"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 5))
            keepScreenshot(app, named: "ratings-report-" + history)
            if history == "empty" {
                XCTAssertTrue(app.staticTexts["No waking forecast available"].exists || first.label.contains("No waking forecast available"))
                first.swipeLeft()
                app.buttons["Delete"].firstMatch.tap()
                app.buttons["Delete check-in"].tap()
                XCTAssertTrue(app.staticTexts["No check-ins yet"].waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(app.staticTexts["Time of day alone"].exists)
            }
            app.terminate()
        }
    }
}
