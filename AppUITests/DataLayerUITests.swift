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
    private func keepScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
