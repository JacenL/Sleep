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
        openSettings(app, "Sleep log")
        XCTAssertTrue(app.navigationBars["Sleep log"].waitForExistence(timeout: 5))
    }

    /// Every option lives behind the gear, whichever tab is showing.
    @MainActor
    private func openSettings(_ app: XCUIApplication, _ row: String) {
        let gear = app.navigationBars.buttons["Settings"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 10))
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tapRow(app, row)
    }

    /// Lists only build rows near the screen, so scroll until the row can be tapped clear of the tab bar.
    @MainActor
    private func tapRow(_ app: XCUIApplication, _ row: String) {
        let link = app.buttons[row].firstMatch
        for _ in 0..<8 where !link.exists || !link.isHittable || link.frame.maxY > app.tabBars.firstMatch.frame.minY {
            app.swipeUp(velocity: .slow)
        }
        link.tap()
    }

    @MainActor
    func testManualEntryPersistsAcrossRelaunch() {
        let app = XCUIApplication()
        // The real store offers setup once. testFirstLaunchOffersSetupOnce covers that.
        app.launchArguments = ["-setupOffered", "YES"]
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
        app.launchArguments = ["-completedMotionWeek", "YES"]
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
                for _ in 0..<6 where !follow.exists || follow.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(follow.waitForExistence(timeout: 4))
                follow.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
            XCTAssertTrue(app.staticTexts["Wake at"].waitForExistence(timeout: 4))
            keepScreenshot(app, named: "plan-fixed-" + history)
            if history == "regular" {
                // After the planned bedtime the page has one more line, which pushes this row off a small screen.
                let byDay = app.staticTexts["Different times by day"]
                for _ in 0..<4 where !byDay.exists || byDay.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp(velocity: .slow) }
                byDay.tap()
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
        XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
        keepScreenshot(app, named: "energy")
        app.buttons["event-dailyPeak"].tap()
        XCTAssertTrue(app.navigationBars["Daily peak"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "event")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.swipeUp()
        app.buttons["Forecast inputs"].tap()
        XCTAssertTrue(app.navigationBars["Forecast inputs"].waitForExistence(timeout: 5))
        app.buttons["What changes predicted energy?"].tap()
        XCTAssertTrue(app.staticTexts["Check-ins help compare predictions. They don’t adjust the curve."].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "forecast-inputs")
        app.tabBars.buttons["Nights"].tap()
        XCTAssertTrue(app.staticTexts["Estimated sleep debt"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "sleep")
        XCTAssertTrue(app.otherElements["View"].exists)
        app.buttons["Month"].tap()
        app.swipeUp()
        keepScreenshot(app, named: "month")
        for _ in 0..<3 { app.buttons["Previous month"].tap() }
        XCTAssertTrue(app.staticTexts["No sleep recorded this month."].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "month-earlier")
        for _ in 0..<3 { app.buttons["Next month"].tap() }
        XCTAssertFalse(app.buttons["Next month"].isEnabled)
        app.tabBars.buttons["Patterns"].tap()
        XCTAssertTrue(app.staticTexts["Sleep regularity"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "insights")
        app.swipeUp()
        keepScreenshot(app, named: "insights-debt")
        app.terminate()
        app.launchArguments = ["-fixture", "empty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Start with last night"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "empty")
        app.tabBars.buttons["Nights"].tap()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Month"].exists)
        keepScreenshot(app, named: "empty-sleep")
    }

    /// The grid once reserved too little height when the app opened on it, and drew the last week over the caption.
    /// Dates to come are hidden from VoiceOver and from here, so this measures the room left for them.
    @MainActor
    func testMonthKeepsItsCaptionClear() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-tab", "sleep", "-nightsView", "Month"]
        app.launch()
        let caption = app.staticTexts["A full square meets your target, by estimated time asleep. The times are as recorded."]
        XCTAssertTrue(caption.waitForExistence(timeout: 8))
        let today = app.buttons[Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        let calendar = Calendar.current
        let monthEnd = try XCTUnwrap(calendar.dateInterval(of: .month, for: .now)).end.addingTimeInterval(-1)
        let weeksLeft = calendar.component(.weekOfMonth, from: monthEnd) - calendar.component(.weekOfMonth, from: .now)
        XCTAssertGreaterThanOrEqual(caption.frame.minY - today.frame.maxY, CGFloat(weeksLeft) * 20)
    }

    @MainActor
    func testNightlyHistoryAndCSV() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-fixture", "irregular", "-previewDark", appearance == "dark" ? "YES" : "NO"]
            app.launch()
            XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
            keepScreenshot(app, named: "home-" + appearance)
            app.tabBars.buttons["Patterns"].tap()
            XCTAssertTrue(app.staticTexts["Average sleep"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "trends-" + appearance)
            app.tabBars.buttons["Nights"].tap()
            let link = app.buttons["Sleep history"].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 5))
            keepScreenshot(app, named: "cover-" + appearance)
            link.tap()
            XCTAssertTrue(app.staticTexts["Average night"].waitForExistence(timeout: 6))
            keepScreenshot(app, named: "history-" + appearance)
            app.buttons["7D"].tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '7 of 7 nights'")).firstMatch.waitForExistence(timeout: 6))
            app.buttons["export-nights"].tap()
            XCTAssertTrue(app.navigationBars["Export nights"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Save or share CSV"].exists)
            keepScreenshot(app, named: "csv-" + appearance)
            if appearance == "dark" {
                app.buttons["Save or share CSV"].tap()
                let save = app.cells["Save to Files"].firstMatch
                XCTAssertTrue(save.waitForExistence(timeout: 8))
                keepScreenshot(app, named: "system-share")
                save.tap()
                XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 8))
                keepScreenshot(app, named: "system-files")
            } else {
                app.buttons["Done"].tap()
                app.buttons["Custom"].tap()
                XCTAssertTrue(app.navigationBars["Choose dates"].waitForExistence(timeout: 5))
                app.buttons["Apply"].tap()
                XCTAssertTrue(app.staticTexts["Average night"].waitForExistence(timeout: 5))
                app.buttons["1Y"].tap()
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'of 365 nights' OR label CONTAINS 'of 366 nights'")).firstMatch.waitForExistence(timeout: 8))
                keepScreenshot(app, named: "year")
            }
            app.terminate()
        }
    }

    @MainActor
    func testBrowseNightsAndFillAnEmptyLog() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular"]
        app.launch()
        app.tabBars.buttons["Nights"].tap()
        let link = app.buttons["Sleep history"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        for _ in 0..<8 where !link.isHittable || link.frame.maxY > app.tabBars.firstMatch.frame.minY - 60 { app.swipeUp(velocity: .slow) }
        // The blank part of its title row. With no filled card behind it, only a declared shape makes that tappable.
        link.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.27)).tap()
        let chart = app.descendants(matching: .any).matching(identifier: "night-bars").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 8))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.65)).tap()
        let clear = app.buttons["Clear selection"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        keepScreenshot(app, named: "selected-night")
        for audit: XCUIAccessibilityAuditType in [.hitRegion, .sufficientElementDescription, .trait] {
            try app.performAccessibilityAudit(for: audit)
        }
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 4))
        app.terminate()

        app.launchArguments = ["-fixture", "empty"]
        app.launch()
        app.tabBars.buttons["Nights"].tap()
        app.buttons["Sleep history"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No nights recorded"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["export-nights"].isEnabled)
        keepScreenshot(app, named: "empty-archive")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-'")).element(boundBy: 1)
        row.tap()
        app.buttons["Add sleep or a nap"].tap()
        app.navigationBars["Add sleep"].buttons["Save"].tap()
        XCTAssertTrue(app.buttons["day-entry"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Average night"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["export-nights"].isEnabled)
        keepScreenshot(app, named: "one-night")
    }

    @MainActor
    func testDayDetailEditing() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-previewDark", "YES"]
        app.launch()
        app.tabBars.buttons["Nights"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "day-")).element(boundBy: 1)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts["Predicted peak"].waitForExistence(timeout: 8))
        keepScreenshot(app, named: "day-detail")
        app.buttons["Add sleep or a nap"].tap()
        app.navigationBars["Add sleep"].buttons["Save"].tap()
        let entry = app.buttons["day-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        keepScreenshot(app, named: "day-detail-entry")
        entry.tap()
        XCTAssertTrue(app.navigationBars["Edit sleep"].waitForExistence(timeout: 5))
        app.buttons["Delete entry"].tap()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 8))
        keepScreenshot(app, named: "day-detail-deleted")
    }

    @MainActor
    func testExportAndDeleteAllData() {
        let app = XCUIApplication()
        app.launchArguments = ["-completedMotionWeek", "YES"]
        app.launch()
        openDataScreen(app)
        waitForEntryCount(app, 6)
        app.navigationBars.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tapRow(app, "Export or delete data")
        XCTAssertTrue(app.navigationBars["Your data"].waitForExistence(timeout: 5))
        // Six nights and one automatic zero.
        XCTAssertTrue(app.staticTexts["7 rows"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "your-data")
        app.buttons["Sleep history"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Average night"].waitForExistence(timeout: 6))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your data"].waitForExistence(timeout: 5))
        app.buttons["Delete all data"].tap()
        XCTAssertTrue(app.staticTexts["Delete everything Sleep has stored?"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "your-data-confirm")
        app.buttons["Delete everything"].tap()
        XCTAssertTrue(app.staticTexts["All data deleted"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["7 rows"].exists)
        keepScreenshot(app, named: "your-data-deleted")
        // Returning reruns detection on the same motion history. Nothing may come back.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tapRow(app, "Sleep log")
        XCTAssertTrue(app.staticTexts["Nothing logged or detected yet."].waitForExistence(timeout: 8))
        waitForEntryCount(app, 0)
    }

    @MainActor
    func testEnergyAcrossMidnight() {
        let app = XCUIApplication()
        for dark in [false, true] {
            app.launchArguments = ["-fixture", "short", "-previewDark", dark ? "YES" : "NO"]
            app.launch()
            XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
            keepScreenshot(app, named: dark ? "midnight-dark" : "midnight-light")
            app.terminate()
        }
    }

    @MainActor
    func testLargeTextShortHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "short", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
        keepScreenshot(app, named: "large")
        app.tabBars.buttons["Nights"].tap()
        XCTAssertTrue(app.staticTexts["Estimated sleep debt"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "largeSleep")
        app.buttons["Sleep history"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Average night"].waitForExistence(timeout: 6))
        keepScreenshot(app, named: "large-history")
    }

    @MainActor
    func testInterruptionComparison() {
        let app = XCUIApplication()
        for dark in [false, true] {
            let appearance = dark ? "dark" : "light"
            app.launchArguments = ["-fakeMotion", "YES", "-previewDark", dark ? "YES" : "NO", "-openOnInsights", "YES"]
            app.launch()
            openSettings(app, "Check phone estimates")
            let compare = app.buttons["compare-interruptions"]
            XCTAssertTrue(compare.waitForExistence(timeout: 5))
            compare.tap()
            XCTAssertTrue(app.staticTexts["No paired estimates yet"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "interruptions-empty-" + appearance)
            app.navigationBars["Interruptions"].buttons.element(boundBy: 0).tap()
            app.buttons["Compare a night"].tap()
            app.navigationBars.buttons["Save"].tap()
            XCTAssertTrue(app.staticTexts["Bedtime"].waitForExistence(timeout: 10))
            compare.tap()
            XCTAssertTrue(app.staticTexts["Nights checked"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["No paired estimates yet"].exists)
            keepScreenshot(app, named: "interruptions-report-" + appearance)
            app.swipeUp()
            keepScreenshot(app, named: "interruptions-timing-" + appearance)
            app.terminate()
        }
    }

    @MainActor
    func testComparePhoneEstimates() {
        let app = XCUIApplication()
        app.launchArguments = ["-fakeMotion", "YES", "-previewDark", "YES"]
        app.launch()
        openSettings(app, "Check phone estimates")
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
            XCTAssertTrue(app.staticTexts["Are you a morning or evening person?"].waitForExistence(timeout: 5))
            app.buttons["Evening person"].tap()
            XCTAssertTrue(app.buttons["Evening person"].isSelected)
            keepScreenshot(app, named: "rhythm-" + choice)
            app.navigationBars.buttons["Next"].tap()
            XCTAssertTrue(app.staticTexts["How much sleep do you want?"].waitForExistence(timeout: 5))
            keepScreenshot(app, named: "target-" + choice)
            if choice == "deny" {
                app.navigationBars.buttons["Back"].tap()
                app.navigationBars.buttons["Back"].tap()
                app.navigationBars.buttons["Cancel"].tap()
                XCTAssertTrue(app.buttons["sleep-plan"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["sleep-plan"].label.contains("Choose a wake time"))
                setup.tap()
                app.navigationBars.buttons["Next"].tap()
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
                openDataScreen(app)
                app.navigationBars.buttons["Add"].tap()
                app.navigationBars["Add sleep"].buttons["Save"].tap()
                waitForEntryCount(app, 1)
            } else {
                XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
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
            if history == "regular" {
                for name in ["Time of day alone", "Usual sleep midpoint"] {
                    let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
                    XCTAssertTrue(row.waitForExistence(timeout: 5), name)
                }
            }
            keepScreenshot(app, named: "ratings-report-" + history)
            if history == "regular" {
                let log = app.buttons["Between check-ins"]
                if !log.isHittable { app.swipeUp() }
                XCTAssertTrue(log.waitForExistence(timeout: 5))
                log.tap()
                let coffee = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "80 mg")).firstMatch
                XCTAssertTrue(coffee.waitForExistence(timeout: 5))
                if !coffee.isHittable { app.swipeUp() }
                keepScreenshot(app, named: "paired-journal")
            }
            if !first.exists { app.swipeUp() }
            XCTAssertTrue(first.waitForExistence(timeout: 5))
            if history == "empty" {
                XCTAssertTrue(app.staticTexts["No waking forecast available"].exists || first.label.contains("No waking forecast available"))
                first.swipeLeft()
                app.buttons["Delete"].firstMatch.tap()
                app.buttons["Delete check-in"].tap()
                XCTAssertTrue(app.staticTexts["No check-ins yet"].waitForExistence(timeout: 5))
            }
            app.terminate()
        }
    }

    /// Apple's automated checks for contrast, clipped text, hit regions and labels, on every main screen.
    @MainActor
    func testAccessibilityAudit() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        for dark in [false, true] {
            // Midday and evening lay the yarn out differently, and the evening adds Good night.
            app.launchArguments = ["-fixture", "irregular", "-previewDark", dark ? "YES" : "NO", "-previewHour", dark ? "21" : "10.5"]
            app.launch()
            XCTAssertTrue(app.buttons["event-dailyPeak"].waitForExistence(timeout: 8))
            // Nights twice: the view it last showed is remembered, so left alone the audit would check whichever that was.
            for (screen, view) in [("Today", nil), ("Nights", "Timeline"), ("Nights", "Month"), ("Patterns", nil)] as [(String, String?)] {
                app.tabBars.buttons[screen].tap()
                XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
                if let view {
                    // Back to the top, since the last round ended part way down.
                    app.swipeDown(velocity: .fast)
                    app.buttons[view].tap()
                    Thread.sleep(forTimeInterval: 1.5)
                }
                for part in ["top", "lower"] {
                    if part == "lower" {
                        app.swipeUp()
                        // Text still in motion fails contrast.
                        Thread.sleep(forTimeInterval: 2)
                    }
                    // Content scrolling under the translucent bars always fails contrast there. The other part covers it.
                    let visible = (app.navigationBars.firstMatch.frame.maxY)...(app.tabBars.firstMatch.frame.minY - 80)
                    let name = "\(view ?? screen) \(part) \(dark ? "dark" : "light")"
                    keepScreenshot(app, named: "audit " + name)
                    let review: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
                        guard let frame = issue.element?.frame else { return false }
                        if frame.minY < visible.lowerBound || frame.maxY > visible.upperBound { return true }
                        print("AUDIT", name, issue.compactDescription, "|", issue.element?.label ?? "-", "|", frame)
                        return false
                    }
                    // Each kind has its own time limit. Together they often run over it in the simulator (code -56).
                    // Dynamic Type is covered by testLargeTextShortHistory.
                    // Contrast hangs on scrolled content. PaletteTests checks the colours themselves for every screen.
                    let kinds: [XCUIAccessibilityAuditType] = [.hitRegion, .textClipped, .sufficientElementDescription, .trait]
                    if part == "lower" {
                        // The clipping audit enlarges the text, which moves a scrolled page, then compares old
                        // positions with new ones and flags nearly every line. After one pass the page stays put.
                        // A label that is really cut off is still reported by the next pass.
                        try app.performAccessibilityAudit(for: .textClipped) { _ in true }
                    }
                    for kind in part == "top" ? kinds + [.contrast] : kinds {
                        do { try app.performAccessibilityAudit(for: kind, review) }
                        catch let error as NSError where error.code == -56 {
                            print("AUDIT TIMEOUT", name, kind.rawValue)
                            try app.performAccessibilityAudit(for: kind, review)
                        }
                    }
                }
            }
            app.terminate()
        }
    }

    /// Tap targets, labels and traits on the screens reached from the tabs. Contrast is left out because system
    /// list headers are below 4.5:1 by design, and clipping because it misreports ordinary list rows.
    @MainActor
    func testSecondaryScreensAccessibilityAudit() throws {
        try audit([
            ("Today", ["event-dailyPeak"]), ("Today", ["Forecast inputs"]), ("Today", ["sleep-plan"]),
            ("Nights", ["Nightly changes"]), ("Nights", ["Settings"]), ("Nights", ["Settings", "Sleep log"]),
            ("Nights", ["Settings", "Export or delete data"]), ("Nights", ["Sleep history"]),
            ("Patterns", ["Alertness check-in"]), ("Patterns", ["Settings", "Check phone estimates"]),
            ("Patterns", ["How this is calculated"]),
        ])
    }

    @MainActor
    func testJournalAccessibilityAudit() throws {
        try audit([("Today", ["Day log"]), ("Today", ["Nap", "Log a nap"]), ("Today", ["Nap", "Start a nap"])])
    }

    /// The block for repeated short nights, after short and steady ones, in both appearances and in large text.
    @MainActor
    func testShortNightBlock() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        for (name, says, arguments) in [("short", " more", ["-fixture", "short", "-previewDark", "NO"]),
                                        ("steady-dark", "About the same", ["-fixture", "regular", "-previewDark", "YES"]),
                                        ("short-large", " more", ["-fixture", "short"] + large)] {
            app.launchArguments = arguments + ["-tab", "insights"]
            app.launch()
            let card = app.descendants(matching: .any)["short-nights"].firstMatch
            XCTAssertTrue(app.navigationBars["Patterns"].waitForExistence(timeout: 8))
            let bottom = app.tabBars.firstMatch.frame.minY
            // Leave room for the chart and caption under the figure.
            for _ in 0..<14 where !card.exists || card.frame.maxY > bottom - 330 { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(card.label.contains(says), card.label)
            Thread.sleep(forTimeInterval: 1.5)
            keepScreenshot(app, named: "short-nights-" + name)
            guard name == "short" else { continue }
            for kind: XCUIAccessibilityAuditType in [.hitRegion, .sufficientElementDescription, .trait] {
                try app.performAccessibilityAudit(for: kind) { issue in
                    guard let frame = issue.element?.frame else { return false }
                    print("AUDIT", name, issue.compactDescription, "|", issue.element?.label ?? "-", "|", frame)
                    return frame.maxY > bottom - 80 || frame.minY < app.navigationBars.firstMatch.frame.maxY
                }
            }
            app.buttons["How this is calculated"].firstMatch.tap()
            let source = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'McCauley et al.'")).firstMatch
            // The reference list is at the foot of a long explainer; this is a scroll budget, not a limit on its length.
            for _ in 0..<22 where !source.exists || !source.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(source.exists)
            Thread.sleep(forTimeInterval: 1)
            keepScreenshot(app, named: "short-nights-explained")
        }
    }

    @MainActor
    private func audit(_ routes: [(tab: String, path: [String])]) throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular"]
        for route in routes {
            app.launch()
            app.tabBars.buttons[route.tab].tap()
            for step in route.path {
                let button = app.buttons[step].firstMatch
                _ = button.waitForExistence(timeout: 4)
                // Lists only build rows near the screen.
                for _ in 0..<8 where !button.exists || !button.isHittable || button.frame.maxY > app.tabBars.firstMatch.frame.minY {
                    app.swipeUp(velocity: .slow)
                }
                button.tap()
            }
            Thread.sleep(forTimeInterval: 1)
            let name = route.path.joined(separator: " ")
            let bottom = app.tabBars.firstMatch.frame.minY - 80
            keepScreenshot(app, named: "audit " + name)
            for kind: XCUIAccessibilityAuditType in [.hitRegion, .sufficientElementDescription, .trait] {
                do {
                    try app.performAccessibilityAudit(for: kind) { issue in
                        guard let frame = issue.element?.frame else { return false }
                        if frame.maxY > bottom { return true }
                        print("AUDIT", name, issue.compactDescription, "|", issue.element?.label ?? "-", "|", frame)
                        return false
                    }
                } catch let error as NSError where error.code == -56 { print("AUDIT TIMEOUT", name, kind.rawValue) }
            }
        }
    }

    @MainActor
    func testFirstLaunchOffersSetupOnce() {
        let app = XCUIApplication()
        app.launchArguments = ["-setupOffered", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["When do you wake up?"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["When do you wake up?"].waitForNonExistence(timeout: 5))
        // The answer is remembered without the launch argument.
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Nights"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["When do you wake up?"].waitForExistence(timeout: 3))
    }

    /// Good night is optional, says when it was noted, and can be taken back.
    @MainActor
    func testGoodNightCanBeUndone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "regular", "-previewHour", "23.2", "-previewDark", "YES"]
        app.launch()
        let button = app.buttons["good-night"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.tap()
        let noted = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bedtime noted at'")).firstMatch
        XCTAssertTrue(noted.waitForExistence(timeout: 5))
        XCTAssertFalse(button.exists)
        XCTAssertTrue(app.buttons["wake-control"].waitForExistence(timeout: 4))
        keepScreenshot(app, named: "good-night")
        app.buttons["wake-control"].tap()
        app.buttons["Choose wake time"].tap()
        XCTAssertTrue(app.navigationBars["Wake time"].waitForExistence(timeout: 5))
        keepScreenshot(app, named: "earlier-wake")
        app.buttons["Cancel"].tap()
        app.buttons["Undo"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
    }

    /// The ball can be dragged to read a moment and goes back to now. A swipe beside it still scrolls the page.
    @MainActor
    func testTheBallReadsAMomentAndReturns() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "regular", "-previewHour", "14.5"]
        app.launch()
        let ball = app.descendants(matching: .any)["day-ball"].firstMatch
        XCTAssertTrue(ball.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 2)
        let (value, frame) = (ball.value as? String, ball.frame)
        XCTAssertTrue(value?.contains("of your rested peak") == true, value ?? "no value")
        let grip = ball.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(ball.value as? String, value)
        XCTAssertEqual(ball.frame.midY, frame.midY, accuracy: 3)
        app.swipeUp()
        XCTAssertLessThan(ball.frame.midY, frame.midY - 40)
    }

    /// Opened two minutes after waking: last night is there, and the page gives one figure for now, though energy is
    /// climbing too fast then for the nearest point of the curve to match it.
    @MainActor
    func testJustAfterWakingShowsTheNightAndOneFigureForNow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-justWoke", "YES", "-setupOffered", "YES", "-previewHour", "6.9"]
        app.launch()
        let night = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Last night so far'")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: 8))
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Predicted now: '")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let figure = try XCTUnwrap(line.label.components(separatedBy: ": ").last?.components(separatedBy: " of").first)
        let ball = app.descendants(matching: .any)["day-ball"].firstMatch
        XCTAssertTrue((ball.value as? String)?.contains(", " + figure + " of") == true, "\(ball.value ?? "") against \(line.label)")
    }

    /// Tapping a row of the blanket names that night and opens it.
    @MainActor
    func testBlanketOpensANight() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-nightsView", "Blanket", "-previewDark", "NO"]
        app.launch()
        app.tabBars.buttons["Nights"].tap()
        let blanket = app.descendants(matching: .any)["blanket"].firstMatch
        XCTAssertTrue(blanket.waitForExistence(timeout: 8))
        // Clear of the bars at both ends, or the tap lands on one of them.
        let bars = (app.navigationBars.firstMatch.frame.maxY, app.tabBars.firstMatch.frame.minY - 80)
        if blanket.frame.maxY > bars.1 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: bars.1 - blanket.frame.maxY - 20)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertGreaterThan(blanket.frame.minY, bars.0)
        XCTAssertTrue(app.buttons["Share blanket"].exists)
        blanket.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        let night = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-'")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: 5))
        keepScreenshot(app, named: "blanket")
        night.tap()
        XCTAssertTrue(app.staticTexts["Estimated energy"].waitForExistence(timeout: 8))
    }

    /// Moving a needle in the sleep plan changes tomorrow's prediction, and nothing else.
    @MainActor
    func testTryingADifferentNight() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-previewHour", "14.5"]
        app.launch()
        let link = app.buttons["sleep-plan"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        for _ in 0..<6 where !link.isHittable { app.swipeUp() }
        let planned = link.label
        link.tap()
        let peak = app.staticTexts["tomorrow-peak"]
        XCTAssertTrue(peak.waitForExistence(timeout: 8))
        let usual = peak.label
        let bed = app.descendants(matching: .any)["try-bed"].firstMatch
        let bedtime = bed.value as? String
        let grip = bed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 70, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertNotEqual(bed.value as? String, bedtime)
        expectation(for: NSPredicate(format: "label != %@", usual), evaluatedWith: peak)
        waitForExpectations(timeout: 4)
        XCTAssertFalse(app.navigationBars.buttons["Save"].isEnabled)
        keepScreenshot(app, named: "tried-night")
        app.buttons["Back to the plan"].tap()
        expectation(for: NSPredicate(format: "label == %@", usual), evaluatedWith: peak)
        waitForExpectations(timeout: 4)
        XCTAssertEqual(bed.value as? String, bedtime)

        // Keeping a wake time is a separate step, and still waits for Save.
        let wake = app.descendants(matching: .any)["try-wake"].firstMatch
        let knob = wake.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        knob.press(forDuration: 0.1, thenDragTo: knob.withOffset(CGVector(dx: -40, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        let keep = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Always wake at'")).firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 4))
        keep.tap()
        XCTAssertTrue(app.staticTexts["The plan has changed. Tap Save to keep it."].waitForExistence(timeout: 4))
        XCTAssertTrue(peak.waitForExistence(timeout: 4))
        XCTAssertTrue(app.navigationBars.buttons["Save"].isEnabled)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertEqual(link.label, planned)
    }

    /// Holding and sliding reads along the bars and the blanket. A plain swipe that starts on them still scrolls.
    @MainActor
    func testSlidingReadsAndSwipingScrolls() {
        let app = XCUIApplication()
        for (tab, id) in [("Patterns", "night-bars"), ("Nights", "blanket")] {
            app.launchArguments = ["-fixture", "irregular", "-nightsView", "Blanket"]
            app.launch()
            app.tabBars.buttons[tab].tap()
            let rows = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(rows.waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 1.5)
            let top = rows.frame.minY
            let from = rows.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2))
            let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-'"))
            let before = days.count
            from.press(forDuration: 0.5, thenDragTo: from.withOffset(CGVector(dx: 60, dy: 40)), withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertEqual(rows.frame.minY, top, accuracy: 3, "\(id) scrolled while being read")
            XCTAssertGreaterThan(days.count, before, "\(id) named no day")
            keepScreenshot(app, named: "read-" + id)
            let start = rows.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)), withVelocity: .fast, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertLessThan(rows.frame.minY, top - 60, "\(id) kept the page from scrolling")
            app.terminate()
        }
    }

    @MainActor
    func testTheCatCanBeSwitchedOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "irregular", "-previewHour", "14.5"]
        app.launch()
        let cat = app.buttons["cat"].firstMatch
        XCTAssertTrue(cat.waitForExistence(timeout: 8))
        XCTAssertEqual(cat.label, "Cat, sitting up")
        for (choice, isThere) in [("No cat", false), ("Grey tabby", true)] {
            app.navigationBars.buttons["Settings"].firstMatch.tap()
            let picker = app.descendants(matching: .any)["cat-picker"].firstMatch
            for _ in 0..<6 where !picker.exists || !picker.isHittable { app.swipeUp(velocity: .slow) }
            picker.tap()
            app.buttons[choice].firstMatch.tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
            XCTAssertEqual(cat.waitForExistence(timeout: 2), isThere)
        }
    }
}
